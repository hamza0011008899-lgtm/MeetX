import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data/models/user_model.dart';
import '../data/repositories/auth_repository.dart';
import '../routes/app_pages.dart';
import 'call_service.dart';
import 'notification_service.dart';

class AuthService extends GetxService with WidgetsBindingObserver {
  final AuthRepository _authRepository = AuthRepository();

  /// Reactive observable holding the current logged-in user profile
  final Rx<UserModel?> currentUser = Rx<UserModel?>(null);

  /// Convenient getter to check if user is logged in
  bool get isAuthenticated => currentUser.value != null;

  StreamSubscription<AuthState>? _authStateSubscription;

  Future<AuthService> init() async {
    WidgetsBinding.instance.addObserver(this);

    // 1. Initial check on app startup
    await _loadInitialUser();

    // 2. Listen to real-time Supabase Auth state changes (login, logout, session refresh)
    _listenToAuthStateChanges();

    // 3. Mark user online
    updateOnlineStatus(true);

    return this;
  }

  /// Update online/offline presence status in database
  Future<void> updateOnlineStatus(bool isOnline) async {
    final uid = _authRepository.currentUser?.id;
    if (uid == null) return;
    try {
      await Supabase.instance.client.from('profiles').update({
        'is_online': isOnline,
        'last_seen': DateTime.now().toIso8601String(),
      }).eq('id', uid);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      updateOnlineStatus(true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      updateOnlineStatus(false);
    }
  }

  /// Load user profile if a valid session exists on app launch
  Future<void> _loadInitialUser() async {
    if (_authRepository.isAuthenticated) {
      final profile = await _authRepository.getCurrentProfile();
      currentUser.value = profile;
      if (profile != null) {
        Get.find<CallService>().listenForIncomingCalls(profile.id);
        Get.find<NotificationService>().listenForNotifications(profile.id);
      }
    } else {
      currentUser.value = null;
    }
  }

  /// Listen to Supabase Auth state changes dynamically
  void _listenToAuthStateChanges() {
    _authStateSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((data) async {
      final AuthChangeEvent event = data.event;

      if (event == AuthChangeEvent.signedIn) {
        final profile = await _authRepository.getCurrentProfile();
        currentUser.value = profile;
        if (profile != null) {
          Get.find<CallService>().listenForIncomingCalls(profile.id);
          Get.find<NotificationService>().listenForNotifications(profile.id);
        }
        updateOnlineStatus(true);
        if (Get.currentRoute != Routes.HOME) {
          Get.offAllNamed(Routes.HOME);
        }
      } else if (event == AuthChangeEvent.signedOut) {
        updateOnlineStatus(false);
        currentUser.value = null;
        Get.offAllNamed(Routes.AUTH);
      } else if (event == AuthChangeEvent.tokenRefreshed) {
        final profile = await _authRepository.getCurrentProfile();
        currentUser.value = profile;
      } else if (event == AuthChangeEvent.passwordRecovery) {
        _showPasswordResetDialog();
      }
    });
  }

  /// Show password reset dialog when deep link is clicked in email
  void _showPasswordResetDialog() {
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();

    Get.defaultDialog(
      title: 'Reset Password 🔒',
      titleStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            TextField(
              controller: newPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New Password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmPasswordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm Password',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      textConfirm: 'Update Password',
      textCancel: 'Cancel',
      confirmTextColor: Colors.white,
      buttonColor: const Color(0xFF6C5CE7),
      onConfirm: () async {
        final pass = newPasswordController.text.trim();
        final confirm = confirmPasswordController.text.trim();

        if (pass.isEmpty || confirm.isEmpty) {
          Get.snackbar('Error', 'Please enter and confirm your new password.', snackPosition: SnackPosition.BOTTOM);
          return;
        }

        if (pass != confirm) {
          Get.snackbar('Mismatch ⚠️', 'Passwords do not match.', snackPosition: SnackPosition.BOTTOM);
          return;
        }

        if (pass.length < 8 ||
            !RegExp(r'[A-Z]').hasMatch(pass) ||
            !RegExp(r'[0-9]').hasMatch(pass) ||
            !RegExp(r'[!@#$%^&*(),.?":{}|<>\-_=+]').hasMatch(pass)) {
          Get.snackbar(
            'Weak Password ⚠️',
            'Password must be at least 8 chars long with 1 uppercase letter, 1 number, and 1 special char.',
            snackPosition: SnackPosition.BOTTOM,
            duration: const Duration(seconds: 4),
          );
          return;
        }

        try {
          await _authRepository.changePassword(pass);
          Get.back();
          Get.snackbar('Success 🎉', 'Your password has been reset successfully.', snackPosition: SnackPosition.BOTTOM);
          Get.offAllNamed(Routes.HOME);
        } catch (e) {
          Get.snackbar('Error', 'Failed to update password.', snackPosition: SnackPosition.BOTTOM);
        }
      },
    );
  }

  /// Refresh the current user's profile from database
  Future<void> refreshUserProfile() async {
    final profile = await _authRepository.getCurrentProfile();
    currentUser.value = profile;
  }

  @override
  void onClose() {
    updateOnlineStatus(false);
    WidgetsBinding.instance.removeObserver(this);
    _authStateSubscription?.cancel();
    super.onClose();
  }
}
