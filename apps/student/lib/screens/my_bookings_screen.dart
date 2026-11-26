import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/trips.dart';
import '../widgets/ui.dart';

/// "رحلاتي": upcoming and past trips, one card per day.
class MyBookingsScreen extends ConsumerWidget {
  const MyBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final upcoming = ref.watch(upcomingTripsProvider);
    final past = ref.watch(pastTripsProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('رحلاتي')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: const Color(0xFFE6E9F0), borderRadius: BorderRadius.circular(24)),
                child: TabBar(
                  indicator: BoxDecoration(color: MiaadColors.navy, borderRadius: BorderRadius.circular(20)),
                  indicatorSize: TabBarIndicatorSize.tab,
                  dividerColor: Colors.transparent,
                  labelColor: Colors.white,
                  unselectedLabelColor: MiaadColors.muted,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                  tabs: const [
                    Tab(text: 'الرحلات القادمة', height: 40),
                    Tab(text: 'السابقة', height: 40),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _TripList(trips: upcoming, empty: 'مفيش رحلات جاية — احجز أسبوعك من الرئيسية.'),
                  _TripList(trips: past, empty: 'لسه مفيش رحلات سابقة.'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripList extends StatelessWidget {
  const _TripList({required this.trips, required this.empty});
  final List<TripDay> trips;
  final String empty;

  @override
  Widget build(BuildContext context) {
    if (trips.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(empty, textAlign: TextAlign.center),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: trips.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) => TripCard(trip: trips[i]),
    );
  }
}

class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip});
  final TripDay trip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final date = trip.date.toIso8601String().substring(0, 10);
    return Panel(
      key: Key('trip-$date'),
      onTap: () => context.go('/trips/${trip.order.id}/$date'),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 18, color: MiaadColors.navy),
                    const SizedBox(width: 8),
                    Text(arabicDayMonth(trip.date), style: text.titleSmall),
                  ],
                ),
                const SizedBox(height: 6),
                Text(arabicClock(trip.stop.departure), style: text.titleMedium),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.location_on, size: 16, color: MiaadColors.muted),
                    const SizedBox(width: 4),
                    Expanded(child: Text(trip.stop.name, style: text.bodySmall)),
                  ],
                ),
              ],
            ),
          ),
          StatusPill.forTrip(trip.status),
        ],
      ),
    );
  }
}
