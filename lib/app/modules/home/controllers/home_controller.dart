import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/models/chat_model.dart';
import '../../../data/models/message_model.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../services/auth_service.dart';

class HomeController extends GetxController {
  final ChatRepository _chatRepository = ChatRepository();
  final AuthService _authService = Get.find<AuthService>();

  final RxList<ChatModel> chatList = <ChatModel>[].obs;
  final RxList<MessageModel> callHistory = <MessageModel>[].obs;
  final RxBool isLoading = true.obs;

  RealtimeChannel? _globalRealtimeChannel;

  String get currentUserId => _authService.currentUser.value?.id ?? '';

  @override
  void onInit() {
    super.onInit();
    loadUserChats();
    loadCallHistory();
    _subscribeToGlobalRealtime();
  }

  @override
  void onReady() {
    super.onReady();
    loadUserChats();
    loadCallHistory();
  }

  /// Subscribe to global message changes for live conversations list updates
  void _subscribeToGlobalRealtime() {
    _globalRealtimeChannel?.unsubscribe();
    _globalRealtimeChannel = Supabase.instance.client.channel('public:global_messages');
    _globalRealtimeChannel?.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'messages',
      callback: (_) {
        loadUserChatsSilently();
        loadCallHistory();
      },
    ).subscribe();
  }

  /// Load user active conversation list with loading indicator
  Future<void> loadUserChats() async {
    isLoading.value = true;
    try {
      final chats = await _chatRepository.getUserChats();
      debugPrint('DEBUG loadUserChats found ${chats.length} active chats');
      chatList.assignAll(chats);
    } catch (e) {
      debugPrint('DEBUG loadUserChats error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// Silent background update when new message arrives
  Future<void> loadUserChatsSilently() async {
    try {
      final chats = await _chatRepository.getUserChats();
      chatList.assignAll(chats);
    } catch (_) {}
  }

  /// Load recent call history for Calls tab
  Future<void> loadCallHistory() async {
    try {
      final calls = await _chatRepository.getCallHistory();
      callHistory.assignAll(calls);
    } catch (e) {
      debugPrint('DEBUG loadCallHistory error: $e');
    }
  }

  @override
  void onClose() {
    _globalRealtimeChannel?.unsubscribe();
    super.onClose();
  }
}
