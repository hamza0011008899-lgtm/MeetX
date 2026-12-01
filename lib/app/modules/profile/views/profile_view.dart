import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../theme/app_colors.dart';
import '../controllers/profile_controller.dart';
import 'blocked_contacts_view.dart';

class ProfileView extends StatelessWidget {
  const ProfileView({super.key});

  void _showChangePasswordDialog(BuildContext context, ProfileController controller) {
    final passwordController = TextEditingController();
    Get.defaultDialog(
      title: 'Change Password',
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: passwordController,
          obscureText: true,
          decoration: const InputDecoration(
            hintText: 'Enter new password',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      textConfirm: 'Update',
      textCancel: 'Cancel',
      confirmTextColor: Colors.white,
      buttonColor: AppColors.primary,
      onConfirm: () {
        Get.back();
        controller.changePassword(passwordController.text.trim());
      },
    );
  }

  void _showAvatarOptions(BuildContext context, ProfileController controller) {
    Get.bottomSheet(
      SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? AppColors.darkSurface
                : AppColors.lightSurface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded, color: Colors.pinkAccent),
                title: const Text('Take Photo'),
                onTap: () {
                  Get.back();
                  controller.updateAvatar(true);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: AppColors.primary),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Get.back();
                  controller.updateAvatar(false);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = Get.put(ProfileController());
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile Settings', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              // Avatar Photo with Edit Button Overlay
              Center(
                child: Stack(
                  children: [
                    Obx(
                      () => Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [AppColors.primary, AppColors.accentGradientEnd],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withAlpha(80),
                              blurRadius: 16,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: CircleAvatar(
                          radius: 54,
                          backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                          backgroundImage: controller.currentUser?.avatarUrl != null
                              ? NetworkImage(controller.currentUser!.avatarUrl!)
                              : null,
                          child: controller.currentUser?.avatarUrl == null
                              ? Text(
                                  (controller.currentUser?.displayName ?? controller.currentUser?.username ?? 'U')[0].toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: GestureDetector(
                        onTap: () => _showAvatarOptions(context, controller),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // Display Name Field
              TextField(
                controller: controller.displayNameController,
                decoration: InputDecoration(
                  labelText: 'Display Name',
                  prefixIcon: const Icon(Icons.person_rounded, color: AppColors.primary),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 16),

              // Username Field with Real-Time Validation
              Obx(
                () => TextField(
                  controller: controller.usernameController,
                  onChanged: controller.onUsernameChanged,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    prefixIcon: const Icon(Icons.alternate_email_rounded, color: AppColors.primary),
                    suffixIcon: controller.isCheckingUsername.value
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : (controller.isUsernameAvailable.value
                            ? const Icon(Icons.check_circle_rounded, color: Colors.green)
                            : const Icon(Icons.cancel_rounded, color: Colors.redAccent)),
                    helperText: controller.isUsernameAvailable.value
                        ? 'Username is available'
                        : 'Username is already taken!',
                    helperStyle: TextStyle(
                      color: controller.isUsernameAvailable.value ? Colors.green : Colors.redAccent,
                    ),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Bio / Status Message Field
              TextField(
                controller: controller.bioController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'About / Status',
                  prefixIcon: const Icon(Icons.info_outline_rounded, color: AppColors.primary),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 24),

              // Save Changes Button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: controller.saveProfile,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Save Profile Changes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),

              // Settings Options List
              ListTile(
                leading: Icon(
                  isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                  color: AppColors.primary,
                ),
                title: const Text('Dark Mode'),
                subtitle: Text(
                  isDark ? 'Electric Violet Dark Theme' : 'Electric Purple Light Theme',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Switch(
                  value: isDark,
                  activeColor: AppColors.primary,
                  onChanged: (value) {
                    Get.changeThemeMode(value ? ThemeMode.dark : ThemeMode.light);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.lock_rounded, color: AppColors.primary),
                title: const Text('Change Password'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                onTap: () => _showChangePasswordDialog(context, controller),
              ),
              ListTile(
                leading: const Icon(Icons.block_rounded, color: AppColors.primary),
                title: const Text('Blocked Contacts'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                onTap: () => Get.to(() => const BlockedContactsView()),
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever_rounded, color: Colors.redAccent),
                title: const Text('Delete Account', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                onTap: () {
                  Get.defaultDialog(
                    title: 'Delete Account',
                    middleText: 'Are you sure you want to permanently delete your account? This action cannot be undone.',
                    textConfirm: 'Delete',
                    textCancel: 'Cancel',
                    confirmTextColor: Colors.white,
                    buttonColor: Colors.redAccent,
                    onConfirm: () {
                      Get.back();
                      controller.deleteAccount();
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
