import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/media_service.dart';
import '../../services/supabase_service.dart';
import '../models/status_model.dart';
import '../models/user_model.dart';
import 'auth_repository.dart';

class StatusRepository {
  final SupabaseClient _client = Get.find<SupabaseService>().client;
  final MediaService _mediaService = Get.find<MediaService>();
  final AuthRepository _authRepository = AuthRepository();

  String? get currentUserId => _client.auth.currentUser?.id;

  /// Post a new 24-hour status story
  Future<void> postStatus({File? file, String? caption}) async {
    final uid = currentUserId;
    if (uid == null) return;

    String? publicUrl;
    if (file != null) {
      final fileName = 'status_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final path = 'statuses/$fileName';
      publicUrl = await _mediaService.uploadMedia(
        file: file,
        bucketName: 'chat_media',
        path: path,
        mimeType: 'image/jpeg',
      );
    }

    await _client.from('statuses').insert({
      'user_id': uid,
      'media_url': publicUrl,
      'caption': caption,
    });
  }

  /// Fetch active 24h statuses ONLY for contacts in current user's active chat list
  Future<List<StatusModel>> getContactStatuses() async {
    final uid = currentUserId;
    if (uid == null) return [];

    try {
      // 1. Fetch user's chat IDs to extract active contacts
      final myChatsResponse = await _client
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid);

      final chatIds = (myChatsResponse as List)
          .map((e) => e['chat_id'] as String)
          .toList();

      if (chatIds.isEmpty) return [];

      // 2. Fetch all contacts sharing these chat IDs (excluding self)
      final contactsResponse = await _client
          .from('chat_participants')
          .select('user_id')
          .filter('chat_id', 'in', chatIds)
          .neq('user_id', uid);

      final contactUserIds = (contactsResponse as List)
          .map((e) => e['user_id'] as String)
          .toSet()
          .toList();

      // Include self in IDs list so user sees their own status
      final targetUserIds = [uid, ...contactUserIds];

      // 3. Fetch active statuses created within the last 24 hours
      final cutoff = DateTime.now().subtract(const Duration(hours: 24)).toIso8601String();

      final response = await _client
          .from('statuses')
          .select()
          .filter('user_id', 'in', targetUserIds)
          .gte('created_at', cutoff)
          .order('created_at', ascending: false);

      final List<StatusModel> statuses = [];
      for (final json in response as List) {
        final userId = json['user_id'] as String;
        final profile = await _authRepository.getProfileById(userId);
        
        // Fetch viewers for this status if user is owner
        List<UserModel> viewers = [];
        if (userId == uid) {
          viewers = await getStatusViewers(json['id'] as String);
        }

        statuses.add(
          StatusModel.fromJson(
            json,
            userProfile: profile,
            viewersList: viewers,
          ),
        );
      }

      return statuses;
    } catch (e) {
      debugPrint('DEBUG getContactStatuses error: $e');
      return [];
    }
  }

  /// Mark status as viewed by current user
  Future<void> markStatusViewed(String statusId) async {
    final uid = currentUserId;
    if (uid == null) return;

    try {
      await _client.from('status_views').upsert({
        'status_id': statusId,
        'viewer_id': uid,
      });
    } catch (_) {}
  }

  /// Get list of users who viewed status (for status owner)
  Future<List<UserModel>> getStatusViewers(String statusId) async {
    try {
      final response = await _client
          .from('status_views')
          .select('viewer_id')
          .eq('status_id', statusId);

      final List<UserModel> viewers = [];
      for (final row in response as List) {
        final viewerId = row['viewer_id'] as String;
        final profile = await _authRepository.getProfileById(viewerId);
        if (profile != null) {
          viewers.add(profile);
        }
      }
      return viewers;
    } catch (e) {
      debugPrint('DEBUG getStatusViewers error: $e');
      return [];
    }
  }

  /// Delete a status story
  Future<void> deleteStatus(String statusId) async {
    await _client.from('statuses').delete().eq('id', statusId);
  }
}
