import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../widgets/ui.dart';

/// Shown after the student reports the transfer. The booking becomes
/// "confirmed" only when staff confirms the payment, so the wording says so.
class BookingDoneScreen extends ConsumerWidget {
  const BookingDoneScreen({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(ordersProvider).value?.where((o) => o.id == orderId).firstOrNull;
    final text = Theme.of(context).textTheme;
    if (order == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final paid = order.status == OrderStatus.paid;
    final first = order.days.firstOrNull;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            const _Celebration(),
            const SizedBox(height: 24),
            Text(
              paid ? 'تم تأكيد الحجز بنجاح 🎉' : 'تم إرسال حجزك 🎉',
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              paid ? 'كرسيك محجوز.' : 'هيتأكد أول ما نراجع التحويل، وهتوصلك رسالة.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: MiaadColors.muted),
            ),
            const SizedBox(height: 28),
            if (first != null)
              Panel(
                color: MiaadColors.infoBg,
                child: InfoRow(
                  icon: Icons.schedule,
                  label: 'أول رحلة — ${arabicDayMonth(first.date)}',
                  value: 'التحرك ${arabicClock(order.stop.departure)}',
                ),
              ),
            const SizedBox(height: 12),
            Panel(
              color: MiaadColors.infoBg,
              child: InfoRow(icon: Icons.location_on, label: 'نقطة الركوب', value: order.stop.name),
            ),
            const SizedBox(height: 12),
            Panel(
              color: MiaadColors.infoBg,
              child: InfoRow(
                icon: Icons.event_available,
                label: 'أيامك',
                value: order.days.map((d) => arabicWeekday(d.date)).join(' - '),
              ),
            ),
            const SizedBox(height: 32),
            FilledButton(
              key: const Key('back-home'),
              onPressed: () => context.go('/'),
              child: const Text('عودة للرئيسية'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Celebration extends StatelessWidget {
  const _Celebration();

  @override
  Widget build(BuildContext context) {
    const confetti = [
      (Offset(-70, -50), MiaadColors.yellow, 0.6),
      (Offset(70, -55), MiaadColors.info, -0.5),
      (Offset(-85, 10), MiaadColors.paid, 0.2),
      (Offset(85, 15), Color(0xFF8E5BD6), -0.3),
      (Offset(-50, 60), MiaadColors.cancelled, 0.9),
      (Offset(55, 62), MiaadColors.yellow, -0.8),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: SizedBox(
        height: 170,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final (offset, color, angle) in confetti)
              Transform.translate(
                offset: offset,
                child: Transform.rotate(
                  angle: angle,
                  child: Container(
                    width: 6,
                    height: 18,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ),
            Container(
              width: 120,
              height: 120,
              decoration: const BoxDecoration(color: MiaadColors.paidBg, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(color: MiaadColors.paid, shape: BoxShape.circle),
                child: const Icon(Icons.check_rounded, color: Colors.white, size: 56),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
