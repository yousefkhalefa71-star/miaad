import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/captain.dart';
import '../../data/providers.dart';
import '../../widgets/ui.dart';
import '../data/staff_session.dart';

final _tripDayProvider = NotifierProvider<_TripDay, DateTime>(_TripDay.new);

class _TripDay extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = ref.watch(clockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  void select(DateTime day) => state = day;
}

final dayTripsProvider = FutureProvider<List<Trip>>(
  (ref) => ref.watch(repositoryProvider).staffDayTrips(ref.watch(_tripDayProvider)),
);

/// The day's trips (built from paid bookings), who captains each, and attendance as it comes in.
class TripsScreen extends ConsumerWidget {
  const TripsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final days = {today, ...operatingDays(bookableWeek(now))}.where((d) => !d.isBefore(today)).toList();
    final selected = ref.watch(_tripDayProvider);
    final canAssign = can(
      ref.watch(currentStaffProvider)?.role ?? StaffRole.assistant,
      Permission.assignVehiclesAndCaptains,
    );
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('رحلات اليوم'),
        actions: [
          IconButton(
            tooltip: 'حدّث',
            onPressed: () => ref.invalidate(dayTripsProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in days)
                ChoiceChip(
                  label: Text(d == today ? 'النهارده' : arabicDayMonth(d)),
                  selected: d == selected,
                  onSelected: (_) => ref.read(_tripDayProvider.notifier).select(d),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'الرحلات بتتعمل من الحجوزات المدفوعة. اختار كابتن من ركاب كل رحلة: هو اللي بيعلّم الحضور '
            'ويدوس «اتحركنا»، والركاب بيجيلهم إشعار.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 12),
          switch (ref.watch(dayTripsProvider)) {
            AsyncData(value: final trips) when trips.isEmpty => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('مفيش رحلات اليوم ده. مفيش حجوزات مدفوعة لسه.')),
            ),
            AsyncData(value: final trips) => Column(
              children: [for (final t in trips) _TripRow(trip: t, canAssign: canAssign)],
            ),
            AsyncError(:final error) => Text(messageForRpcError('$error')),
            _ => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        ],
      ),
    );
  }
}

class _TripRow extends ConsumerWidget {
  const _TripRow({required this.trip, required this.canAssign});
  final Trip trip;
  final bool canAssign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final t = trip;
    final marked = t.count(Attendance.present) + t.count(Attendance.absent);
    final phase = switch (t.phase) {
      TripPhase.planned => ('لسه ماتحركتش', MiaadColors.muted),
      TripPhase.departed => ('في الطريق', MiaadColors.pending),
      TripPhase.arrived => ('وصلت', MiaadColors.paid),
    };
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MiaadColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: Row(
                children: [
                  Text(arabicClock(t.departs), style: miaadDisplay.copyWith(fontSize: 26)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.toCampus ? 'من ${t.label}' : t.label, style: text.titleSmall),
                        StatusText(label: phase.$1, color: phase.$2),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 170,
              child: Text(
                // Attendance only means something once the captain starts marking.
                marked == 0
                    ? '${arabicDigits(t.riders.length)} راكب'
                    : '${arabicDigits(t.riders.length)} راكب · ركب ${arabicDigits(t.count(Attendance.present))}'
                          ' · ماجاش ${arabicDigits(t.count(Attendance.absent))}',
              ),
            ),
            if (canAssign)
              SizedBox(
                width: 260,
                child: DropdownButton<String?>(
                  isExpanded: true,
                  key: Key('captain-${t.id}'),
                  value: t.captainId,
                  hint: const Text('اختار كابتن'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('من غير كابتن')),
                    for (final r in t.riders)
                      DropdownMenuItem(value: r.studentId, child: Text('${r.name} · ${r.stop}')),
                  ],
                  onChanged: (id) async {
                    try {
                      await ref.read(repositoryProvider).staffSetTripCaptain(t.id, id);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
                      }
                    }
                    ref.invalidate(dayTripsProvider);
                  },
                ),
              )
            else
              Text('الكابتن: ${t.captainName ?? 'لسه'}'),
            // Staff can run the checklist themselves when there's no captain.
            OutlinedButton(onPressed: () => context.push('/captain/${t.id}'), child: const Text('افتح الكشف')),
          ],
        ),
      ),
    );
  }
}
