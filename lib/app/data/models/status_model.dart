import 'user_model.dart';

class StatusModel {
  final String id;
  final String userId;
  final String? mediaUrl;
  final String? caption;
  final DateTime createdAt;
  final UserModel? user;
  final List<UserModel> viewers;

  StatusModel({
    required this.id,
    required this.userId,
    this.mediaUrl,
    this.caption,
    required this.createdAt,
    this.user,
    this.viewers = const [],
  });

  factory StatusModel.fromJson(Map<String, dynamic> json, {UserModel? userProfile, List<UserModel>? viewersList}) {
    return StatusModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      mediaUrl: json['media_url'] as String?,
      caption: json['caption'] as String?,
      createdAt: DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now(),
      user: userProfile ?? (json['profiles'] != null ? UserModel.fromJson(json['profiles'] as Map<String, dynamic>) : null),
      viewers: viewersList ?? [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'media_url': mediaUrl,
      'caption': caption,
      'created_at': createdAt.toIso8601String(),
    };
  }

  bool get isExpired {
    return DateTime.now().difference(createdAt).inHours >= 24;
  }
}
