import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:zego_uikit_prebuilt_call/zego_uikit_prebuilt_call.dart';
import '../../../routes/app_pages.dart';
import '../../../services/call_service.dart';

class CallView extends StatelessWidget {
  const CallView({super.key});

  @override
  Widget build(BuildContext context) {
    final callService = Get.find<CallService>();

    return Scaffold(
      backgroundColor: const Color(0xFF161224),
      body: Obx(() {
        final call = callService.currentCall.value;
        if (call == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (Get.currentRoute == Routes.CALL || Get.currentRoute == Routes.INCOMING_CALL) {
              Get.until((route) => route.settings.name != Routes.CALL && route.settings.name != Routes.INCOMING_CALL);
            }
          });
          return const SizedBox.shrink();
        }

        return SafeArea(
          child: ZegoUIKitPrebuiltCall(
            appID: callService.zegoAppId,
            appSign: callService.zegoAppSign,
            userID: callService.myUserId,
            userName: callService.myUserName,
            callID: call.id,
            config: call.hasVideo
                ? ZegoUIKitPrebuiltCallConfig.oneOnOneVideoCall()
                : ZegoUIKitPrebuiltCallConfig.oneOnOneVoiceCall(),
            events: ZegoUIKitPrebuiltCallEvents(
              onCallEnd: (event, defaultAction) {
                defaultAction();
                callService.endCall();
              },
            ),
          ),
        );
      }),
    );
  }
}
