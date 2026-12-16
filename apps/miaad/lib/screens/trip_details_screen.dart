import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import 'account_pages.dart';
import '../data/trips.dart';
import '../widgets/cancel_day.dart';
import '../widgets/trip_ticket.dart';
import '../widgets/ui.dart';

class TripDetailsScreen extends ConsumerWidget {
  const TripDetailsScreen({super.key, required this.orderId, required this.date});
  final String orderId;
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripsProvider).where((t) => t.order.id == orderId && t.date == date).firstOrNull;
    final text = Theme.of(context).textTheme;
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final slot = ref.watch(returnSlotsProvider).value?.where((s) => s.id == trip.day.returnSlotId).firstOrNull;
    final now = ref.watch(clockProvider)();
    final cancellable = trip.status != TripStatus.cancelled && canCancelDays(trip.order, now);

    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل الرحلة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          TripTicket(trip: trip),
          const SizedBox(height: 8),
          _Line(icon: Icons.place_outlined, label: 'نقطة الركوب', value: trip.stop.name),
          if (slot != null)
            _Line(
              icon: Icons.u_turn_left,
              label: 'الرجوع من الأكاديمية',
              value: slot.requiresFullVehicle ? '${slot.label} (لو العربية كملت، وإلا ٤:٠٠)' : slot.label,
            ),
          if (trip.status != TripStatus.cancelled) ...[
            const SizedBox(height: 20),
            Text('حجزك فين دلوقتي', style: text.titleMedium),
            const SizedBox(height: 4),
            _Progress(status: trip.status),
          ],
          const SizedBox(height: 20),
          Text('قبل ما تنزل', style: text.titleMedium),
          const SizedBox(height: 8),
          for (final line in const [
            'خليك في نقطة الركوب قبل الميعاد بـ ٥ دقايق.',
            'العربية مش هتستنى بعد ميعاد التحرك.',
            'لو مش هتنزل، الغي قبل قفل الخميس عشان فلوسك ترجعلك.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 9),
                    child: Icon(Icons.circle, size: 6, color: MiaadColors.amber),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line)),
                ],
              ),
            ),
          const SizedBox(height: 20),
          if (trip.status == TripStatus.awaitingPayment)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FilledButton.icon(
                onPressed: () => context.go('/pay/${trip.order.id}'),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('ادفع حجز الأسبوع'),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => openSupportWhatsapp(context, ref),
            icon: const Icon(Icons.chat_outlined),
            label: const Text('كلّمنا على واتساب'),
          ),
          TextButton.icon(
            onPressed: () => context.push('/account/complaint'),
            icon: const Icon(Icons.flag_outlined),
            label: const Text('بلّغ عن مشكلة'),
          ),
          if (cancellable)
            TextButton.icon(
              key: Key('cancel-${trip.date.weekday}'),
              style: TextButton.styleFrom(foregroundColor: MiaadColors.cancelled),
              onPressed: () async {
                if (await confirmAndCancelDay(context, ref, trip.order, trip.date) && context.mounted) {
                  context.go('/pay/${trip.order.id}');
                }
              },
              icon: const Icon(Icons.event_busy),
              label: const Text('الغي اليوم ده'),
            ),
        ],
      ),
    );
  }
}

/// Booking progress as stops on a line: done steps are ticked, the current one is amber.
class _Progress extends StatelessWidget {
  const _Progress({required this.status});
  final TripStatus status;

  static const _steps = [
    ('اتحجز', ''),
    ('صورة التحويل وصلت', 'حوّل المبلغ وارفع صورة التحويل.'),
    ('الدفع اتأكد', 'بنراجع التحويل، وهيوصلك إشعار.'),
    ('يوم الرحلة', 'كرسيك محجوز. خليك في نقطة الركوب بدري.'),
  ];

  @override
  Widget build(BuildContext context) {
    final current = switch (status) {
      TripStatus.awaitingPayment => 1,
      TripStatus.underReview => 2,
      TripStatus.confirmed => 3,
      _ => _steps.length,
    };
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        for (final (i, (title, hint)) in _steps.indexed)
          RouteStep(
            isFirst: i == 0,
            isLast: i == _steps.length - 1,
            active: i == current,
            marker: i < current ? '✓' : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: i > current ? text.bodyMedium?.copyWith(color: MiaadColors.muted) : text.titleSmall,
                  ),
                  if (i == current && hint.isNotEmpty) Text(hint, style: text.bodySmall),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MiaadColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: MiaadColors.ink, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: text.bodySmall),
                  Text(value, style: text.titleSmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
