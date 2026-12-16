import 'package:miaad_core/miaad_core.dart';

import 'captain.dart';
import 'models.dart';
import 'repository.dart' show StaffOrder;

/// Pure conversions between Supabase rows (JSON maps) and app models.
/// Kept free of the Supabase client so they can be unit-tested.

typedef Row = Map<String, dynamic>;

/// "2027-02-06" → local date.
DateTime parseDate(String s) {
  final d = DateTime.parse(s);
  return DateTime(d.year, d.month, d.day);
}

/// "2027-02-06" for the database.
String formatDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "06:45:00" → "06:45".
String shortTime(String t) => t.length >= 5 ? t.substring(0, 5) : t;

/// "14:30:00" → "٢:٣٠" (12-hour, no am/pm: trips are daytime).
String slotLabel(String t) {
  final parts = t.split(':');
  final h = int.parse(parts[0]) % 12 == 0 ? 12 : int.parse(parts[0]) % 12;
  return '${arabicDigits(h)}:${arabicDigits(parts[1])}';
}

/// Supabase stores phones without "+".
String e164(String phone) => phone.startsWith('+') ? phone : '+$phone';

Stop stopFromRow(Row r) {
  final zone = r['zones'] as Row;
  return Stop(
    id: r['id'] as String,
    name: r['name'] as String,
    zoneName: zone['name'] as String,
    departure: shortTime(zone['departure_time'] as String),
    isStart: zone['is_start'] as bool? ?? false,
  );
}

ReturnSlot returnSlotFromRow(Row r) => ReturnSlot(
  id: r['id'] as String,
  label: slotLabel(r['departs_at'] as String),
  isMain: r['is_main'] as bool,
  requiresFullVehicle: r['requires_full_vehicle'] as bool,
);

StudentProfile profileFromRow(Row r) => StudentProfile(
  fullName: r['full_name'] as String,
  phone: e164(r['phone'] as String),
  university: r['university'] as String,
);

/// An order row with nested `bookings(…, stops(…, zones(…)))` and `refunds(amount, status)`.
WeekOrder orderFromRow(Row r) {
  final bookings = [for (final b in r['bookings'] as List) b as Row]
    ..sort((a, b) => (a['service_date'] as String).compareTo(b['service_date'] as String));
  DayChoice day(Row b) =>
      DayChoice(date: parseDate(b['service_date'] as String), returnSlotId: b['return_slot_id'] as String);

  final active = bookings.where((b) => b['status'] == 'active').toList();
  final cancelled = bookings.where((b) => b['status'] != 'active').toList();
  final first = bookings.isEmpty ? null : bookings.first;
  final refundDue = [
    for (final f in (r['refunds'] as List? ?? const []))
      if ((f as Row)['status'] == 'pending' || f['status'] == 'awaiting_owner') f['amount'] as num,
  ].fold<num>(0, (s, a) => s + a);

  return WeekOrder(
    id: r['id'] as String,
    weekStart: parseDate(r['week_start'] as String),
    referenceCode: r['reference_code'] as String,
    days: [for (final b in active) day(b)],
    cancelledDays: [for (final b in cancelled) day(b)],
    stop: first == null
        ? const Stop(id: '', name: '', zoneName: '', departure: '')
        : stopFromRow(first['stops'] as Row),
    unitPrice: first == null ? 0 : first['price'] as num,
    status: OrderStatus.fromWire(r['status'] as String),
    payBy: DateTime.parse(r['pay_by'] as String).toLocal(),
    refundDue: refundDue,
  );
}

/// The `p_items` argument of the create_order RPC.
List<Row> orderItems(Stop stop, List<DayChoice> days) => [
  for (final d in days) {'date': formatDate(d.date), 'stop_id': stop.id, 'return_slot_id': d.returnSlotId},
];

const orderSelect =
    'id, week_start, reference_code, status, pay_by, total_amount, created_at, '
    'bookings(id, service_date, status, price, return_slot_id, stops(id, name, zones(name, departure_time))), '
    'refunds(amount, status)';

/// Staff payments page: the order, who made it, and any transfer to check.
AppNotification notificationFromRow(Row r) => AppNotification(
  id: r['id'] as String,
  title: r['title'] as String,
  body: r['body'] as String,
  createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
  read: r['read_at'] != null,
);

const staffOrderSelect =
    'id, reference_code, total_amount, status, created_at, '
    'profiles(full_name), payments(method, transaction_ref, proof_path, status), bookings(status)';

StaffOrder staffOrderFromRow(Row r) {
  final status = OrderStatus.fromWire(r['status'] as String);
  final submitted = [
    for (final p in (r['payments'] as List? ?? const []).cast<Row>())
      if (p['status'] == 'submitted') p,
  ];
  return StaffOrder(
    orderId: r['id'] as String,
    referenceCode: r['reference_code'] as String,
    total: r['total_amount'] as num,
    days: (r['bookings'] as List? ?? const []).where((b) => (b as Row)['status'] == 'active').length,
    status: status,
    studentName: (r['profiles'] as Row?)?['full_name'] as String? ?? 'طالب',
    transfer: submitted.isEmpty
        ? null
        : (
            method: PaymentMethod.values.firstWhere((m) => m.wire == submitted.first['method']),
            ref: submitted.first['transaction_ref'] as String? ?? '',
            proofPath: submitted.first['proof_path'] as String?,
          ),
  );
}

/// `my_trips_today` row → [TodayTrip].
TodayTrip todayTripFromJson(Map<String, dynamic> r) => TodayTrip(
  id: r['trip_id'] as String,
  toCampus: r['direction'] == 'to_campus',
  departs: (r['departs_at'] as String).substring(0, 5),
  phase: TripPhase.values.asNameMap()[r['status']] ?? TripPhase.planned,
  isCaptain: r['is_captain'] == true,
  departedAt: r['departed_at'] == null ? null : DateTime.parse(r['departed_at'] as String).toLocal(),
  eta: r['eta'] == null ? null : DateTime.parse(r['eta'] as String).toLocal(),
);

/// `captain_trip` JSON → [Trip].
Trip tripFromJson(Map<String, dynamic> t) => Trip(
  id: t['trip_id'] as String,
  toCampus: t['direction'] == 'to_campus',
  label: t['label'] as String,
  departs: (t['departs_at'] as String).substring(0, 5),
  phase: TripPhase.values.asNameMap()[t['status']] ?? TripPhase.planned,
  riders: [
    for (final p in t['passengers'] as List<dynamic>)
      Rider(
        bookingId: p['booking_id'] as String,
        studentId: p['student_id'] as String,
        name: p['name'] as String,
        phone: p['phone'] as String,
        stop: p['stop'] as String,
        attendance: Attendance.values.byName(p['attendance'] as String),
      ),
  ],
);
