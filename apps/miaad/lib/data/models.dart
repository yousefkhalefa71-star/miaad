import 'package:miaad_core/miaad_core.dart';

class Stop {
  const Stop({
    required this.id,
    required this.name,
    required this.zoneName,
    required this.departure,
    this.isStart = false,
  });
  final String id;

  /// Vehicles leave from here; later points ride in their free seats.
  final bool isStart;
  final String name;
  final String zoneName;

  /// Zone departure time, e.g. "06:50".
  final String departure;

  @override
  bool operator ==(Object other) => other is Stop && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class ReturnSlot {
  const ReturnSlot({required this.id, required this.label, required this.isMain, required this.requiresFullVehicle});
  final String id;
  final String label;
  final bool isMain;
  final bool requiresFullVehicle;
}

class DayChoice {
  const DayChoice({required this.date, required this.returnSlotId});
  final DateTime date;
  final String returnSlotId;
}

class WeekOrder {
  const WeekOrder({
    required this.id,
    required this.weekStart,
    required this.referenceCode,
    required this.days,
    required this.stop,
    required this.unitPrice,
    required this.status,
    required this.payBy,
    this.cancelledDays = const [],
    this.refundDue = 0,
  });

  final String id;
  final DateTime weekStart;
  final String referenceCode;

  /// Active (not cancelled) days.
  final List<DayChoice> days;
  final Stop stop;
  final num unitPrice;
  final OrderStatus status;
  final DateTime payBy;
  final List<DayChoice> cancelledDays;

  /// Money owed back to the student for days cancelled after paying.
  final num refundDue;

  num get total => unitPrice * days.length;

  WeekOrder copyWith({OrderStatus? status, List<DayChoice>? days, List<DayChoice>? cancelledDays, num? refundDue}) =>
      WeekOrder(
        id: id,
        weekStart: weekStart,
        referenceCode: referenceCode,
        days: days ?? this.days,
        stop: stop,
        unitPrice: unitPrice,
        status: status ?? this.status,
        payBy: payBy,
        cancelledDays: cancelledDays ?? this.cancelledDays,
        refundDue: refundDue ?? this.refundDue,
      );
}

/// A message to the student inside the app (the bell on the home page).
class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
  });
  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
}

class StudentProfile {
  const StudentProfile({required this.fullName, required this.phone, required this.university});
  final String fullName;
  final String phone;
  final String university;
}
