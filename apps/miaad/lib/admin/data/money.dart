import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart' show repositoryProvider;
import '../../data/repository.dart' show RepositoryException;
import '../../data/supabase_mapping.dart';
import '../../data/supabase_repository.dart';
import 'admin_data.dart';
import 'staff_session.dart';

/// True when the app talks to Supabase; false for the in-memory demo.
final isLiveProvider = Provider<bool>((ref) => ref.watch(repositoryProvider) is SupabaseBookingRepository);

SupabaseBookingRepository? _liveRepo(Ref ref) => switch (ref.read(repositoryProvider)) {
  final SupabaseBookingRepository r => r,
  _ => null,
};

// ---------------------------------------------------------------------------
// Refunds
// ---------------------------------------------------------------------------

enum RefundReason {
  studentCancelBeforeCutoff('student_cancel_before_cutoff', 'الطالب لغى قبل القفل', policy: true),
  companyCancelled('company_cancelled', 'رحلة اتلغت من عندنا', policy: true),
  seatResold('seat_resold', 'الكرسي اتباع من قايمة الانتظار', policy: true),
  exception('exception', 'استثناء', policy: false);

  const RefundReason(this.wire, this.label, {required this.policy});

  /// The `reason` stored for policy refunds. Exceptions store the staff's own words.
  final String wire;
  final String label;

  /// Policy refunds can be paid out by any staff; exceptions need an owner.
  final bool policy;
}

enum RefundStatus {
  awaitingOwner('awaiting_owner', 'مستني موافقة المالك'),
  pending('pending', 'مطلوب ترجيعه'),
  paidOut('paid_out', 'اترجّع'),
  rejected('rejected', 'مرفوض');

  const RefundStatus(this.wire, this.label);
  final String wire;
  final String label;
}

class Refund {
  const Refund({
    required this.id,
    required this.studentName,
    required this.phone,
    required this.referenceCode,
    required this.amount,
    required this.method,
    required this.reason,
    required this.status,
    this.note = '',
    this.approvedBy,
    this.paidOutBy,
  });

  final String id;
  final String studentName;
  final String phone;
  final String referenceCode;
  final num amount;

  /// Refunds go back the same way the student paid.
  final PaymentMethod method;
  final RefundReason reason;
  final RefundStatus status;
  final String note;
  final StaffRole? approvedBy;
  final StaffRole? paidOutBy;

  Refund copyWith({RefundStatus? status, StaffRole? approvedBy, StaffRole? paidOutBy}) => Refund(
    id: id,
    studentName: studentName,
    phone: phone,
    referenceCode: referenceCode,
    amount: amount,
    method: method,
    reason: reason,
    status: status ?? this.status,
    note: note,
    approvedBy: approvedBy ?? this.approvedBy,
    paidOutBy: paidOutBy ?? this.paidOutBy,
  );
}

/// Columns for [refundFromRow]: the refund, its order, the student and how they paid.
const refundSelect =
    'id, amount, reason, policy_based, status, approved_by, paid_out_by, created_at, '
    'orders!inner(reference_code, week_start, profiles(full_name, phone), payments(method, status))';

/// A `public.refunds` row selected with [refundSelect]. [roles] maps staff
/// user ids to roles (owners can read every staff row, others only their own).
Refund refundFromRow(Row r, {Map<String, StaffRole> roles = const {}}) {
  final order = r['orders'] as Row;
  final student = order['profiles'] as Row?;
  final payments = (order['payments'] as List? ?? const []).cast<Row>();
  final paid = payments.where((p) => p['status'] == 'confirmed').firstOrNull ?? payments.firstOrNull;
  final policy = r['policy_based'] as bool;
  final text = r['reason'] as String;
  final reason = policy
      ? RefundReason.values.firstWhere((x) => x.policy && x.wire == text, orElse: () => RefundReason.companyCancelled)
      : RefundReason.exception;
  final phone = student?['phone'] as String?;
  return Refund(
    id: r['id'] as String,
    studentName: student?['full_name'] as String? ?? 'طالب',
    phone: phone == null ? '' : e164(phone),
    referenceCode: order['reference_code'] as String,
    amount: r['amount'] as num,
    method: paid == null
        ? PaymentMethod.instapay
        : PaymentMethod.values.firstWhere((m) => m.wire == paid['method'], orElse: () => PaymentMethod.instapay),
    reason: reason,
    status: RefundStatus.values.firstWhere((s) => s.wire == r['status']),
    note: policy ? '' : text,
    // Only owners approve, so an approver is always an owner.
    approvedBy: r['approved_by'] == null ? null : StaffRole.owner,
    paidOutBy: roles[r['paid_out_by']],
  );
}

