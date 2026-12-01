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
import '../../../services/auth_service.dart';
import '../../../services/media_service.dart';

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
      await _chatRepository.markMessagesAsRead(chatId);
      _scrollToBottom();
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
