import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import 'models.dart';
import 'providers.dart';

/// What a student sees for one day of travel.
enum TripStatus {
  confirmed('مؤكد'),
  underReview('الدفع تحت المراجعة'),
  awaitingPayment('في انتظار الدفع'),
  done('تم التنفيذ'),
  cancelled('ملغي');

  const TripStatus(this.label);
  final String label;
}

class TripDay {
  const TripDay({required this.order, required this.day, required this.status});
  final WeekOrder order;
  final DayChoice day;
  final TripStatus status;

  DateTime get date => day.date;
  Stop get stop => order.stop;
}

DateTime _today(DateTime now) => DateTime(now.year, now.month, now.day);

TripStatus tripStatusFor(WeekOrder order, DateTime date, DateTime now, {bool cancelled = false}) {
  if (cancelled || order.status == OrderStatus.cancelled) return TripStatus.cancelled;
  if (date.isBefore(_today(now)) && order.status == OrderStatus.paid) return TripStatus.done;
  return switch (order.status) {
    OrderStatus.paid => TripStatus.confirmed,
    OrderStatus.paymentSubmitted => TripStatus.underReview,
    OrderStatus.pendingPayment => TripStatus.awaitingPayment,
    OrderStatus.cancelled => TripStatus.cancelled,
  };
}

/// Every booked day across orders, soonest first.
final tripsProvider = Provider<List<TripDay>>((ref) {
  final now = ref.watch(clockProvider)();
  final orders = ref.watch(ordersProvider).value ?? const <WeekOrder>[];
  final trips = [
    for (final o in orders) ...[
      for (final d in o.days) TripDay(order: o, day: d, status: tripStatusFor(o, d.date, now)),
      for (final d in o.cancelledDays) TripDay(order: o, day: d, status: TripStatus.cancelled),
    ],
  ]..sort((a, b) => a.date.compareTo(b.date));
  return trips;
});

final upcomingTripsProvider = Provider<List<TripDay>>((ref) {
  final today = _today(ref.watch(clockProvider)());
  return ref.watch(tripsProvider).where((t) => !t.date.isBefore(today) && t.status != TripStatus.cancelled).toList();
});

final pastTripsProvider = Provider<List<TripDay>>((ref) {
  final today = _today(ref.watch(clockProvider)());
  return ref
      .watch(tripsProvider)
      .where((t) => t.date.isBefore(today) || t.status == TripStatus.cancelled)
      .toList()
      .reversed
      .toList();
});