class RefundRuleError implements Exception {
  const RefundRuleError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Every refund in the database, newest first (Supabase only).
/// Ticks when students book, pay or cancel; the admin shell refreshes the pages on it.
final liveChangesProvider = StreamProvider<int>((ref) => _liveRepo(ref)?.staffChanges() ?? const Stream.empty());

final liveRefundsProvider = FutureProvider<List<Refund>>((ref) => _liveRepo(ref)!.staffRefunds());

/// With Supabase the list comes from [liveRefundsProvider] and every action is
/// an RPC (the database enforces the same rules); the demo keeps it in memory.
class RefundsNotifier extends Notifier<List<Refund>> {
  /// Role of the signed-in staff member, read fresh from the staff list.
  StaffRole get _role {
    final me = ref.read(currentStaffProvider);
    if (me == null) throw const RefundRuleError('سجّل دخول الأول.');
    return me.role;
  }

  /// Runs an RPC, turns its error into a [RefundRuleError], then reloads.
  Future<void> _rpc(Future<void> Function(SupabaseBookingRepository repo) call) async {
    try {
      await call(_liveRepo(ref)!);
    } on RepositoryException catch (e) {
      throw RefundRuleError(messageForRpcError(e.code));
    } finally {
      ref
        ..invalidate(liveRefundsProvider)
        ..invalidate(liveWeekProvider);
    }
  }

  @override
  List<Refund> build() {
    if (ref.watch(isLiveProvider)) return ref.watch(liveRefundsProvider).value ?? const [];
    return _demo;
  }

  static const _demo = [
    Refund(
      id: 'r1',
      studentName: 'مريم علي',
      phone: '+201098812345',
      referenceCode: 'MI-093551',
      amount: 120,
      method: PaymentMethod.wallet,
      reason: RefundReason.studentCancelBeforeCutoff,
      status: RefundStatus.pending,
    ),
    Refund(
      id: 'r2',
      studentName: 'عمر حسن',
      phone: '+201155512345',
      referenceCode: 'MI-551870',
      amount: 240,
      method: PaymentMethod.instapay,
      reason: RefundReason.companyCancelled,
      status: RefundStatus.pending,
      note: 'عطل عربية منطقة ٣ يوم الاتنين',
    ),
    Refund(
      id: 'r3',
      studentName: 'نور إبراهيم',
      phone: '+201277712345',
      referenceCode: 'MI-310442',
      amount: 120,
      method: PaymentMethod.instapay,
      reason: RefundReason.exception,
      status: RefundStatus.awaitingOwner,
      note: 'ظرف عائلي بعد القفل',
    ),
  ];

  int _index(String id) {
    final i = state.indexWhere((r) => r.id == id);
    if (i < 0) throw const RefundRuleError('الاسترداد مش موجود.');
    return i;
  }

  void _replace(int i, Refund r) => state = [...state]..[i] = r;

  /// Mark money as sent back. Any staff for policy refunds; exceptions only
  /// after an owner approved them.
  Future<void> markPaidOut(String id) async {
    if (ref.read(isLiveProvider)) return _rpc((repo) => repo.staffMarkRefundPaid(id));
    final i = _index(id);
    final r = state[i];
    if (r.status != RefundStatus.pending) throw const RefundRuleError('الاسترداد ده مش مستني ترجيع.');
    if (!r.reason.policy && r.approvedBy != StaffRole.owner) {
      throw const RefundRuleError('الاستثناء محتاج موافقة المالك الأول.');
    }
    _replace(i, r.copyWith(status: RefundStatus.paidOut, paidOutBy: _role));
  }

