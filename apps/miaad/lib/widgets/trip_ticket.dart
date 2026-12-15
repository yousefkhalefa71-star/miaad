import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../data/trips.dart';
import 'ui.dart';

/// A booked day as a paper ticket: date, departure time, the route with the student's stop, status on the stub.
class TripTicket extends ConsumerWidget {
  const TripTicket({super.key, required this.trip, this.onTap});
  final TripDay trip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final stop = trip.stop;
    // One road: every stop in order, then the academy.
    final route = ref.watch(stopsProvider).value ?? const [];
    final mine = route.indexWhere((s) => s.id == stop.id);

    return Ticket(
      onTap: onTap,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(arabicShortDate(trip.date), style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
          Text(arabicClock(stop.departure), style: miaadDisplay.copyWith(fontSize: 44, height: 1.25)),
          const SizedBox(height: 6),
          RouteDots(count: mine < 0 ? 1 : route.length, mine: mine < 0 ? 0 : mine),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text('من ${stop.name}', style: text.bodySmall, overflow: TextOverflow.ellipsis),
              ),
              Text('الأكاديمية', style: text.bodySmall),
            ],
          ),
        ],
      ),
      stub: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(arabicWeekday(trip.date), style: miaadDisplay.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          StatusText.forTrip(trip.status, stacked: true),
        ],
      ),
    );
  }
}

/// The ticket's place before anything is booked.
class EmptyTicket extends StatelessWidget {
  const EmptyTicket({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Ticket(
      outlined: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('مفيش رحلات محجوزة لسه', style: text.titleMedium),
          const SizedBox(height: 4),
          Text('احجز أيامك، وتذكرتك هتظهر هنا.', style: text.bodySmall),
        ],
      ),
      stub: const Icon(Icons.confirmation_number_outlined, color: MiaadColors.muted, size: 30),
    );
  }
}
