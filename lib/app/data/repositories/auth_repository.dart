import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase_service.dart';
import '../models/user_model.dart';

class AuthRepository {
  final SupabaseClient _client = Get.find<SupabaseService>().client;

  /// Returns the currently authenticated Supabase Auth User
  User? get currentUser => _client.auth.currentUser;

  /// Check if a user is currently logged in
  bool get isAuthenticated => currentUser != null;

  /// Register a new user with email, password, and username
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String username,
    String? displayName,
  }) async {
    final response = await _client.auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: 'io.supabase.meetx://login-callback',
      data: {
        'username': username,
        'display_name': displayName ?? username,
      },
    );
    return response;
  }

  /// Sign in an existing user with email and password
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    return response;
  }

  /// Check if email is already registered in profiles database
  Future<bool> isEmailRegistered(String email) async {
    final q = email.trim().toLowerCase();
    if (q.isEmpty) return false;

    try {
      final response = await _client
          .from('profiles')
          .select('id')
          .eq('email', q)
          .maybeSingle();

      return response != null;
    } catch (e) {
      debugPrint('DEBUG isEmailRegistered error: $e');
      return false;
    }
  }

  /// Sign in using Google OAuth
  Future<bool> signInWithGoogle() async {
    return await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: 'io.supabase.meetx://login-callback',
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

  /// Send password reset email
  Future<void> resetPassword(String email) async {
    await _client.auth.resetPasswordForEmail(
      email,
      redirectTo: 'io.supabase.meetx://login-callback',
    );
  }

  /// Change user password
  Future<void> changePassword(String newPassword) async {
    await _client.auth.updateUser(
      UserAttributes(password: newPassword),
    );
  }

  /// Sign out the current user session
  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  /// Delete user account
  Future<void> deleteAccount() async {
    final uid = currentUser?.id;
    if (uid == null) return;

    await _client.from('profiles').delete().eq('id', uid);
    await signOut();
  }

  /// Check if username is available (not taken by another user)
  Future<bool> isUsernameAvailable(String username) async {
    final uid = currentUser?.id;
    final q = username.trim().toLowerCase();
    if (q.isEmpty) return false;

    try {
      final response = await _client
          .from('profiles')
          .select('id')
          .eq('username', q);

      final list = response as List;
      if (list.isEmpty) return true;
      if (uid != null && list.length == 1 && list.first['id'] == uid) return true;
      return false;
    } catch (e) {
      debugPrint('DEBUG isUsernameAvailable error: $e');
      return false;
    }
  }

  /// Update username
  Future<void> updateUsername(String newUsername) async {
    final uid = currentUser?.id;
    if (uid == null) return;

    await _client.from('profiles').update({
      'username': newUsername.trim().toLowerCase(),
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', uid);
  }

  /// Fetch the full profile of the currently logged-in user from database
  Future<UserModel?> getCurrentProfile() async {
    final user = currentUser;
    if (user == null) return null;

    try {
      final response = await _client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();

      if (response != null) {
        return UserModel.fromJson(response, userEmail: user.email);
      } else {
        // Auto-create missing profile row if trigger didn't run
        final meta = user.userMetadata ?? {};
        final username = meta['username'] as String? ?? user.email?.split('@').first ?? 'user_${user.id.substring(0, 5)}';
        final displayName = meta['display_name'] as String? ?? meta['full_name'] as String? ?? meta['name'] as String? ?? user.email?.split('@').first;
        final avatarUrl = meta['avatar_url'] as String? ?? meta['picture'] as String?;

        await _client.from('profiles').upsert({
          'id': user.id,
          'email': user.email,
          'username': username,
          'display_name': displayName,
          'avatar_url': avatarUrl,
          'status_message': 'Hey there! I am using MeetX.',
          'is_online': true,
        });

        return UserModel(
          id: user.id,
          email: user.email ?? '',
          username: username,
          displayName: displayName,
          avatarUrl: avatarUrl,
          isOnline: true,
        );
      }
    } catch (e) {
      debugPrint('DEBUG getCurrentProfile error: $e');
    }

    // Fallback: construct UserModel directly from Auth User metadata
    final meta = user.userMetadata ?? {};
    return UserModel(
      id: user.id,
      email: user.email ?? '',
      username: meta['username'] as String? ?? user.email?.split('@').first ?? 'user',
      displayName: meta['display_name'] as String? ?? meta['full_name'] as String? ?? meta['name'] as String? ?? user.email?.split('@').first,
      avatarUrl: meta['avatar_url'] as String? ?? meta['picture'] as String?,
    );
  }

  /// Fetch profile by user ID
  Future<UserModel?> getProfileById(String userId) async {
    try {
      final response = await _client
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();

      if (response == null) return null;

      return UserModel.fromJson(response);
    } catch (_) {
      return null;
    }
  }

  /// Update current user profile details
  Future<void> updateProfile({
    String? displayName,
    String? statusMessage,
    String? avatarUrl,
  }) async {
    final user = currentUser;
    if (user == null) return;

    final updates = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (displayName != null) updates['display_name'] = displayName;
    if (statusMessage != null) updates['status_message'] = statusMessage;
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;

    await _client.from('profiles').update(updates).eq('id', user.id);
  }

  /// Check if target user is blocked by current user
  Future<bool> isUserBlocked(String targetUserId) async {
    final uid = currentUser?.id;
    if (uid == null) return false;

    try {
      final response = await _client
          .from('blocks')
          .select('id')
          .eq('blocker_id', uid)
          .eq('blocked_id', targetUserId)
          .maybeSingle();

      return response != null;
    } catch (_) {
      return false;
    }
  }

  /// Block a user
  Future<void> blockUser(String targetUserId) async {
    final uid = currentUser?.id;
    if (uid == null) return;

    await _client.from('blocks').upsert({
      'blocker_id': uid,
      'blocked_id': targetUserId,
    });
  }

  /// Unblock a user
  Future<void> unblockUser(String targetUserId) async {
    final uid = currentUser?.id;
    if (uid == null) return;

    await _client
        .from('blocks')
        .delete()
        .eq('blocker_id', uid)
        .eq('blocked_id', targetUserId);
  }

  /// Get list of blocked users
  Future<List<UserModel>> getBlockedUsers() async {
    final uid = currentUser?.id;
    if (uid == null) return [];

    try {
      final response = await _client
          .from('blocks')
          .select('blocked_id')
          .eq('blocker_id', uid);

      final List<UserModel> blockedList = [];
      for (final row in response as List) {
        final blockedId = row['blocked_id'] as String;
        final profile = await getProfileById(blockedId);
        if (profile != null) {
          blockedList.add(profile);
        }
      }
      return blockedList;
    } catch (e) {
      debugPrint('DEBUG getBlockedUsers error: $e');
      return [];
    }
  }
}
