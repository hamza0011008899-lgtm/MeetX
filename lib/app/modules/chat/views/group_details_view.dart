import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/user_model.dart';
import '../../../theme/app_colors.dart';
import '../controllers/group_details_controller.dart';

class GroupDetailsView extends StatelessWidget {
  const GroupDetailsView({super.key});

  void _showEditNameDialog(BuildContext context, GroupDetailsController controller) {
    final textController = TextEditingController(text: controller.groupName.value);
    Get.defaultDialog(
      title: 'Edit Group Name',
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: textController,
          decoration: const InputDecoration(
            hintText: 'Enter new group name',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      textConfirm: 'Save',
      textCancel: 'Cancel',
      confirmTextColor: Colors.white,
      buttonColor: AppColors.primary,
      onConfirm: () {
        Get.back();
        controller.updateGroupName(textController.text.trim());
      },
    );
  }

  void _showMemberOptions(BuildContext context, GroupDetailsController controller, UserModel member) {
    final name = member.displayName ?? member.username;

    Get.bottomSheet(
      SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? AppColors.darkSurface
                : AppColors.lightSurface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.grey.withAlpha(100),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (!member.isAdmin)
                ListTile(
                  leading: const Icon(Icons.star_rounded, color: AppColors.primary),
                  title: Text('Make $name Admin'),
                  onTap: () {
                    Get.back();
                    controller.makeAdmin(member);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.remove_circle_outline_rounded, color: Colors.redAccent),
                title: Text('Remove $name', style: const TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Get.back();
                  controller.removeMember(member);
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
    final controller = Get.put(GroupDetailsController());
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Info', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        child: Obx(() {
          if (controller.isLoading.value) {
            return const Center(child: CircularProgressIndicator(color: AppColors.primary));
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                // Group Avatar & Name
                Center(
                  child: Stack(
                    children: [
                      Container(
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
                          backgroundImage: controller.groupAvatarUrl.value.isNotEmpty
                              ? NetworkImage(controller.groupAvatarUrl.value)
                              : null,
                          child: controller.groupAvatarUrl.value.isEmpty
                              ? const Icon(Icons.groups_rounded, size: 48, color: AppColors.primary)
                              : null,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: GestureDetector(
                          onTap: () => controller.updateGroupAvatar(false),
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
                const SizedBox(height: 16),

                // Group Name Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      controller.groupName.value,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _showEditNameDialog(context, controller),
                      child: const Icon(Icons.edit_rounded, color: AppColors.primary, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${controller.members.length} Members',
                  style: TextStyle(fontSize: 13, color: isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight),
                ),
                const SizedBox(height: 24),

                // Group Members Card List
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(18),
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Group Members', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primary)),
                          if (controller.isCurrentUserAdmin)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withAlpha(30),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text('Admin Access', style: TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.bold)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: controller.members.length,
                        separatorBuilder: (context, index) => const Divider(height: 12),
                        itemBuilder: (context, index) {
                          final member = controller.members[index];
                          final isMe = member.id == controller.currentUserId;
                          final name = member.displayName ?? member.username;

                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: AppColors.primary.withAlpha(40),
                              backgroundImage: member.avatarUrl != null ? NetworkImage(member.avatarUrl!) : null,
                              child: member.avatarUrl == null
                                  ? Text(
                                      (name.isNotEmpty ? name[0] : 'U').toUpperCase(),
                                      style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold),
                                    )
                                  : null,
                            ),
                            title: Row(
                              children: [
                                Text(isMe ? 'You ($name)' : name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                                if (member.isAdmin) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text('Admin', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text('@${member.username}', style: TextStyle(fontSize: 12, color: isDark ? AppColors.textSecondaryDark : AppColors.textSecondaryLight)),
                            onTap: (controller.isCurrentUserAdmin && !isMe)
                                ? () => _showMemberOptions(context, controller, member)
                                : null,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),

                // Leave Group Button
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.exit_to_app_rounded),
                    label: const Text('Leave Group', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      Get.defaultDialog(
                        title: 'Leave Group',
                        middleText: 'Are you sure you want to leave this group?',
                        textConfirm: 'Leave',
                        textCancel: 'Cancel',
                        confirmTextColor: Colors.white,
                        buttonColor: Colors.redAccent,
                        onConfirm: () {
                          Get.back();
                          controller.leaveGroup();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
