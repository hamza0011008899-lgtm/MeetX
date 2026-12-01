import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/chat_model.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/chat_repository.dart';
import '../../../routes/app_pages.dart';
import '../../../services/auth_service.dart';
import '../../../services/media_service.dart';

class GroupDetailsController extends GetxController {
  final ChatRepository _chatRepository = ChatRepository();
  final AuthService _authService = Get.find<AuthService>();
  final MediaService _mediaService = Get.find<MediaService>();

  late final String chatId;
  late final ChatModel? chat;

  final RxList<UserModel> members = <UserModel>[].obs;
  final RxBool isLoading = true.obs;
  final RxBool isUpdatingAvatar = false.obs;
  final RxString groupName = ''.obs;
  final RxString groupAvatarUrl = ''.obs;

  String get currentUserId => _authService.currentUser.value?.id ?? '';
  String get currentUserName =>
      _authService.currentUser.value?.displayName ??
      _authService.currentUser.value?.username ??
      'User';

  bool get isCurrentUserAdmin {
    final me = members.firstWhereOrNull((m) => m.id == currentUserId);
    return me?.isAdmin ?? false;
  }

  @override
  void onInit() {
    super.onInit();
    Map<String, dynamic> args = {};
    if (Get.arguments is Map<String, dynamic>) {
      args = Get.arguments as Map<String, dynamic>;
    } else if (Get.arguments is Map) {
      args = Map<String, dynamic>.from(Get.arguments as Map);
    }

    chatId = args['chatId'] as String? ?? '';
    chat = args['chat'] as ChatModel?;
    groupName.value = chat?.name ?? (args['groupName'] as String?) ?? 'Group Chat';
    groupAvatarUrl.value = chat?.avatarUrl ?? '';

    if (chatId.isNotEmpty) {
      loadGroupDetails();
    }
  }

  /// Load group participants & details
  Future<void> loadGroupDetails() async {
    isLoading.value = true;
    try {
      final list = await _chatRepository.getGroupParticipants(chatId);
      members.assignAll(list);
    } catch (e) {
      debugPrint('DEBUG loadGroupDetails error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// Update Group Name
  Future<void> updateGroupName(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;

    try {
      await _chatRepository.updateGroupInfo(chatId, name: trimmed);
      groupName.value = trimmed;
      Get.snackbar('Group Updated', 'Group name updated to "$trimmed"', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not update group name.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Update Group Picture
  Future<void> updateGroupAvatar(bool fromCamera) async {
    final File? file = fromCamera
        ? await _mediaService.pickImageFromCamera()
        : await _mediaService.pickImageFromGallery();

    if (file == null) return;

    isUpdatingAvatar.value = true;
    try {
      final fileName = 'group_avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final path = 'groups/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'image/jpeg',
      );

      if (publicUrl != null) {
        await _chatRepository.updateGroupInfo(chatId, avatarUrl: publicUrl);
        groupAvatarUrl.value = publicUrl;
        Get.snackbar('Photo Updated', 'Group photo updated.', snackPosition: SnackPosition.BOTTOM);
      }
    } catch (e) {
      Get.snackbar('Error', 'Could not update group photo.', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isUpdatingAvatar.value = false;
    }
  }

  /// Make member an admin
  Future<void> makeAdmin(UserModel targetMember) async {
    final targetName = targetMember.displayName ?? targetMember.username;
    try {
      await _chatRepository.makeGroupAdmin(
        chatId: chatId,
        targetUserId: targetMember.id,
        currentUserName: currentUserName,
        targetUserName: targetName,
      );
      await loadGroupDetails();
      Get.snackbar('Admin Promoted 🌟', '$targetName is now a group admin.', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not make admin.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Remove member from group
  Future<void> removeMember(UserModel targetMember) async {
    final targetName = targetMember.displayName ?? targetMember.username;
    try {
      await _chatRepository.removeGroupMember(
        chatId: chatId,
        targetUserId: targetMember.id,
        currentUserName: currentUserName,
        targetUserName: targetName,
      );
      await loadGroupDetails();
      Get.snackbar('Member Removed', '$targetName was removed from group.', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not remove member.', snackPosition: SnackPosition.BOTTOM);
    }
  }

  /// Leave Group
  Future<void> leaveGroup() async {
    try {
      await _chatRepository.leaveGroup(
        chatId: chatId,
        currentUserName: currentUserName,
      );
      Get.offAllNamed(Routes.HOME);
      Get.snackbar('Left Group', 'You left "$groupName"', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Could not leave group.', snackPosition: SnackPosition.BOTTOM);
    }
  }
}
