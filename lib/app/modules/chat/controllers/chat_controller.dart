import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../data/models/chat_model.dart';
import '../../../data/models/message_model.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../services/ai_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/media_service.dart';
import '../../../theme/app_colors.dart';

class ChatController extends GetxController {
  final ChatRepository _chatRepository = ChatRepository();
  final AuthRepository _authRepository = AuthRepository();
  final AuthService _authService = Get.find<AuthService>();
  final MediaService _mediaService = Get.find<MediaService>();

  final messageInputController = TextEditingController();
  final scrollController = ScrollController();

  late final String chatId;
  late final UserModel? targetUser;
  late final ChatModel? chat;
  late final bool isGroup;
  late final String title;

  final RxList<MessageModel> messages = <MessageModel>[].obs;
  final RxBool isLoading = true.obs;
  final RxBool isSending = false.obs;
  final RxBool isUploadingMedia = false.obs;
  final RxBool isPartnerTyping = false.obs;
  final RxBool isLeftGroup = false.obs;
  final RxBool isTargetUserBlocked = false.obs;
  final RxBool isSummarizing = false.obs;
  final RxString firstUnreadMessageId = ''.obs;

  final RxBool isRecordingVoiceNote = false.obs;
  final RxInt recordingSeconds = 0.obs;
  Timer? _recordTimer;

  final RxBool isEmojiPickerVisible = false.obs;

  RealtimeChannel? _realtimeChannel;
  Timer? _typingTimer;
  Timer? _broadcastDebounce;

  String get currentUserId => _authService.currentUser.value?.id ?? '';

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments as Map<String, dynamic>? ?? {};
    chatId = args['chatId'] as String? ?? '';
    targetUser = args['targetUser'] as UserModel?;
    chat = args['chat'] as ChatModel?;

    isGroup = chat?.isGroup ?? (targetUser == null);

    if (chat != null) {
      title = chat!.getChatTitle(currentUserId);
    } else if (targetUser != null) {
      title = targetUser!.displayName ?? targetUser!.username;
    } else {
      title = args['chatTitle'] as String? ?? 'Group Chat';
    }

