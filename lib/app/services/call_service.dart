import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models/call_model.dart';
import '../data/models/user_model.dart';
import '../data/repositories/chat_repository.dart';
import '../modules/home/controllers/home_controller.dart';
import '../routes/app_pages.dart';
import 'supabase_service.dart';

class CallService extends GetxService {
  final SupabaseClient _client = Get.find<SupabaseService>().client;
  final ChatRepository _chatRepository = ChatRepository();

  final Rx<CallModel?> currentCall = Rx<CallModel?>(null);
  RealtimeChannel? _signalingChannel;
  Completer<void>? _signalingSubscribed;
  String _myUserIdInternal = '';
  String _myUserNameInternal = '';
  bool _hasLoggedCall = false;

  int get zegoAppId => int.tryParse(dotenv.env['ZEGO_APP_ID'] ?? '123456789') ?? 123456789;
  String get zegoAppSign => dotenv.env['ZEGO_APP_SIGN'] ?? 'a1b2c3d4e5f67890123456789012345678901234567890123456789012345678';

  String get myUserId => _myUserIdInternal.isNotEmpty
      ? _myUserIdInternal
      : (_client.auth.currentUser?.id ?? '');

  String get myUserName => _myUserNameInternal.isNotEmpty ? _myUserNameInternal : 'User';

  DateTime? _callStartTime;
  Timer? _ringingTimeoutTimer;

  @override
  void onInit() {
    super.onInit();
  }