  Future<void> approve(String id) async {
    if (!can(_role, Permission.approveExceptionRefund)) {
      throw const RefundRuleError('الموافقة على الاستثناء للمالك بس.');
    }
    if (ref.read(isLiveProvider)) return _rpc((repo) => repo.staffApproveRefund(id));
    final i = _index(id);
    if (state[i].status != RefundStatus.awaitingOwner) throw const RefundRuleError('مش مستني موافقة.');
    _replace(i, state[i].copyWith(status: RefundStatus.pending, approvedBy: StaffRole.owner));
  }

  Future<void> reject(String id) async {
    if (!can(_role, Permission.approveExceptionRefund)) throw const RefundRuleError('رفض الاستثناء للمالك بس.');
    if (ref.read(isLiveProvider)) return _rpc((repo) => repo.staffRejectRefund(id));
    final i = _index(id);
    if (state[i].status != RefundStatus.awaitingOwner) throw const RefundRuleError('مش مستني موافقة.');
    _replace(i, state[i].copyWith(status: RefundStatus.rejected));
  }

  /// A refund outside the policy. An owner's request is approved at once;
  /// an assistant's waits for an owner. With Supabase the student, phone and
  /// payment method come from the order with [referenceCode].
  Future<void> requestException({
    required String studentName,
    required String phone,
    required String referenceCode,
    required num amount,
    required PaymentMethod method,
    required String note,
  }) async {
    if (amount <= 0) throw const RefundRuleError('المبلغ لازم يكون أكبر من صفر.');
    if (note.trim().isEmpty) throw const RefundRuleError('اكتب سبب الاستثناء.');
    final owner = can(_role, Permission.approveExceptionRefund);
    if (ref.read(isLiveProvider)) {
      return _rpc(
        (repo) => repo.staffRequestExceptionRefund(
          referenceCode: normalizeReferenceCode(referenceCode),
          amount: amount,
          reason: note.trim(),
        ),
      );
    }
    state = [
      ...state,
      Refund(
        id: 'r${state.length + 1}',
        studentName: studentName,
        phone: phone,
        referenceCode: referenceCode,
        amount: amount,
        method: method,
        reason: RefundReason.exception,
        status: owner ? RefundStatus.pending : RefundStatus.awaitingOwner,
        note: note.trim(),
        approvedBy: owner ? StaffRole.owner : null,
      ),
    ];
  }
}

final refundsProvider = NotifierProvider<RefundsNotifier, List<Refund>>(RefundsNotifier.new);

/// "123456", "mi-123456" → "MI-123456".
String normalizeReferenceCode(String code) {
  final c = code.trim().toUpperCase();
  return c.startsWith('MI-') ? c : 'MI-$c';
}

// ---------------------------------------------------------------------------
// Weekly report: collections, refunds, what we owe the operator
// ---------------------------------------------------------------------------

class DayLine {
  const DayLine({required this.day, required this.students, required this.revenue, required this.plan, this.extra = 0});
  final DateTime day;
  final int students;
  final num revenue;

  /// Vehicles hired for the day, by type: the fleet plan, plus [extra] if the plan has too few seats.
  final Map<VehicleOption, int> plan;

  /// Vans added because the plan can't seat everyone (the trips page adds them too).
  final int extra;

  num get operatorCost => plan.entries.fold<num>(0, (s, e) => s + e.key.dailyRate * e.value);
  int get vehicles => plan.values.fold(0, (s, n) => s + n);
}

class WeeklyReport {
  const WeeklyReport({
    required this.weekStart,
    required this.days,
    required this.collectedByMethod,
    required this.refundsPaidOut,
    required this.refundsOutstanding,
  });

