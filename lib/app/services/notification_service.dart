import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models/call_model.dart';
import '../data/models/chat_model.dart';
import '../data/models/user_model.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/chat_repository.dart';
import '../modules/chat/controllers/chat_controller.dart';
import '../routes/app_pages.dart';
import 'auth_service.dart';
import 'call_service.dart';
import 'supabase_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint("DEBUG FCM Background/Terminated Message received: ${message.messageId}");
}

class NotificationService extends GetxService {
  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  final ChatRepository _chatRepository = ChatRepository();
  final AuthRepository _authRepository = AuthRepository();
  final SupabaseClient _client = Get.find<SupabaseService>().client;

  RealtimeChannel? _globalMessageChannel;
  RealtimeChannel? _callNotificationChannel;

  static const String _chatChannelId = 'chat_messages_channel';
  static const String _chatChannelName = 'Chat Messages';
  static const String _callChannelId = 'incoming_calls_channel';
  static const String _callChannelName = 'Incoming Calls';

  @override
  void onInit() {
    super.onInit();
    _initFirebaseAndLocalNotifications();
  }

  /// Initialize Firebase Core & Local Notifications
  Future<void> _initFirebaseAndLocalNotifications() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);

      await _notificationsPlugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
      );

      _createNotificationChannels();
      _setupFcmForegroundAndTapListeners();
    } catch (e) {
      debugPrint('DEBUG _initFirebaseAndLocalNotifications error: $e');
    }
  }

  /// Save FCM Token to Supabase User Profile
  Future<void> saveFcmTokenToProfile(String currentUserId) async {
    if (currentUserId.isEmpty) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        debugPrint('DEBUG Saving FCM Token for user $currentUserId: $token');
        await _client.from('profiles').update({'fcm_token': token}).eq('id', currentUserId);
      }

      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        await _client.from('profiles').update({'fcm_token': newToken}).eq('id', currentUserId);
      });
    } catch (e) {
      debugPrint('DEBUG saveFcmTokenToProfile error: $e');
    }
  }

  /// Setup FCM Foreground & Notification Click Listeners
  void _setupFcmForegroundAndTapListeners() {
    // 1. Foreground FCM Message
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final data = message.data;
      final chatId = data['chatId'] as String?;

      // Active Chat Screen Suppression Scenario:
      if (Get.currentRoute == Routes.CHAT && chatId != null) {
        if (Get.isRegistered<ChatController>()) {
          final chatController = Get.find<ChatController>();
          if (chatController.chatId == chatId) {
            debugPrint('DEBUG Notification suppressed (FCM foreground): User actively viewing $chatId');
            return;
          }
        }
      }

      final title = message.notification?.title ?? data['title'] ?? 'New Message';
      final body = message.notification?.body ?? data['body'] ?? '';

      _showChatNotification(
        notificationId: (chatId ?? DateTime.now().millisecondsSinceEpoch.toString()).hashCode.abs(),
        title: title,
        body: body,
        payload: jsonEncode(data),
      );
    });

    // 2. FCM Message Opened App (Tapped Notification when App was in Background)
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleFcmDataPayload(message.data);
    });

    // 3. Initial Message (App Opened from Terminated State via Notification Tap)
    FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
      if (message != null) {
        _handleFcmDataPayload(message.data);
      }
    });
  }

  void _handleFcmDataPayload(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    if (type == 'message') {
      final chatId = data['chatId'] as String?;
      if (chatId != null && chatId.isNotEmpty) {
        openChatById(chatId);
      }
    } else if (type == 'call') {
      final callData = data['call'];
      if (callData != null) {
        Map<String, dynamic> callMap;
        if (callData is String) {
          callMap = jsonDecode(callData);
        } else {
          callMap = Map<String, dynamic>.from(callData);
        }
        final call = CallModel.fromJson(callMap);
        if (Get.currentRoute != Routes.INCOMING_CALL) {
          Get.toNamed(Routes.INCOMING_CALL, arguments: {'call': call});
        }
      }
    }
  }

  /// Create Android Notification Channels
  Future<void> _createNotificationChannels() async {
    const chatChannel = AndroidNotificationChannel(
      _chatChannelId,
      _chatChannelName,
      description: 'Notifications for incoming chat messages',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

    const callChannel = AndroidNotificationChannel(
      _callChannelId,
      _callChannelName,
      description: 'Notifications for incoming audio and video calls',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );

    final androidPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(chatChannel);
      await androidPlugin.createNotificationChannel(callChannel);
      await androidPlugin.requestNotificationsPermission();
    }
  }

  /// Start Realtime Notification Listeners for Messages & Incoming Calls
  void listenForNotifications(String currentUserId) {
    if (currentUserId.isEmpty) return;

    saveFcmTokenToProfile(currentUserId);

    _globalMessageChannel?.unsubscribe();
    _callNotificationChannel?.unsubscribe();

    // 1. Listen for new messages across all user's chats
    _globalMessageChannel = _client.channel('public:global_messages:$currentUserId');

    _globalMessageChannel?.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'messages',
      callback: (payload) async {
        final newRecord = payload.newRecord;
        final senderId = newRecord['sender_id'] as String?;
        final chatId = newRecord['chat_id'] as String?;

        if (senderId == null || chatId == null || senderId == currentUserId) return;

        // Check if sender is blocked
        final isBlocked = await _authRepository.isUserBlocked(senderId);
        if (isBlocked) return;

        // Check Active Chat Screen Suppression Scenario:
        if (Get.currentRoute == Routes.CHAT) {
          if (Get.isRegistered<ChatController>()) {
            final chatController = Get.find<ChatController>();
            if (chatController.chatId == chatId) {
              debugPrint('DEBUG Notification suppressed: User actively viewing chat $chatId');
              return;
            }
          }
        }

        // Fetch sender profile & chat room details
        final senderProfile = await _chatRepository.getProfileById(senderId);
        final chatData = await _client.from('chats').select().eq('id', chatId).maybeSingle();

        final isGroup = chatData?['is_group'] as bool? ?? false;
        final groupName = chatData?['name'] as String? ?? 'Group';
        final senderName = senderProfile?.displayName ?? senderProfile?.username ?? 'Contact';

        final messageType = newRecord['type'] as String? ?? 'text';
        final contentRaw = newRecord['content'] as String? ?? '';

        String title;
        if (isGroup) {
          title = '$senderName in $groupName';
        } else {
          title = senderName;
        }

        String body;
        if (messageType == 'image') {
          body = '📷 Photo';
        } else if (messageType == 'video') {
          body = '🎥 Video';
        } else if (messageType == 'audio') {
          body = '🎙️ Voice Note';
        } else if (messageType == 'file') {
          body = '📁 $contentRaw';
        } else if (messageType == 'call') {
          body = contentRaw;
        } else {
          body = contentRaw;
        }

        final payloadMap = {
          'type': 'message',
          'chatId': chatId,
          'senderId': senderId,
        };

        _showChatNotification(
          notificationId: chatId.hashCode.abs(),
          title: title,
          body: body,
          payload: jsonEncode(payloadMap),
        );
      },
    ).subscribe();

    // 2. Listen for incoming call notifications on global signaling channel ('public:signaling')
    _callNotificationChannel = _client.channel(
      'public:signaling',
      opts: const RealtimeChannelConfig(self: true),
    );

    _callNotificationChannel?.onBroadcast(
      event: 'call_invite',
      callback: (payload) async {
        final receiverId = payload['receiver_id'] as String?;
        if (receiverId == currentUserId) {
          final callMap = payload['call'] as Map<String, dynamic>?;
          if (callMap != null) {
            final call = CallModel.fromJson(callMap);

            if (Get.isRegistered<CallService>()) {
              final callService = Get.find<CallService>();
              callService.currentCall.value = call;
            }

            _showIncomingCallNotification(call);
          }
        }
      },
    );
    _callNotificationChannel?.subscribe();
  }

  /// Display heads-up Chat Message Notification
  Future<void> _showChatNotification({
    required int notificationId,
    required String title,
    required String body,
    required String payload,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      _chatChannelId,
      _chatChannelName,
      importance: Importance.high,
      priority: Priority.high,
      showWhen: true,
      enableVibration: true,
      playSound: true,
      category: AndroidNotificationCategory.message,
    );

    const details = NotificationDetails(android: androidDetails);
    await _notificationsPlugin.show(notificationId, title, body, details, payload: payload);
  }

  /// Display heads-up Incoming Call Notification with Accept & Reject action buttons
  Future<void> _showIncomingCallNotification(CallModel call) async {
    final callerName = call.callerName.isNotEmpty ? call.callerName : 'Contact';
    final callType = call.hasVideo ? 'Incoming Video Call' : 'Incoming Voice Call';

    final payloadMap = {
      'type': 'call',
      'call': call.toJson(),
    };

    final androidDetails = AndroidNotificationDetails(
      _callChannelId,
      _callChannelName,
      importance: Importance.max,
      priority: Priority.max,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      enableVibration: true,
      playSound: true,
      category: AndroidNotificationCategory.call,
      actions: <AndroidNotificationAction>[
        const AndroidNotificationAction(
          'ACCEPT_CALL',
          'Accept 📞',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        const AndroidNotificationAction(
          'REJECT_CALL',
          'Reject ❌',
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    );

    final details = NotificationDetails(android: androidDetails);

    await _notificationsPlugin.show(
      call.id.hashCode.abs(),
      callerName,
      callType,
      details,
      payload: jsonEncode(payloadMap),
    );
  }

  /// Cancel notification by ID
  Future<void> cancelNotification(int id) async {
    await _notificationsPlugin.cancel(id);
  }

  /// Handle Notification Taps & Action Button Clicks
  void _handleNotificationResponse(NotificationResponse response) async {
    final payloadStr = response.payload;
    if (payloadStr == null || payloadStr.isEmpty) return;

    try {
      final payload = jsonDecode(payloadStr) as Map<String, dynamic>;
      final type = payload['type'] as String?;

      if (type == 'message') {
        final chatId = payload['chatId'] as String?;
        if (chatId != null && chatId.isNotEmpty) {
          openChatById(chatId);
        }
      } else if (type == 'call') {
        final callData = payload['call'];
        if (callData != null) {
          Map<String, dynamic> callMap;
          if (callData is String) {
            callMap = jsonDecode(callData);
          } else {
            callMap = Map<String, dynamic>.from(callData);
          }
          final call = CallModel.fromJson(callMap);
          final actionId = response.actionId;

          if (actionId == 'ACCEPT_CALL') {
            final callService = Get.find<CallService>();
            callService.acceptCall(call);
            Get.toNamed(Routes.CALL);
          } else if (actionId == 'REJECT_CALL') {
            final callService = Get.find<CallService>();
            callService.declineCall(call);
          } else {
            if (Get.currentRoute != Routes.INCOMING_CALL) {
              Get.toNamed(Routes.INCOMING_CALL);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('DEBUG _handleNotificationResponse error: $e');
    }
  }

  /// Open Chat Room directly by chatId (Deep Linking & Notification Tap)
  Future<void> openChatById(String chatId) async {
    try {
      final authService = Get.find<AuthService>();
      final myUid = authService.currentUser.value?.id ?? '';
      if (myUid.isEmpty) return;

      final chatData = await _client.from('chats').select().eq('id', chatId).maybeSingle();
      if (chatData == null) return;

      final isGroup = chatData['is_group'] as bool? ?? false;

      UserModel? partner;
      if (!isGroup) {
        final participants = await _client
            .from('chat_participants')
            .select('user_id')
            .eq('chat_id', chatId);

        for (final p in participants as List) {
          final pId = p['user_id'] as String;
          if (pId != myUid) {
            partner = await _chatRepository.getProfileById(pId);
            break;
          }
        }
      }

      final chat = ChatModel.fromJson(
        chatData,
        currentUserId: myUid,
        participantsList: partner != null ? [partner] : [],
      );

      Get.toNamed(
        Routes.CHAT,
        arguments: {
          'chatId': chatId,
          'targetUser': partner,
          'chat': chat,
        },
      );
    } catch (e) {
      debugPrint('DEBUG openChatById error: $e');
    }
  }

  @override
  void onClose() {
    _globalMessageChannel?.unsubscribe();
    _callNotificationChannel?.unsubscribe();
    super.onClose();
  }
}
