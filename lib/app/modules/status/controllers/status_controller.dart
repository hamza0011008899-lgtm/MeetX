import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/status_model.dart';
import '../../../data/repositories/status_repository.dart';
import '../../../services/auth_service.dart';
import '../../../services/media_service.dart';

class StatusController extends GetxController {
  final StatusRepository _statusRepository = StatusRepository();
  final AuthService _authService = Get.find<AuthService>();
  final MediaService _mediaService = Get.find<MediaService>();

  final RxList<StatusModel> statuses = <StatusModel>[].obs;
  final RxBool isLoading = true.obs;
  final RxBool isPosting = false.obs;

  String get currentUserId => _authService.currentUser.value?.id ?? '';

  List<StatusModel> get myStatuses =>
      statuses.where((s) => s.userId == currentUserId).toList();

  List<StatusModel> get contactStatuses =>
      statuses.where((s) => s.userId != currentUserId).toList();

  @override
  void onInit() {
    super.onInit();
    loadStatuses();
  }

  /// Load active 24h statuses
  Future<void> loadStatuses() async {
    isLoading.value = true;
    try {
      final list = await _statusRepository.getContactStatuses();
      statuses.assignAll(list);
    } catch (e) {
      debugPrint('DEBUG loadStatuses error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// Post a photo status story with optional caption
  Future<void> postPhotoStatus(bool fromCamera, {String? caption}) async {
    final File? file = fromCamera
        ? await _mediaService.pickImageFromCamera()
        : await _mediaService.pickImageFromGallery();

    if (file == null) return;

    isPosting.value = true;
    try {
      await _statusRepository.postStatus(file: file, caption: caption);
      await loadStatuses();
      Get.snackbar(
        'Status Posted 📸',
        'Your status story is live for 24 hours.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Could not post status.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isPosting.value = false;
    }
  }

  /// Mark status as viewed
  Future<void> markViewed(StatusModel status) async {
    if (status.userId == currentUserId) return;
    try {
      await _statusRepository.markStatusViewed(status.id);
    } catch (_) {}
  }

  /// Delete status
  Future<void> deleteStatus(String statusId) async {
    try {
      await _statusRepository.deleteStatus(statusId);
      statuses.removeWhere((s) => s.id == statusId);
      Get.snackbar('Deleted', 'Status deleted.', snackPosition: SnackPosition.BOTTOM);
    } catch (_) {}
  }
}
