import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/user_model.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../theme/app_colors.dart';

class UserProfileView extends StatefulWidget {
  final UserModel user;

  const UserProfileView({super.key, required this.user});

  @override
  State<UserProfileView> createState() => _UserProfileViewState();
}

class _UserProfileViewState extends State<UserProfileView> {
  final AuthRepository _authRepository = AuthRepository();
  bool _isBlocked = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _checkBlockStatus();
  }

  Future<void> _checkBlockStatus() async {
    final blocked = await _authRepository.isUserBlocked(widget.user.id);
    if (mounted) {
      setState(() {
        _isBlocked = blocked;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleBlock() async {
    setState(() => _isLoading = true);
    if (_isBlocked) {
      await _authRepository.unblockUser(widget.user.id);
      Get.snackbar('Unblocked', '${widget.user.displayName ?? widget.user.username} has been unblocked.', snackPosition: SnackPosition.BOTTOM);
    } else {
      await _authRepository.blockUser(widget.user.id);
      Get.snackbar('Blocked', '${widget.user.displayName ?? widget.user.username} has been blocked.', snackPosition: SnackPosition.BOTTOM);
    }
    await _checkBlockStatus();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.user.displayName ?? widget.user.username;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              // Large Avatar
              Center(
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, AppColors.accentGradientEnd],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withAlpha(80),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: CircleAvatar(
                    radius: 56,
                    backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                    backgroundImage: widget.user.avatarUrl != null ? NetworkImage(widget.user.avatarUrl!) : null,
                    child: widget.user.avatarUrl == null
                        ? Text(
                            (name.isNotEmpty ? name[0] : 'C').toUpperCase(),
                            style: const TextStyle(fontSize: 42, fontWeight: FontWeight.bold, color: AppColors.primary),
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Name & Username
              Text(
                name,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                '@${widget.user.username}',
                style: TextStyle(fontSize: 14, color: isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight),
              ),
              const SizedBox(height: 16),

              // Bio Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(isDark ? 30 : 6),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('About / Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                    const SizedBox(height: 6),
                    Text(
                      widget.user.statusMessage ?? 'Hey there! I am using MeetX.',
                      style: const TextStyle(fontSize: 14.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // Block / Unblock Button
              _isLoading
                  ? const CircularProgressIndicator(color: AppColors.primary)
                  : SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        icon: Icon(_isBlocked ? Icons.lock_open_rounded : Icons.block_rounded),
                        label: Text(_isBlocked ? 'Unblock Contact' : 'Block Contact', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isBlocked ? AppColors.primary : Colors.redAccent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _toggleBlock,
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
