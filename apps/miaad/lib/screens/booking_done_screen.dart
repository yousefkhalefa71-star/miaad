import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../data/trips.dart';
import '../widgets/trip_ticket.dart';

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
    final ticket = first == null
        ? null
        : ref.watch(tripsProvider).where((t) => t.order.id == order.id && t.date == first.date).firstOrNull;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          children: [
            Text(
              paid ? 'تم تأكيد الحجز بنجاح 🎉' : 'تم إرسال حجزك 🎉',
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              paid ? 'كرسيك محجوز.' : 'هيتأكد أول ما نراجع التحويل، وهتوصلك رسالة.',
              style: text.bodyMedium?.copyWith(color: MiaadColors.muted),
            ),
            const SizedBox(height: 28),
            if (ticket != null) _PrintedTicket(child: TripTicket(trip: ticket)),
            const SizedBox(height: 16),
            Text('أيامك', style: text.bodySmall),
            Text(order.days.map((d) => arabicWeekday(d.date)).join('، '), style: text.titleSmall),
            const SizedBox(height: 32),
            FilledButton(
              key: const Key('back-home'),
              onPressed: () => context.go('/'),
              child: const Text('ارجع للرئيسية'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ticket comes out of the machine's slot, once.
class _PrintedTicket extends StatelessWidget {
  const _PrintedTicket({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 12,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: MiaadColors.ink, borderRadius: BorderRadius.circular(6)),
        ),
        ClipRect(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: still ? 0 : 1, end: 0),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => FractionalTranslation(translation: Offset(0, -t), child: child),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: child),
          ),
        ),
      ],
    );
  }
}
