import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/models/chat_model.dart';
import '../../../data/models/message_model.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../services/auth_service.dart';

class HomeController extends GetxController {
  final ChatRepository _chatRepository = ChatRepository();
  final AuthRepository _authRepository = AuthRepository();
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

  /// Clear all messages in chat history (item stays in chat list with fallback subtitle)
  Future<void> clearConversation(ChatModel chat) async {
    try {
      await _chatRepository.clearChatMessages(chat.id);
      await loadUserChatsSilently();
      Get.snackbar('Chat Cleared', 'Conversation history has been cleared.', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not clear chat messages.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Remove chat tile from list completely
  Future<void> deleteChatFromList(ChatModel chat) async {
    try {
      await _chatRepository.removeChatFromList(chat.id);
      chatList.removeWhere((c) => c.id == chat.id);
      Get.snackbar('Deleted', 'Chat removed from list.', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not remove chat.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Stealth Block user (user is not notified)
  Future<void> blockUserStealth(UserModel targetUser) async {
    final name = targetUser.displayName ?? targetUser.username;
    try {
      await _authRepository.blockUser(targetUser.id);
      Get.snackbar('Blocked', '$name has been blocked.', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not block user.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Leave group from home long-press menu
  Future<void> leaveGroupFromHome(ChatModel chat) async {
    final myName = _authService.currentUser.value?.displayName ?? _authService.currentUser.value?.username ?? 'User';
    try {
      await _chatRepository.leaveGroup(
        chatId: chat.id,
        currentUserName: myName,
      );
      await loadUserChatsSilently();
      Get.snackbar('Left Group', 'You left "${chat.name}"', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not leave group.', snackPosition: SnackPosition.BOTTOM);
    }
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