  final DateTime weekStart;
  final List<DayLine> days;
  final Map<PaymentMethod, num> collectedByMethod;
  final num refundsPaidOut;
  final num refundsOutstanding;

  num get collected => collectedByMethod.values.fold<num>(0, (s, v) => s + v);

  /// What stayed with us: collected minus refunds already paid back.
  num get netCollected => collected - refundsPaidOut;
  num get revenue => days.fold<num>(0, (s, d) => s + d.revenue);
  num get operatorCost => days.fold<num>(0, (s, d) => s + d.operatorCost);
  int get vehicleDays => days.fold(0, (s, d) => s + d.vehicles);
  int get studentDays => days.fold(0, (s, d) => s + d.students);

  /// After refunds (paid and still owed) and the operator. Before fixed costs and gateway fees.
  num get margin => netCollected - refundsOutstanding - operatorCost;

  Map<VehicleOption, int> get vehiclesByType {
    final out = <VehicleOption, int>{};
    for (final d in days) {
      for (final e in d.plan.entries) {
        out[e.key] = (out[e.key] ?? 0) + e.value;
      }
    }
    return out;
  }

  /// CSV for the accountant / spreadsheet (UTF-8; days in rows).
  String toCsv() {
    final b = StringBuffer('date,students,revenue_egp,vehicles,operator_cost_egp\n');
    for (final d in days) {
      final date = '${d.day.year}-${d.day.month.toString().padLeft(2, '0')}-${d.day.day.toString().padLeft(2, '0')}';
      b.writeln('$date,${d.students},${d.revenue},${d.vehicles},${d.operatorCost}');
    }
    b
      ..writeln('total,$studentDays,$revenue,$vehicleDays,$operatorCost')
      ..writeln('collected,,$collected,,')
      ..writeln('refunds_paid_out,,$refundsPaidOut,,')
      ..writeln('refunds_outstanding,,$refundsOutstanding,,')
      ..writeln('margin_before_fixed_costs,,$margin,,');
    return b.toString();
  }
}

/// Vehicles hired for a day, by type: the morning vehicles bring students back too,
/// so a type counts the larger of its morning and its return vehicles.
Map<String, int> vehiclesHired(List<FleetRow> rows) {
  final morning = <String, int>{};
  final back = <String, int>{};
  for (final r in rows) {
    final m = r.startZoneId != null ? morning : back;
    m[r.kind] = (m[r.kind] ?? 0) + r.vehicles;
  }
  return {
    for (final k in {...morning.keys, ...back.keys}) k: max(morning[k] ?? 0, back[k] ?? 0),
  };
}

/// [collectedByMethod] is the money actually received (confirmed payments);
/// without it, the active bookings' prices stand in for it (demo).
/// [options] are the vehicle types with an agreed rate (the only ones the fleet page offers).
WeeklyReport buildWeeklyReport({
  required DateTime weekStart,
  required List<AdminBooking> bookings,
  required List<Refund> refunds,
  required Map<DateTime, List<FleetRow>> fleet,
  required List<VehicleOption> options,
  Map<PaymentMethod, num>? collectedByMethod,
}) {
  final days = <DayLine>[];
  final byMethod = <PaymentMethod, num>{};
  final byKind = {for (final o in options) o.id: o};
  for (final day in operatingDays(weekStart)) {
    final today = bookings.where((b) => b.date == day).toList();
    final plan = <VehicleOption, int>{
      for (final e in vehiclesHired(fleet[day] ?? const []).entries) ?byKind[e.key]: e.value,
    };
    // Vans the seats need: the morning vans come back, so the day needs the larger of the two runs.
    final small = options.isEmpty ? null : options.reduce((a, b) => a.seats <= b.seats ? a : b);
    var extra = 0;
    if (small != null) {
      int vans(int n) => (n + small.seats - 1) ~/ small.seats;
      final needed = max(
        vans(today.length),
        ReturnTime.values.fold(0, (s, t) => s + vans(today.where((b) => b.returnTime == t).length)),
      );
      extra = max(0, needed - plan.values.fold(0, (s, n) => s + n));
      if (extra > 0) plan[small] = (plan[small] ?? 0) + extra;
    }
    for (final b in today) {
      byMethod[b.method] = (byMethod[b.method] ?? 0) + b.price;
    }
    days.add(
      DayLine(
        day: day,
        students: today.length,
        revenue: today.fold<num>(0, (s, b) => s + b.price),
        plan: plan,
        extra: extra,
      ),
    );
  }
  return WeeklyReport(
    weekStart: weekStart,
    days: days,
    collectedByMethod: collectedByMethod ?? byMethod,
    refundsPaidOut: refunds.where((r) => r.status == RefundStatus.paidOut).fold<num>(0, (s, r) => s + r.amount),
    refundsOutstanding: refunds
        .where((r) => r.status == RefundStatus.pending || r.status == RefundStatus.awaitingOwner)
        .fold<num>(0, (s, r) => s + r.amount),
  );
}

/// One week as stored in Supabase, ready for [buildWeeklyReport].
class LiveWeek {
  const LiveWeek({required this.zones, required this.bookings, required this.collectedByMethod, required this.refunds});
  final List<Zone> zones;

