import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../data/trips.dart';
import '../widgets/cancel_day.dart';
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
        padding: const EdgeInsets.all(16),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoRow(icon: Icons.calendar_today_outlined, value: arabicDayMonth(trip.date)),
                const SizedBox(height: 14),
                InfoRow(icon: Icons.schedule, label: 'التحرك', value: arabicClock(trip.stop.departure)),
                const SizedBox(height: 14),
                InfoRow(
                  icon: Icons.location_on,
                  label: 'نقطة الركوب',
                  value: '${trip.stop.name} — ${trip.stop.zoneName}',
                ),
                if (slot != null) ...[
                  const SizedBox(height: 14),
                  InfoRow(
                    icon: Icons.u_turn_left,
                    label: 'الرجوع من الأكاديمية',
                    value: slot.requiresFullVehicle ? '${slot.label} (لو العربية كملت، وإلا ٤:٠٠)' : slot.label,
                  ),
                ],
                const SizedBox(height: 20),
                Center(child: StatusPill.forTrip(trip.status, large: true)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('تعليمات مهمة:', style: text.titleMedium),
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
                    padding: EdgeInsets.only(top: 8),
                    child: Icon(Icons.circle, size: 6, color: MiaadColors.navy),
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
                style: FilledButton.styleFrom(backgroundColor: MiaadColors.yellow, foregroundColor: MiaadColors.navy),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('ادفع حجز الأسبوع'),
              ),
            ),
          FilledButton.icon(
            onPressed: () =>
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('هيفتح واتساب الإدارة لما الرقم يتضاف.'))),
            icon: const Icon(Icons.phone_outlined),
            label: const Text('تواصل معنا'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () =>
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('الإبلاغ عن مشكلة هيتوصل في الخطوة الجاية.'))),
            icon: const Icon(Icons.warning_amber_rounded),
            label: const Text('إبلاغ عن مشكلة'),
          ),
          if (cancellable) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              key: Key('cancel-${trip.date.weekday}'),
              style: TextButton.styleFrom(foregroundColor: MiaadColors.cancelled),
              onPressed: () async {
                if (await confirmAndCancelDay(context, ref, trip.order, trip.date) && context.mounted) {
                  context.go('/pay/${trip.order.id}');
                }
              },
              icon: const Icon(Icons.event_busy),
              label: const Text('إلغاء اليوم ده'),
            ),
          ],
        ],
      ),
    );
  }
}
