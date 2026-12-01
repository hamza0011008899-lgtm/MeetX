import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../services/auth_service.dart';
import '../../../services/media_service.dart';

class ProfileController extends GetxController {
  final AuthRepository _authRepository = AuthRepository();
  final AuthService _authService = Get.find<AuthService>();
  final MediaService _mediaService = Get.find<MediaService>();

  final displayNameController = TextEditingController();
  final usernameController = TextEditingController();
  final bioController = TextEditingController();

  final RxBool isLoading = false.obs;
  final RxBool isUpdatingAvatar = false.obs;
  final RxBool isCheckingUsername = false.obs;
  final RxBool isUsernameAvailable = true.obs;

  final RxList<UserModel> blockedUsers = <UserModel>[].obs;

  UserModel? get currentUser => _authService.currentUser.value;

  @override
  void onInit() {
    super.onInit();
    _populateFields();
    loadBlockedUsers();
  }

  void _populateFields() {
    final user = currentUser;
    if (user != null) {
      displayNameController.text = user.displayName ?? '';
      usernameController.text = user.username;
      bioController.text = user.statusMessage ?? 'Hey there! I am using MeetX.';
    }
  }

  /// Real-time username availability check
  void onUsernameChanged(String value) async {
    final input = value.trim().toLowerCase();
    if (input.isEmpty || input == currentUser?.username) {
      isUsernameAvailable.value = true;
      isCheckingUsername.value = false;
      return;
    }

    isCheckingUsername.value = true;
    final available = await _authRepository.isUsernameAvailable(input);
    isUsernameAvailable.value = available;
    isCheckingUsername.value = false;
  }

  /// Update Profile Picture (Camera or Gallery)
  Future<void> updateAvatar(bool fromCamera) async {
    final File? file = fromCamera
        ? await _mediaService.pickImageFromCamera()
        : await _mediaService.pickImageFromGallery();

    if (file == null || currentUser == null) return;

    isUpdatingAvatar.value = true;
    try {
      final fileName = 'avatar_${currentUser!.id}.jpg';
      final path = 'avatars/$fileName';

      final publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'image/jpeg',
      );

      if (publicUrl != null) {
        await _authRepository.updateProfile(avatarUrl: publicUrl);
        await _authService.refreshUserProfile();
        Get.snackbar(
          'Profile Updated ✨',
          'Your profile picture has been updated.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not update profile picture.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isUpdatingAvatar.value = false;
    }
  }

  /// Save profile changes (Display Name, Username, Bio)
  Future<void> saveProfile() async {
    final newUsername = usernameController.text.trim().toLowerCase();
    final newDisplayName = displayNameController.text.trim();
    final newBio = bioController.text.trim();

    if (newUsername.isEmpty) {
      Get.snackbar('Error', 'Username cannot be empty.', snackPosition: SnackPosition.BOTTOM);
      return;
    }

    if (newUsername != currentUser?.username && !isUsernameAvailable.value) {
      Get.snackbar('Username Taken', 'This username is already taken by another user.', snackPosition: SnackPosition.BOTTOM);
      return;
    }

    isLoading.value = true;
    try {
      if (newUsername != currentUser?.username) {
        await _authRepository.updateUsername(newUsername);
      }

      await _authRepository.updateProfile(
        displayName: newDisplayName.isNotEmpty ? newDisplayName : newUsername,
        statusMessage: newBio,
      );

      await _authService.refreshUserProfile();

      Get.snackbar(
        'Success 🎉',
        'Profile updated successfully.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to save profile changes.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  /// Change Password
  Future<void> changePassword(String newPassword) async {
    if (newPassword.length < 6) {
      Get.snackbar('Error', 'Password must be at least 6 characters long.', snackPosition: SnackPosition.BOTTOM);
      return;
    }

    try {
      await _authRepository.changePassword(newPassword);
      Get.snackbar(
        'Password Updated 🔒',
        'Your password has been changed successfully.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not update password.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  /// Load Blocked Users
  Future<void> loadBlockedUsers() async {
    try {
      final list = await _authRepository.getBlockedUsers();
      blockedUsers.assignAll(list);
    } catch (_) {}
  }

  /// Unblock User
  Future<void> unblockUser(String targetUserId) async {
    try {
      await _authRepository.unblockUser(targetUserId);
      blockedUsers.removeWhere((u) => u.id == targetUserId);
      Get.snackbar(
        'Unblocked',
        'User has been unblocked.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not unblock user.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  /// Delete Account
  Future<void> deleteAccount() async {
    try {
      await _authRepository.deleteAccount();
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not delete account.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  @override
  void onClose() {
    displayNameController.dispose();
    usernameController.dispose();
    bioController.dispose();
    super.onClose();
  }
}