  /// Active days of paid orders.
  final List<AdminBooking> bookings;

  /// Confirmed payments for the week's orders.
  final Map<PaymentMethod, num> collectedByMethod;

  /// Refunds on the week's orders.
  final List<Refund> refunds;
}

/// Columns for [zoneFromRow].
const zoneSelect = 'id, name, departure_time, sort_order, is_start, stops(name, sort_order, is_active)';

Zone zoneFromRow(Row r) {
  final stops = [
    for (final s in (r['stops'] as List? ?? const []).cast<Row>())
      if (s['is_active'] != false) s,
  ]..sort((a, b) => (a['sort_order'] as int).compareTo(b['sort_order'] as int));
  return Zone(
    r['name'] as String,
    shortTime(r['departure_time'] as String),
    [for (final s in stops) s['name'] as String],
    id: r['id'] as String,
    isStart: r['is_start'] as bool? ?? false,
  );
}

/// Columns for [adminBookingFromRow]: the day, who, where, and how the order was paid.
const weekBookingSelect =
    'id, service_date, price, profiles(full_name, phone), stops(name, zones(name)), return_slots(is_main), '
    'orders!inner(status, payments(method, status))';

/// A `public.bookings` row selected with [weekBookingSelect]; its zone is looked up in [zones] by name.
AdminBooking adminBookingFromRow(Row r, List<Zone> zones) {
  final stop = r['stops'] as Row;
  final zoneName = (stop['zones'] as Row)['name'] as String;
  final student = r['profiles'] as Row?;
  final payments = ((r['orders'] as Row)['payments'] as List? ?? const []).cast<Row>();
  final paid = payments.where((p) => p['status'] == 'confirmed').firstOrNull;
  final phone = student?['phone'] as String?;
  return AdminBooking(
    id: r['id'] as String,
    studentName: student?['full_name'] as String? ?? 'طالب',
    phone: phone == null ? '' : e164(phone),
    date: parseDate(r['service_date'] as String),
    zone: zones.where((z) => z.name == zoneName).firstOrNull ?? Zone(zoneName, '', [stop['name'] as String]),
    stop: stop['name'] as String,
    returnTime: (r['return_slots'] as Row?)?['is_main'] == false ? ReturnTime.early : ReturnTime.main,
    method: paid == null
        ? PaymentMethod.instapay
        : PaymentMethod.values.firstWhere((m) => m.wire == paid['method'], orElse: () => PaymentMethod.instapay),
    price: r['price'] as num,
  );
}

/// The bookable week from Supabase (Supabase only).
final liveWeekProvider = FutureProvider<LiveWeek>(
  (ref) => _liveRepo(ref)!.staffWeek(bookableWeek(ref.watch(clockProvider)())),
);

final liveVehiclesProvider = FutureProvider((ref) => _liveRepo(ref)!.staffVehicleOptions());

/// Vehicle types to plan with: agreed rates from Supabase, or the demo list.
final vehicleOptionsProvider = Provider<List<VehicleOption>>((ref) {
  if (!ref.watch(isLiveProvider)) return demoVehicleOptions;
  return [
    for (final v in ref.watch(liveVehiclesProvider).value ?? const [])
      // shortcut: non-owners don't get the rate, so they plan by seats only (rate 1); fine with one vehicle type.
      VehicleOption(id: v.kind, name: v.name, seats: v.seats, dailyRate: v.dailyRate ?? 1),
  ];
});

/// The route's active zones (pickup points) in boarding order.
final zonesProvider = Provider<List<Zone>>(
  (ref) => ref.watch(isLiveProvider) ? ref.watch(liveWeekProvider).value?.zones ?? const [] : demoZones,
);

final livePriceRulesProvider = FutureProvider<List<PriceRule>>((ref) => _liveRepo(ref)!.staffPriceRules());

// ---------------------------------------------------------------------------
// The day's vehicles, set by management (table day_fleet)
// ---------------------------------------------------------------------------

/// Vehicles of one type: from a start point in the morning, or for a return time.
typedef FleetRow = ({String? startZoneId, ReturnTime? returnTime, String kind, int vehicles});

final _liveFleetProvider = FutureProvider<Map<DateTime, List<FleetRow>>>(
  (ref) => _liveRepo(ref)!.staffDayFleet(bookableWeek(ref.watch(clockProvider)())),
);

/// Day → its vehicles. A day with no rows has no plan yet.
class DayFleetNotifier extends Notifier<Map<DateTime, List<FleetRow>>> {
  @override
  Map<DateTime, List<FleetRow>> build() =>
      ref.watch(isLiveProvider) ? ref.watch(_liveFleetProvider).value ?? const {} : const {};

