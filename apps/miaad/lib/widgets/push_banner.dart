import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../push/push.dart';
import 'ui.dart';

/// Asks the student to turn on phone notifications. [explain] also says why
/// they can't (blocked, or an iPhone that needs the app on the home screen).
class PushBanner extends ConsumerWidget {
  const PushBanner({super.key, this.explain = false});
  final bool explain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pushStateProvider).value;
    return switch (state) {
      'default' => NoticeBanner(
        key: const Key('enable-push'),
        icon: Icons.notifications_active_outlined,
        color: MiaadColors.info,
        background: MiaadColors.infoBg,
        text: 'دوس هنا وفعّل الإشعارات، عشان يوصلك تأكيد الدفع وتذكير الخميس حتى والتطبيق مقفول.',
        onTap: () async {
          try {
            final token = await enablePush();
            if (token != null) await ref.read(repositoryProvider).savePushToken(token);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('مقدرناش نفعّل الإشعارات، جرّب تاني')));
            }
          }
          ref.invalidate(pushStateProvider);
        },
      ),
      'denied' when explain => const NoticeBanner(
        icon: Icons.notifications_off_outlined,
        color: MiaadColors.muted,
        background: MiaadColors.background,
        text: 'الإشعارات مقفولة من الإعدادات. افتحها من هناك لو عاوزها توصلك والتطبيق مقفول.',
      ),
      // Only the iPhone browser needs this; the Android app is set up in the build.
      'unsupported' when explain && kIsWeb => const NoticeBanner(
        icon: Icons.ios_share,
        color: MiaadColors.muted,
        background: MiaadColors.background,
        text: 'على الآيفون: من زرار المشاركة اختار "إضافة إلى الشاشة الرئيسية"، وافتح ميعاد من هناك عشان الإشعارات توصلك.',
      ),
      _ => const SizedBox.shrink(),
    };
  }
}