  /// Ensure Realtime signaling channel is active and subscribed
  void _ensureSignalingChannel() {
    if (_signalingChannel != null) return;

    _signalingSubscribed = Completer<void>();
    _signalingChannel = _client.channel(
      'public:signaling',
      opts: const RealtimeChannelConfig(self: true),
    );

    // 1. Incoming Call Invitation
    _signalingChannel?.onBroadcast(
      event: 'call_invite',
      callback: (payload) async {
        final receiverId = payload['receiver_id'] as String?;
        if (receiverId == myUserId) {
          final callData = payload['call'] as Map<String, dynamic>?;
          if (callData != null) {
            final incoming = CallModel.fromJson(callData);
            currentCall.value = incoming;
            if (Get.currentRoute != Routes.INCOMING_CALL && Get.currentRoute != Routes.CALL) {
              Get.toNamed(Routes.INCOMING_CALL);
            }
          }
        }
      },
    );

    // 2. Call Accepted by Receiver
    _signalingChannel?.onBroadcast(
      event: 'call_accepted',
      callback: (payload) async {
        final callerId = payload['caller_id'] as String?;
        if (callerId == myUserId) {
          _ringingTimeoutTimer?.cancel();
          _callStartTime = DateTime.now();
          if (Get.currentRoute != Routes.CALL) {
            Get.offNamed(Routes.CALL);
          }
        }
      },
    );

    // 3. Call Declined
    _signalingChannel?.onBroadcast(
      event: 'call_declined',
      callback: (payload) async {
        final targetId = payload['target_id'] as String?;
        if (targetId == myUserId) {
          _ringingTimeoutTimer?.cancel();
          await endCall(isMissedOverride: true);
          Get.snackbar(
            'Call Declined',
            'User declined the call.',
            snackPosition: SnackPosition.BOTTOM,
          );
        }
      },
    );

    // 4. Call Ended (Remote side disconnected)
    _signalingChannel?.onBroadcast(
      event: 'call_ended',
      callback: (payload) async {
        final targetId = payload['target_id'] as String?;
        if (targetId == myUserId) {
          _ringingTimeoutTimer?.cancel();
          await endCall();
        }
      },
    );

    _signalingChannel?.subscribe((status, error) {
      debugPrint('DEBUG Realtime Signaling status: $status, error: $error');
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (_signalingSubscribed != null && !_signalingSubscribed!.isCompleted) {
          _signalingSubscribed!.complete();
        }
      }
    });
  }

  /// Listen for incoming calls on global signaling channel
  void listenForIncomingCalls(String uid) {
    if (uid.isEmpty) return;
    _myUserIdInternal = uid;
    _ensureSignalingChannel();
  }

  /// Log call activity to chat database (Single entry logged by caller or first endCall trigger)
  Future<void> _logCallInChat(CallModel call, {required bool isMissed}) async {
    if (_hasLoggedCall) return;
    _hasLoggedCall = true;

    try {
      final currentUid = myUserId;
      if (currentUid.isEmpty) return;

      final targetUserId = call.callerId == currentUid ? call.receiverId : call.callerId;
      if (targetUserId.isEmpty || targetUserId == currentUid) return;

      final chatId = await _chatRepository.getOrCreateSingleChat(targetUserId);

      String content;
      if (isMissed || _callStartTime == null) {
        content = call.hasVideo ? '📹 Missed video call' : '📞 Missed voice call';
      } else {
        final durationSeconds = DateTime.now().difference(_callStartTime!).inSeconds;
        final mins = (durationSeconds ~/ 60).toString().padLeft(2, '0');
        final secs = (durationSeconds % 60).toString().padLeft(2, '0');
        content = call.hasVideo
            ? '📹 Video call ($mins:$secs)'
            : '📞 Voice call ($mins:$secs)';
      }

      await _chatRepository.sendMessageFromUser(
        chatId: chatId,
        senderId: call.callerId,
        content: content,
        type: 'call',
      );
    } catch (e) {
      debugPrint('DEBUG _logCallInChat error: $e');
    }
  }

  /// Send broadcast signal helper (waits for channel subscription)
  Future<void> _sendBroadcastSignal({
    required String event,
    required Map<String, dynamic> payload,
  }) async {
    _ensureSignalingChannel();
    if (_signalingSubscribed != null && !_signalingSubscribed!.isCompleted) {
      await _signalingSubscribed!.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
    }
    await _signalingChannel?.sendBroadcastMessage(
      event: event,
      payload: payload,
    );
  }

  /// Start outbound call to target user
  Future<void> startOutboundCall({
    required UserModel targetUser,
    required UserModel currentUser,
    required bool hasVideo,
  }) async {
    _callStartTime = null;
    _hasLoggedCall = false;
    _myUserIdInternal = currentUser.id;
    _myUserNameInternal = currentUser.displayName ?? currentUser.username;

    final callId = 'call_${DateTime.now().millisecondsSinceEpoch}';
    final call = CallModel(
      id: callId,
      callerId: currentUser.id,
      callerName: currentUser.displayName ?? currentUser.username,
      callerAvatar: currentUser.avatarUrl,
      receiverId: targetUser.id,
      hasVideo: hasVideo,
      status: 'ringing',
      createdAt: DateTime.now(),
    );

    currentCall.value = call;

    // Broadcast call invitation to target user
    await _sendBroadcastSignal(
      event: 'call_invite',
      payload: {
        'receiver_id': targetUser.id,
        'call': call.toJson(),
      },
    );

    // Start 30-Second Ringing Timeout Timer
    _ringingTimeoutTimer?.cancel();
    _ringingTimeoutTimer = Timer(const Duration(seconds: 30), () {
      if (currentCall.value != null && _callStartTime == null) {
        Get.snackbar(
          'No Answer',
          'User did not answer the call.',
          snackPosition: SnackPosition.BOTTOM,
        );
        declineCall(call);
      }
    });
  }

  /// Accept an incoming call
  Future<void> acceptCall(CallModel call) async {
    _ringingTimeoutTimer?.cancel();
    _hasLoggedCall = false;
    _callStartTime = DateTime.now();
    currentCall.value = call.copyWith(status: 'accepted');

    // Broadcast call_accepted event to Caller
    await _sendBroadcastSignal(
      event: 'call_accepted',
      payload: {
        'caller_id': call.callerId,
        'receiver_id': myUserId,
      },
    );
  }

  /// Decline an incoming call
  void declineCall(CallModel call) async {
    _ringingTimeoutTimer?.cancel();
    await _sendBroadcastSignal(
      event: 'call_declined',
      payload: {
        'target_id': call.callerId,
        'callId': call.id,
      },
    );
    await endCall(isMissedOverride: true);
  }

  /// End and clean up active call
  Future<void> endCall({bool isMissedOverride = false}) async {
    try {
      _ringingTimeoutTimer?.cancel();

      final call = currentCall.value;
      if (call != null) {
        final isMissed = isMissedOverride || _callStartTime == null;
        await _logCallInChat(call, isMissed: isMissed);

        final targetId = call.callerId == myUserId ? call.receiverId : call.callerId;
        await _sendBroadcastSignal(
          event: 'call_ended',
          payload: {
            'target_id': targetId,
            'callId': call.id,
          },
        );
      }

      currentCall.value = null;
      _callStartTime = null;

      // Close call screens cleanly back to chat or home
      if (Get.currentRoute == Routes.CALL || Get.currentRoute == Routes.INCOMING_CALL) {
        Get.until((route) => route.settings.name != Routes.CALL && route.settings.name != Routes.INCOMING_CALL);
      }

      // Refresh Home View Chats and Calls Tabs
      if (Get.isRegistered<HomeController>()) {
        final homeController = Get.find<HomeController>();
        homeController.loadCallHistory();
        homeController.loadUserChats();
      }
    } catch (e) {
      debugPrint('DEBUG endCall error: $e');
    }
  }

  @override
  void onClose() {
    _ringingTimeoutTimer?.cancel();
    endCall();
    _signalingChannel?.unsubscribe();
    super.onClose();
  }
}