  /// Replaces the plan of each day in [days] with [rows].
  Future<void> save(List<DateTime> days, List<FleetRow> rows) async {
    final kept = [
      for (final r in rows)
        if (r.vehicles > 0) r,
    ];
    if (ref.read(isLiveProvider)) {
      for (final d in days) {
        await _liveRepo(ref)!.staffSaveDayFleet(d, kept);
      }
      ref.invalidate(_liveFleetProvider);
      return;
    }
    state = {...state, for (final d in days) d: kept};
  }
}

final dayFleetProvider = NotifierProvider<DayFleetNotifier, Map<DateTime, List<FleetRow>>>(DayFleetNotifier.new);

/// Seats per vehicle type (kind → seats).
final seatsByKindProvider = Provider<Map<String, int>>(
  (ref) => {for (final t in ref.watch(vehicleTypesProvider).value ?? const <VehicleType>[]) t.kind: t.seats},
);

int seatsOf(Iterable<FleetRow> rows, Map<String, int> seatsByKind) =>
    rows.fold(0, (s, r) => s + r.vehicles * (seatsByKind[r.kind] ?? 0));

/// Morning check: each start point's students ride its own vehicles; the seats
/// left over take the students of the other points.
({int seats, int students, int freeForOthers, int others, int short}) morningCheck({
  required List<FleetRow> rows,
  required List<Zone> zones,
  required List<AdminBooking> riders,
  required Map<String, int> seatsByKind,
}) {
  var free = 0;
  var short = 0;
  final starts = zones.where((z) => z.isStart).toList();
  for (final z in starts) {
    final seats = seatsOf(rows.where((r) => r.startZoneId == z.id), seatsByKind);
    final own = riders.where((b) => b.zone.name == z.name).length;
    free += max(0, seats - own);
    short += max(0, own - seats);
  }
  final others = riders.where((b) => !starts.any((z) => z.name == b.zone.name)).length;
  short += max(0, others - free);
  return (
    seats: seatsOf(rows.where((r) => r.startZoneId != null), seatsByKind),
    students: riders.length,
    freeForOthers: free,
    others: others,
    short: short,
  );
}

/// Morning pickups on the way, the same way the database fills vans: each start point's vans
/// seat their own riders, then later stops (in route order) take free seats, the nearest
/// start point before them first. Returns, per start zone id, riders picked up from each stop,
/// plus riders per stop who have no seat yet.
({Map<String, Map<String, int>> pickups, Map<String, int> unseated}) morningPickups({
  required List<FleetRow> rows,
  required List<Zone> zones,
  required List<AdminBooking> riders,
  required Map<String, int> seatsByKind,
}) {
  final starts = zones.where((z) => z.isStart).toList();
  final free = {
    for (final z in starts)
      z.id: max(
        0,
        seatsOf(rows.where((r) => r.startZoneId == z.id), seatsByKind) -
            riders.where((b) => b.zone.name == z.name).length,
      ),
  };
  final pickups = {for (final z in starts) z.id: <String, int>{}};
  final unseated = <String, int>{};
  Zone? lastStart;
  for (final z in zones) {
    if (z.isStart) {
      lastStart = z;
      continue;
    }
    final mine = riders.where((b) => b.zone.name == z.name);
    final stops = {...z.stops, ...mine.map((b) => b.stop)};
    final first = lastStart ?? starts.firstOrNull;
    final order = [?first, ...starts.where((s) => s != first)];
    for (final stop in stops) {
      var left = mine.where((b) => b.stop == stop).length;
      for (final s in order) {
        final take = min(left, free[s.id]!);
        if (take == 0) continue;
        free[s.id] = free[s.id]! - take;
        pickups[s.id]![stop] = (pickups[s.id]![stop] ?? 0) + take;
        left -= take;
      }
      if (left > 0) unseated[stop] = left;
    }
  }
  return (pickups: pickups, unseated: unseated);
}

final weeklyReportProvider = Provider<WeeklyReport>((ref) {
  final weekStart = bookableWeek(ref.watch(clockProvider)());
  final fleet = ref.watch(dayFleetProvider);
  final options = ref.watch(vehicleOptionsProvider);
  if (ref.watch(isLiveProvider)) {
    final week = ref.watch(liveWeekProvider).value;
    return buildWeeklyReport(
      weekStart: weekStart,
      bookings: week?.bookings ?? const [],
      refunds: week?.refunds ?? const [],
      fleet: fleet,
      options: options,
      collectedByMethod: week?.collectedByMethod ?? const {},
    );
  }
  return buildWeeklyReport(
    weekStart: weekStart,
    bookings: ref.watch(weekBookingsProvider),
    refunds: ref.watch(refundsProvider),
    fleet: fleet,
    options: options,
  );
});

/// Just enough vans of [kind] for [riders] of one day: each start point's own
/// students, plus the later stops on the nearest start before them (the order
/// the trips are filled in); each return time by its students.
List<FleetRow> fleetForRiders({
  required List<Zone> zones,
  required List<AdminBooking> riders,
  required String kind,
  required int seats,
}) {
  final starts = zones.where((z) => z.isStart).toList();
  final need = {for (final z in starts) z.id: 0};
  Zone? lastStart;
  for (final z in zones) {
    if (z.isStart) lastStart = z;
    final id = (lastStart ?? starts.firstOrNull)?.id;
    if (id != null) need[id] = need[id]! + riders.where((b) => b.zone.name == z.name).length;
  }
  int vans(int n) => (n + seats - 1) ~/ seats;
  return [
    for (final e in need.entries)
      if (e.value > 0) (startZoneId: e.key, returnTime: null, kind: kind, vehicles: vans(e.value)),
    for (final t in ReturnTime.values)
      if (riders.where((b) => b.returnTime == t).length case final n when n > 0)
        (startZoneId: null, returnTime: t, kind: kind, vehicles: vans(n)),
  ];
}
