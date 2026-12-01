import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../data/models/status_model.dart';
import '../../../theme/app_colors.dart';
import '../controllers/status_controller.dart';

class StatusStoryView extends StatefulWidget {
  final StatusModel status;

  const StatusStoryView({super.key, required this.status});

  @override
  State<StatusStoryView> createState() => _StatusStoryViewState();
}

class _StatusStoryViewState extends State<StatusStoryView> {
  final StatusController _controller = Get.find<StatusController>();
  double _progress = 0.0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller.markViewed(widget.status);
    _startProgressTimer();
  }

  void _startProgressTimer() {
    _timer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (mounted) {
        setState(() {
          _progress += 0.01;
          if (_progress >= 1.0) {
            _timer?.cancel();
            Get.back();
          }
        });
      }
    });
  }

  void _showViewersList(BuildContext context) {
    _timer?.cancel();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Get.bottomSheet(
      SafeArea(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.withAlpha(100),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.remove_red_eye_rounded, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(
                    'Viewed by (${widget.status.viewers.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.status.viewers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('No views yet', style: TextStyle(color: Colors.grey)),
                )
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.status.viewers.length,
                  itemBuilder: (context, index) {
                    final viewer = widget.status.viewers[index];
                    final name = viewer.displayName ?? viewer.username;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundImage: viewer.avatarUrl != null ? NetworkImage(viewer.avatarUrl!) : null,
                        child: viewer.avatarUrl == null ? Text(name[0].toUpperCase()) : null,
                      ),
                      title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('@${viewer.username}', style: const TextStyle(fontSize: 12)),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    ).then((_) => _startProgressTimer());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.status.userId == _controller.currentUserId;
    final userName = widget.status.user?.displayName ?? widget.status.user?.username ?? 'User';

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Status Photo or Text Body
            Positioned.fill(
              child: widget.status.mediaUrl != null
                  ? Image.network(
                      widget.status.mediaUrl!,
                      fit: BoxFit.contain,
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(30),
                        child: Text(
                          widget.status.caption ?? '',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                    ),
            ),

            // Top Progress Bar & Header
            Positioned(
              top: 10,
              left: 16,
              right: 16,
              child: Column(
                children: [
                  LinearProgressIndicator(
                    value: _progress,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                    minHeight: 3,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: AppColors.primary,
                        backgroundImage: widget.status.user?.avatarUrl != null
                            ? NetworkImage(widget.status.user!.avatarUrl!)
                            : null,
                        child: widget.status.user?.avatarUrl == null
                            ? Text(userName[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(userName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                          const Text('24h Story', style: TextStyle(color: Colors.white70, fontSize: 11)),
                        ],
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                        onPressed: () => Get.back(),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Bottom Caption & View Count (For Owner)
            Positioned(
              bottom: 24,
              left: 20,
              right: 20,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.status.mediaUrl != null && widget.status.caption != null && widget.status.caption!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(140),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        widget.status.caption!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 15),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (isOwner)
                    GestureDetector(
                      onTap: () => _showViewersList(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(40),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.remove_red_eye_rounded, color: Colors.white, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              '${widget.status.viewers.length} views',
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
