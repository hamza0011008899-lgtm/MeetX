import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase_service.dart';
import '../models/chat_model.dart';
import '../models/message_model.dart';
import '../models/user_model.dart';
import 'auth_repository.dart';

class ChatRepository {
  final SupabaseClient _client = Get.find<SupabaseService>().client;

  String? get currentUserId => _client.auth.currentUser?.id;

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
    } catch (e) {
      debugPrint('DEBUG getProfileById error: $e');
      return null;
    }
  }

  /// Fetch all users or search by query (excluding self and blocked users)
  Future<List<UserModel>> searchUsers(String query) async {
    final uid = currentUserId;
    if (uid == null) return [];

    try {
      final q = query.trim().toLowerCase();
      final response = await _client
          .from('profiles')
          .select()
          .neq('id', uid)
          .limit(50);

      final list = (response as List).map((json) => UserModel.fromJson(json)).toList();

      // Filter out blocked contacts
      final blockedList = await AuthRepository().getBlockedUsers();
      final blockedIds = blockedList.map((u) => u.id).toSet();
      final filteredList = list.where((user) => !blockedIds.contains(user.id)).toList();

      if (q.isEmpty) return filteredList;

      return filteredList.where((user) {
        final username = user.username.toLowerCase();
        final displayName = (user.displayName ?? '').toLowerCase();
        return username.contains(q) || displayName.contains(q);
      }).toList();
    } catch (e) {
      debugPrint('DEBUG searchUsers error: $e');
      return [];
    }
  }

  /// Get or Create a 1-on-1 chat room with another user
  Future<String> getOrCreateSingleChat(String otherUserId) async {
    final uid = currentUserId;
    if (uid == null) throw Exception('User not authenticated');

    try {
      // 1. Fetch all chat_ids for current user
      final myChatsResponse = await _client
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid);

      final myChatIds = (myChatsResponse as List)
          .map((e) => e['chat_id'] as String)
          .toList();

      if (myChatIds.isNotEmpty) {
        // 2. Fetch all shared chats where otherUserId is also a participant
        final sharedChatResponse = await _client
            .from('chat_participants')
            .select('chat_id')
            .eq('user_id', otherUserId)
            .filter('chat_id', 'in', myChatIds);

        final sharedChatIds = (sharedChatResponse as List)
            .map((e) => e['chat_id'] as String)
            .toList();

        if (sharedChatIds.isNotEmpty) {
          // Find the non-group private chat among shared chats
          for (final cId in sharedChatIds) {
            final chatData = await _client
                .from('chats')
                .select('is_group')
                .eq('id', cId)
                .maybeSingle();

            if (chatData != null && chatData['is_group'] == false) {
              return cId;
            }
          }
        }
      }

      // 3. If no 1-on-1 private chat exists, create a new chat entry
      final newChatResponse = await _client
          .from('chats')
          .insert({'is_group': false})
          .select('id')
          .single();

      final newChatId = newChatResponse['id'] as String;

      // 4. Add both users to chat_participants
      await _client.from('chat_participants').insert([
        {'chat_id': newChatId, 'user_id': uid, 'is_admin': false},
        {'chat_id': newChatId, 'user_id': otherUserId, 'is_admin': false},
      ]);

      return newChatId;
    } catch (e) {
      debugPrint('DEBUG getOrCreateSingleChat error: $e');
      rethrow;
    }
  }

  /// Create a Group Chat room with multiple members
  Future<String> createGroupChat(String groupName, List<String> memberIds) async {
    final uid = currentUserId;
    if (uid == null) throw Exception('User not authenticated');

    try {
      // 1. Create group entry in chats table
      final newChatResponse = await _client
          .from('chats')
          .insert({'is_group': true, 'name': groupName})
          .select('id')
          .single();

      final newChatId = newChatResponse['id'] as String;

      // 2. Ensure creator is in participants with is_admin = true
      final allMemberIds = {uid, ...memberIds}.toList();

      final participantRows = allMemberIds.map((memberId) {
        return {
          'chat_id': newChatId,
          'user_id': memberId,
          'is_admin': memberId == uid,
        };
      }).toList();

      await _client.from('chat_participants').insert(participantRows);

      // 3. System message
      final creatorProfile = await getProfileById(uid);
      final creatorName = creatorProfile?.displayName ?? creatorProfile?.username ?? 'Admin';
      await sendMessage(
        chatId: newChatId,
        content: '$creatorName created group "$groupName"',
        type: 'system',
      );

      return newChatId;
    } catch (e) {
      debugPrint('DEBUG createGroupChat error: $e');
      rethrow;
    }
  }

  /// Fetch participants for a group with isAdmin flags
  Future<List<UserModel>> getGroupParticipants(String chatId) async {
    try {
      final response = await _client
          .from('chat_participants')
          .select('user_id, is_admin')
          .eq('chat_id', chatId);

      final List<UserModel> list = [];
      for (final row in response as List) {
        final userId = row['user_id'] as String;
        final isAdmin = row['is_admin'] as bool? ?? false;
        final profile = await getProfileById(userId);
        if (profile != null) {
          list.add(profile.copyWith(isAdmin: isAdmin));
        }
      }
      return list;
    } catch (e) {
      debugPrint('DEBUG getGroupParticipants error: $e');
      return [];
    }
  }

  /// Update group name or avatar URL
  Future<void> updateGroupInfo(String chatId, {String? name, String? avatarUrl}) async {
    final updates = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (name != null) updates['name'] = name;
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;

    await _client.from('chats').update(updates).eq('id', chatId);
  }

  /// Make a group member an admin
  Future<void> makeGroupAdmin({
    required String chatId,
    required String targetUserId,
    required String currentUserName,
    required String targetUserName,
  }) async {
    await _client
        .from('chat_participants')
        .update({'is_admin': true})
        .eq('chat_id', chatId)
        .eq('user_id', targetUserId);

    await sendMessage(
      chatId: chatId,
      content: '$currentUserName made $targetUserName an admin',
      type: 'system',
    );
  }

  /// Remove a member from group
  Future<void> removeGroupMember({
    required String chatId,
    required String targetUserId,
    required String currentUserName,
    required String targetUserName,
  }) async {
    await _client
        .from('chat_participants')
        .delete()
        .eq('chat_id', chatId)
        .eq('user_id', targetUserId);

    await sendMessage(
      chatId: chatId,
      content: '$currentUserName removed $targetUserName',
      type: 'system',
    );
  }

  /// Leave group
  Future<void> leaveGroup({
    required String chatId,
    required String currentUserName,
  }) async {
    final uid = currentUserId;
    if (uid == null) return;

    await _client
        .from('chat_participants')
        .delete()
        .eq('chat_id', chatId)
        .eq('user_id', uid);

    await sendMessage(
      chatId: chatId,
      content: '$currentUserName left the group',
      type: 'system',
    );
  }

  /// Add new members to group
  Future<void> addGroupMembers({
    required String chatId,
    required List<String> memberIds,
    required String currentUserName,
  }) async {
    final participantRows = memberIds
        .map((id) => {'chat_id': chatId, 'user_id': id, 'is_admin': false})
        .toList();

    await _client.from('chat_participants').insert(participantRows);

    for (final memberId in memberIds) {
      final profile = await getProfileById(memberId);
      final memberName = profile?.displayName ?? profile?.username ?? 'a member';
      await sendMessage(
        chatId: chatId,
        content: '$currentUserName added $memberName',
        type: 'system',
      );
    }
  }

  /// Fetch all active chat rooms for the logged-in user (completely filtering out blocked senders)
  Future<List<ChatModel>> getUserChats() async {
    final uid = currentUserId;
    if (uid == null) return [];

    try {
      final blockedUsers = await AuthRepository().getBlockedUsers();
      final blockedIds = blockedUsers.map((u) => u.id).toSet();

      // 1. Fetch user's chat IDs from chat_participants
      final myChatsResponse = await _client
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid);

      final chatIds = (myChatsResponse as List)
          .map((e) => e['chat_id'] as String)
          .toList();

      if (chatIds.isEmpty) return [];

      // 2. Fetch details for each chat room
      final List<ChatModel> chatList = [];

      for (final chatId in chatIds) {
        final chatData = await _client
            .from('chats')
            .select()
            .eq('id', chatId)
            .maybeSingle();

        if (chatData == null) continue;

        // Fetch participant user IDs for this chat
        final participantsResponse = await _client
            .from('chat_participants')
            .select('user_id')
            .eq('chat_id', chatId);

        final List<UserModel> participants = [];
        for (final row in participantsResponse as List) {
          final participantId = row['user_id'] as String;
          final profile = await getProfileById(participantId);
          if (profile != null) {
            participants.add(profile);
          }
        }

        // Fetch latest message EXCLUDING blocked senders
        final latestMessagesResponse = await _client
            .from('messages')
            .select()
            .eq('chat_id', chatId)
            .order('created_at', ascending: false)
            .limit(10);

        MessageModel? latestMessage;
        if (latestMessagesResponse.isNotEmpty) {
          final nonBlockedMsgs = (latestMessagesResponse as List)
              .where((json) => !blockedIds.contains(json['sender_id']))
              .toList();
          if (nonBlockedMsgs.isNotEmpty) {
            latestMessage = MessageModel.fromJson(nonBlockedMsgs.first);
          }
        }

        // Fetch unread count EXCLUDING blocked senders
        final unreadCountResponse = await _client
            .from('messages')
            .select('id, sender_id')
            .eq('chat_id', chatId)
            .neq('sender_id', uid)
            .eq('is_read', false);

        final unreadCount = (unreadCountResponse as List)
            .where((json) => !blockedIds.contains(json['sender_id']))
            .length;

        chatList.add(
          ChatModel.fromJson(
            chatData,
            currentUserId: uid,
            participantsList: participants,
            latestMessage: latestMessage,
            unreadCount: unreadCount,
          ),
        );
      }

      // Sort chats by most recent message / update timestamp
      chatList.sort((a, b) {
        final aTime = a.lastMessage?.createdAt ?? a.updatedAt ?? DateTime(1970);
        final bTime = b.lastMessage?.createdAt ?? b.updatedAt ?? DateTime(1970);
        return bTime.compareTo(aTime);
      });

      return chatList;
    } catch (e) {
      debugPrint('DEBUG getUserChats error: $e');
      return [];
    }
  }

  /// Fetch message history for a specific chat room
  Future<List<MessageModel>> getChatMessages(String chatId) async {
    try {
      final response = await _client
          .from('messages')
          .select()
          .eq('chat_id', chatId)
          .order('created_at', ascending: true);

      return (response as List).map((json) => MessageModel.fromJson(json)).toList();
    } catch (e) {
      debugPrint('DEBUG getChatMessages error: $e');
      return [];
    }
  }

  /// Clear all messages in a chat room
  Future<void> clearChatMessages(String chatId) async {
    await _client.from('messages').delete().eq('chat_id', chatId);
  }

  /// Remove chat from user's chat list completely
  Future<void> removeChatFromList(String chatId) async {
    final uid = currentUserId;
    if (uid == null) return;

    await _client
        .from('chat_participants')
        .delete()
        .eq('chat_id', chatId)
        .eq('user_id', uid);
  }

  /// Fetch recent call logs for Calls tab (with proper contact profile per user view)
  Future<List<MessageModel>> getCallHistory() async {
    final uid = currentUserId;
    if (uid == null) return [];

    try {
      final myChatsResponse = await _client
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid);

      final chatIds = (myChatsResponse as List)
          .map((e) => e['chat_id'] as String)
          .toList();

      if (chatIds.isEmpty) return [];

      final response = await _client
          .from('messages')
          .select()
          .filter('chat_id', 'in', chatIds)
          .eq('type', 'call')
          .order('created_at', ascending: false)
          .limit(50);

      final List<MessageModel> calls = [];
      for (final json in response as List) {
        final senderId = json['sender_id'] as String;
        final senderProfile = await getProfileById(senderId);

        // Fetch other participant in this chat for context
        final chatId = json['chat_id'] as String;
        final participants = await _client
            .from('chat_participants')
            .select('user_id')
            .eq('chat_id', chatId);

        UserModel? otherProfile;
        for (final p in participants as List) {
          final pId = p['user_id'] as String;
          if (pId != uid) {
            otherProfile = await getProfileById(pId);
            break;
          }
        }

        calls.add(
          MessageModel.fromJson({
            ...json,
            'profiles': (senderId == uid ? otherProfile : senderProfile)?.toJson(),
          }),
        );
      }
      return calls;
    } catch (e) {
      debugPrint('DEBUG getCallHistory error: $e');
      return [];
    }
  }

  /// Send a message in a chat room
  Future<MessageModel> sendMessage({
    required String chatId,
    required String content,
    String type = 'text',
    String? mediaUrl,
  }) async {
    final uid = currentUserId;
    if (uid == null) throw Exception('User not authenticated');

    return sendMessageFromUser(
      chatId: chatId,
      senderId: uid,
      content: content,
      type: type,
      mediaUrl: mediaUrl,
    );
  }

  /// Send a message on behalf of a specific user (for calls, sender_id is always call.callerId)
  Future<MessageModel> sendMessageFromUser({
    required String chatId,
    required String senderId,
    required String content,
    String type = 'text',
    String? mediaUrl,
  }) async {
    final messageResponse = await _client
        .from('messages')
        .insert({
          'chat_id': chatId,
          'sender_id': senderId,
          'content': content,
          'type': type,
          'media_url': mediaUrl,
          'is_read': false,
        })
        .select()
        .single();

    await _client
        .from('chats')
        .update({'updated_at': DateTime.now().toIso8601String()})
        .eq('id', chatId);

    return MessageModel.fromJson(messageResponse);
  }

  /// Delete a message by ID
  Future<void> deleteMessage(String messageId) async {
    await _client.from('messages').delete().eq('id', messageId);
  }

  /// Mark unread messages as read (EXCLUDING messages from blocked senders)
  Future<void> markMessagesAsRead(String chatId) async {
    final uid = currentUserId;
    if (uid == null) return;

    final blockedUsers = await AuthRepository().getBlockedUsers();
    final blockedIds = blockedUsers.map((u) => u.id).toList();

    var query = _client
        .from('messages')
        .update({'is_read': true})
        .eq('chat_id', chatId)
        .neq('sender_id', uid)
        .eq('is_read', false);

    if (blockedIds.isNotEmpty) {
      for (final bId in blockedIds) {
        query = query.neq('sender_id', bId);
      }
    }

    await query;
  }

  /// Subscribe to Realtime WebSocket messages and read receipts for a specific chat
  RealtimeChannel subscribeToMessages(
    String chatId,
    void Function(MessageModel message) onNewMessage, {
    void Function(String messageId, bool isRead)? onMessageUpdated,
  }) {
    final channel = _client.channel('public:messages:$chatId');

    Future<UserModel?> fetchProfile(String uid) => getProfileById(uid);

    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'chat_id',
        value: chatId,
      ),
      callback: (payload) async {
        if (payload.eventType == PostgresChangeEvent.insert) {
          final newRecord = payload.newRecord;
          final senderId = newRecord['sender_id'] as String;

          final senderProfile = await fetchProfile(senderId);

          final message = MessageModel.fromJson({
            ...newRecord,
            'profiles': senderProfile?.toJson(),
          });

          onNewMessage(message);
        } else if (payload.eventType == PostgresChangeEvent.update) {
          final updatedRecord = payload.newRecord;
          final messageId = updatedRecord['id'] as String;
          final isRead = updatedRecord['is_read'] as bool? ?? false;
          onMessageUpdated?.call(messageId, isRead);
        }
      },
    ).subscribe();

    return channel;
  }
}