    if (chatId.isNotEmpty) {
      _loadChatHistory();
      _subscribeToRealtime();
      _checkBlockedStatus();
    }
  }

  Future<void> _checkBlockedStatus() async {
    if (!isGroup && targetUser != null) {
      isTargetUserBlocked.value = await _authRepository.isUserBlocked(targetUser!.id);
    }
  }

  Future<void> unblockTargetUser() async {
    if (targetUser == null) return;
    try {
      await _authRepository.unblockUser(targetUser!.id);
      isTargetUserBlocked.value = false;
      Get.snackbar(
        'Unblocked',
        'You unblocked ${targetUser!.displayName ?? targetUser!.username}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Could not unblock user.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Toggle in-app Emoji Picker
  void toggleEmojiPicker() {
    if (isEmojiPickerVisible.value) {
      isEmojiPickerVisible.value = false;
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
      isEmojiPickerVisible.value = true;
    }
  }

  /// Append selected emoji to message field
  void onEmojiSelected(String emoji) {
    messageInputController.text += emoji;
    onTextChanged(messageInputController.text);
  }

  /// Summarize recent or unread messages using trained AI model
  Future<void> summarizeChatHistory(BuildContext context) async {
    if (messages.isEmpty) {
      Get.snackbar('No Messages', 'There are no messages to summarize.', snackPosition: SnackPosition.BOTTOM);
      return;
    }

    isSummarizing.value = true;
    final aiService = Get.find<AiService>();

    try {
      final summary = await aiService.summarizeMessages(messages);
      if (Get.context != null) {
        _showAiSummaryDialog(Get.context!, summary);
      }
    } catch (e) {
      Get.snackbar('AI Error', 'Could not generate summary.', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isSummarizing.value = false;
    }
  }

  /// Summarize unread messages specifically
  Future<void> summarizeUnreadMessagesOnly(BuildContext context) async {
    final unreadMsgs = messages.where((m) => m.senderId != currentUserId && !m.isRead).toList();
    final targetList = unreadMsgs.isNotEmpty ? unreadMsgs : messages;

    isSummarizing.value = true;
    final aiService = Get.find<AiService>();

    try {
      final summary = await aiService.summarizeMessages(targetList);
      if (Get.context != null) {
        _showAiSummaryDialog(Get.context!, summary);
      }
    } catch (e) {
      Get.snackbar('AI Error', 'Could not generate summary.', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isSummarizing.value = false;
    }
  }

  void _showAiSummaryDialog(BuildContext context, String summary) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Get.dialog(
      Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withAlpha(30),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, color: AppColors.primary, size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'AI Catch-Up Summary ✨',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBackground : AppColors.lightBackground,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  summary,
                  style: const TextStyle(fontSize: 14, height: 1.4),
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () => Get.back(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Got it!'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Load initial message history for this chat room
  Future<void> _loadChatHistory() async {
    isLoading.value = true;
    try {
      if (isGroup) {
        final participants = await _chatRepository.getGroupParticipants(chatId);
        final isMember = participants.any((m) => m.id == currentUserId);
        isLeftGroup.value = !isMember;
      }

      final history = await _chatRepository.getChatMessages(chatId);

      // Filter out messages from blocked users
      final blockedUsers = await _authRepository.getBlockedUsers();
      final blockedIds = blockedUsers.map((u) => u.id).toSet();

      final filteredHistory = history.where((m) => !blockedIds.contains(m.senderId)).toList();

      messages.assignAll(filteredHistory);

      // Detect first unread message before marking read
      final unreadIndex = messages.indexWhere((m) => m.senderId != currentUserId && !m.isRead);
      if (unreadIndex != -1) {
        firstUnreadMessageId.value = messages[unreadIndex].id;
      } else {
        firstUnreadMessageId.value = '';
      }

      _scrollToFirstUnreadOrBottom(unreadIndex);

      // Mark messages as read in database (so badge disappears next time chat is opened)
      await _chatRepository.markMessagesAsRead(chatId);
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to load message history.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void _scrollToFirstUnreadOrBottom(int unreadIndex) {
    Future.delayed(const Duration(milliseconds: 150), () {
      if (scrollController.hasClients) {
        if (unreadIndex != -1) {
          final targetOffset = (unreadIndex * 75.0).clamp(0.0, scrollController.position.maxScrollExtent);
          scrollController.animateTo(
            targetOffset,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        } else {
          scrollController.animateTo(
            scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  /// Subscribe to live WebSocket messages & typing indicators for this room
  void _subscribeToRealtime() {
    _realtimeChannel = _chatRepository.subscribeToMessages(
      chatId,
      (newMessage) async {
        // Filter out messages from blocked users
        final isBlocked = await _authRepository.isUserBlocked(newMessage.senderId);
        if (isBlocked) {
          debugPrint('DEBUG Ignored message from blocked user ${newMessage.senderId}');
          return;
        }

        // Avoid duplicate messages if already added
        if (!messages.any((m) => m.id == newMessage.id)) {
          messages.add(newMessage);
          _scrollToBottom();
          if (newMessage.senderId != currentUserId) {
            _chatRepository.markMessagesAsRead(chatId);
          }
        }
      },
      onMessageUpdated: (messageId, isRead) {
        // Live update blue ticks on sender's screen instantly!
        final index = messages.indexWhere((m) => m.id == messageId);
        if (index != -1) {
          messages[index] = messages[index].copyWith(isRead: isRead);
        }
      },
    );

    // Listen to real-time typing broadcasts
    _realtimeChannel?.onBroadcast(
      event: 'typing',
      callback: (payload) async {
        final senderId = payload['sender_id'] as String?;
        if (senderId != null && senderId != currentUserId) {
          final isBlocked = await _authRepository.isUserBlocked(senderId);
          if (!isBlocked) {
            isPartnerTyping.value = true;
            _typingTimer?.cancel();
            _typingTimer = Timer(const Duration(seconds: 2), () {
              isPartnerTyping.value = false;
            });
          }
        }
      },
    );
  }

  /// Broadcast typing status to partner
  void onTextChanged(String text) {
    if (text.isEmpty) {
      isPartnerTyping.value = false;
    }

    if (_broadcastDebounce?.isActive ?? false) return;
    _broadcastDebounce = Timer(const Duration(milliseconds: 800), () {});

    _realtimeChannel?.sendBroadcastMessage(
      event: 'typing',
      payload: {'sender_id': currentUserId},
    );
  }

  /// Send a text message
  Future<void> sendMessage() async {
    if (isLeftGroup.value) return;

    final text = messageInputController.text.trim();
    if (text.isEmpty) return;

    messageInputController.clear();
    isSending.value = true;

    try {
      final sentMessage = await _chatRepository.sendMessage(
        chatId: chatId,
        content: text,
      );

      if (!messages.any((m) => m.id == sentMessage.id)) {
        messages.add(sentMessage);
        _scrollToBottom();
      }
    } catch (e) {
      Get.snackbar(
        'Failed to Send',
        'Could not send message. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isSending.value = false;
    }
  }

  /// Send an Image Message (Camera or Gallery)
  Future<void> sendImage(bool fromCamera) async {
    if (isLeftGroup.value) return;

    final File? file = fromCamera
        ? await _mediaService.pickImageFromCamera()
        : await _mediaService.pickImageFromGallery();

    if (file == null) return;

    isUploadingMedia.value = true;
    try {
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
      final path = '$chatId/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'image/jpeg',
      );

      if (publicUrl != null) {
        final sentMessage = await _chatRepository.sendMessage(
          chatId: chatId,
          content: '📷 Photo',
          type: 'image',
          mediaUrl: publicUrl,
        );

        if (!messages.any((m) => m.id == sentMessage.id)) {
          messages.add(sentMessage);
          _scrollToBottom();
        }
      }
    } catch (e) {
      Get.snackbar(
        'Storage Error',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    } finally {
      isUploadingMedia.value = false;
    }
  }

  /// Send a Video Message (.mp4)
  Future<void> sendVideo() async {
    if (isLeftGroup.value) return;

    final File? file = await _mediaService.pickVideo();
    if (file == null) return;

    isUploadingMedia.value = true;
    try {
      final fileName = 'vid_${DateTime.now().millisecondsSinceEpoch}.mp4';
      final path = '$chatId/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'video/mp4',
      );

      if (publicUrl != null) {
        final sentMessage = await _chatRepository.sendMessage(
          chatId: chatId,
          content: '🎥 Video',
          type: 'video',
          mediaUrl: publicUrl,
        );

        if (!messages.any((m) => m.id == sentMessage.id)) {
          messages.add(sentMessage);
          _scrollToBottom();
        }
      }
    } catch (e) {
      Get.snackbar(
        'Video Upload Error',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    } finally {
      isUploadingMedia.value = false;
    }
  }

  /// Send a Document/File Message (.pdf, .doc, .zip, etc.)
  Future<void> sendDocument() async {
    if (isLeftGroup.value) return;

    final File? file = await _mediaService.pickDocument();
    if (file == null) return;

    isUploadingMedia.value = true;
    try {
      final rawName = file.path.split('/').last.split('\\').last;
      final fileName = 'doc_${DateTime.now().millisecondsSinceEpoch}_$rawName';
      final path = '$chatId/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'application/octet-stream',
      );

      if (publicUrl != null) {
        final sentMessage = await _chatRepository.sendMessage(
          chatId: chatId,
          content: rawName,
          type: 'file',
          mediaUrl: publicUrl,
        );

        if (!messages.any((m) => m.id == sentMessage.id)) {
          messages.add(sentMessage);
          _scrollToBottom();
        }
      }
    } catch (e) {
      Get.snackbar(
        'Upload Error',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    } finally {
      isUploadingMedia.value = false;
    }
  }

  /// Start recording voice note
  Future<void> startVoiceRecording() async {
    if (isLeftGroup.value) return;

    final success = await _mediaService.startAudioRecording();
    if (success) {
      isRecordingVoiceNote.value = true;
      recordingSeconds.value = 0;
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        recordingSeconds.value++;
      });
    }
  }

  /// Stop and send voice note
  Future<void> stopAndSendVoiceNote() async {
    if (isLeftGroup.value) return;

    _recordTimer?.cancel();
    isRecordingVoiceNote.value = false;

    final file = await _mediaService.stopAudioRecording();
    if (file == null || recordingSeconds.value < 1) return;

    isUploadingMedia.value = true;
    try {
      final fileName = 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final path = '$chatId/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'audio/m4a',
      );

      if (publicUrl != null) {
        final sentMessage = await _chatRepository.sendMessage(
          chatId: chatId,
          content: '🎙️ Voice Note',
          type: 'audio',
          mediaUrl: publicUrl,
        );

        if (!messages.any((m) => m.id == sentMessage.id)) {
          messages.add(sentMessage);
          _scrollToBottom();
        }
      }
    } catch (e) {
      Get.snackbar(
        'Voice Upload Error',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    } finally {
      isUploadingMedia.value = false;
      recordingSeconds.value = 0;
    }
  }

  /// Cancel voice recording
  Future<void> cancelVoiceRecording() async {
    _recordTimer?.cancel();
    isRecordingVoiceNote.value = false;
    recordingSeconds.value = 0;
    await _mediaService.cancelAudioRecording();
  }

  /// Copy message text to clipboard
  void copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    Get.snackbar(
      'Copied 📋',
      'Message copied to clipboard',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 2),
    );
  }

  /// Delete message by ID
  Future<void> deleteMessage(MessageModel message) async {
    try {
      await _chatRepository.deleteMessage(message.id);
      messages.removeWhere((m) => m.id == message.id);
      Get.snackbar(
        'Deleted 🗑️',
        'Message deleted',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not delete message.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (scrollController.hasClients) {
        scrollController.animateTo(
          scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void onClose() {
    _recordTimer?.cancel();
    _typingTimer?.cancel();
    _broadcastDebounce?.cancel();
    _realtimeChannel?.unsubscribe();
    messageInputController.dispose();
    scrollController.dispose();
    super.onClose();
  }
}
