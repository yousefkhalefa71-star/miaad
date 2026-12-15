import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/trips.dart';
import '../widgets/ui.dart';

/// "رحلاتي": upcoming and past trips, one line per day.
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
            const TabBar(
              indicatorColor: MiaadColors.amber,
              indicatorWeight: 3,
              indicatorSize: TabBarIndicatorSize.label,
              dividerColor: MiaadColors.line,
              labelColor: MiaadColors.ink,
              unselectedLabelColor: MiaadColors.muted,
              labelStyle: TextStyle(fontFamily: miaadFont, fontWeight: FontWeight.w700, fontSize: 15),
              unselectedLabelStyle: TextStyle(fontFamily: miaadFont, fontWeight: FontWeight.w500, fontSize: 15),
              tabs: [
                Tab(text: 'الجاية', height: 44),
                Tab(text: 'اللي فاتت', height: 44),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _TripList(trips: upcoming, empty: 'مفيش رحلات جاية. احجز أسبوعك من الرئيسية.'),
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: trips.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) => TripCard(trip: trips[i]),
    );
  }
}

/// One day in "رحلاتي": time, day and stop, status.
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip});
  final TripDay trip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final date = trip.date.toIso8601String().substring(0, 10);
    final faded = trip.status == TripStatus.cancelled || trip.status == TripStatus.done;
    return InkWell(
      key: Key('trip-$date'),
      onTap: () => context.go('/trips/${trip.order.id}/$date'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              child: Text(
                arabicClock(trip.stop.departure),
                style: miaadDisplay.copyWith(fontSize: 24, color: faded ? MiaadColors.muted : MiaadColors.ink),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(arabicDayMonth(trip.date), style: text.titleSmall),
                  Text(trip.stop.name, style: text.bodySmall),
                ],
              ),
            ),
            StatusText.forTrip(trip.status),
          ],
        ),
      ),
    );
  }
}
