import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import 'admin_data.dart';
import 'staff_session.dart';

// ---------------------------------------------------------------------------
// Refunds
// ---------------------------------------------------------------------------

enum RefundReason {
  studentCancelBeforeCutoff('الطالب لغى قبل القفل', policy: true),
  companyCancelled('رحلة اتلغت من عندنا', policy: true),
  seatResold('الكرسي اتباع من قايمة الانتظار', policy: true),
  exception('استثناء', policy: false);

  const RefundReason(this.label, {required this.policy});
  final String label;

  /// Policy refunds can be paid out by any staff; exceptions need an owner.
  final bool policy;
}

enum RefundStatus {
  awaitingOwner('مستني موافقة المالك'),
  pending('مطلوب ترجيعه'),
  paidOut('اترجّع'),
  rejected('مرفوض');

  const RefundStatus(this.label);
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

class RefundRuleError implements Exception {
  const RefundRuleError(this.message);
  final String message;
  @override
  String toString() => message;
}

class RefundsNotifier extends Notifier<List<Refund>> {
  /// Role of the signed-in staff member, read fresh from the staff list.
  StaffRole get _role {
    final me = ref.read(currentStaffProvider);
    if (me == null) throw const RefundRuleError('سجّل دخول الأول.');
    return me.role;
  }

  @override
  List<Refund> build() => const [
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
  void markPaidOut(String id) {
    final i = _index(id);
    final r = state[i];
    if (r.status != RefundStatus.pending) throw const RefundRuleError('الاسترداد ده مش مستني ترجيع.');
    if (!r.reason.policy && r.approvedBy != StaffRole.owner) {
      throw const RefundRuleError('الاستثناء محتاج موافقة المالك الأول.');
    }
    _replace(i, r.copyWith(status: RefundStatus.paidOut, paidOutBy: _role));
  }

  void approve(String id) {
    if (!can(_role, Permission.approveExceptionRefund))
      throw const RefundRuleError('الموافقة على الاستثناء للمالك بس.');
    final i = _index(id);
    if (state[i].status != RefundStatus.awaitingOwner) throw const RefundRuleError('مش مستني موافقة.');
    _replace(i, state[i].copyWith(status: RefundStatus.pending, approvedBy: StaffRole.owner));
  }

  void reject(String id) {
    if (!can(_role, Permission.approveExceptionRefund)) throw const RefundRuleError('رفض الاستثناء للمالك بس.');
    final i = _index(id);
    if (state[i].status != RefundStatus.awaitingOwner) throw const RefundRuleError('مش مستني موافقة.');
    _replace(i, state[i].copyWith(status: RefundStatus.rejected));
  }

  /// A refund outside the policy. An owner's request is approved at once;
  /// an assistant's waits for an owner.
  void requestException({
    required String studentName,
    required String phone,
    required String referenceCode,
    required num amount,
    required PaymentMethod method,
    required String note,
  }) {
    if (amount <= 0) throw const RefundRuleError('المبلغ لازم يكون أكبر من صفر.');
    if (note.trim().isEmpty) throw const RefundRuleError('اكتب سبب الاستثناء.');
    final owner = can(_role, Permission.approveExceptionRefund);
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

// ---------------------------------------------------------------------------
// Weekly report: collections, refunds, what we owe the operator
// ---------------------------------------------------------------------------

class DayLine {
  const DayLine({required this.day, required this.students, required this.revenue, required this.plan});
  final DateTime day;
  final int students;
  final num revenue;

  /// Vehicles per zone summed for the day.
  final Map<VehicleOption, int> plan;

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
  num get operatorCost => days.fold<num>(0, (s, d) => s + d.operatorCost);
  int get vehicleDays => days.fold(0, (s, d) => s + d.vehicles);
  int get studentDays => days.fold(0, (s, d) => s + d.students);

  /// After refunds (paid and still owed) and the operator. Before fixed costs and gateway fees.
  num get margin => collected - refundsPaidOut - refundsOutstanding - operatorCost;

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
      ..writeln('total,$studentDays,$collected,$vehicleDays,$operatorCost')
      ..writeln('refunds_paid_out,,$refundsPaidOut,,')
      ..writeln('refunds_outstanding,,$refundsOutstanding,,')
      ..writeln('margin_before_fixed_costs,,$margin,,');
    return b.toString();
  }
}

WeeklyReport buildWeeklyReport({
  required DateTime weekStart,
  required List<AdminBooking> bookings,
  required List<Refund> refunds,
  required FleetPlanner planner,
  required List<Zone> zones,
}) {
  final days = <DayLine>[];
  final byMethod = <PaymentMethod, num>{};
  for (final day in operatingDays(weekStart)) {
    final today = bookings.where((b) => b.date == day).toList();
    final plan = <VehicleOption, int>{};
    for (final zone in zones) {
      final n = today.where((b) => b.zone == zone).length;
      for (final e in planner.cheapestFor(n).vehicles.entries) {
        plan[e.key] = (plan[e.key] ?? 0) + e.value;
      }
    }
    for (final b in today) {
      byMethod[b.method] = (byMethod[b.method] ?? 0) + b.price;
    }
    days.add(DayLine(day: day, students: today.length, revenue: today.fold<num>(0, (s, b) => s + b.price), plan: plan));
  }
  return WeeklyReport(
    weekStart: weekStart,
    days: days,
    collectedByMethod: byMethod,
    refundsPaidOut: refunds.where((r) => r.status == RefundStatus.paidOut).fold<num>(0, (s, r) => s + r.amount),
    refundsOutstanding: refunds
        .where((r) => r.status == RefundStatus.pending || r.status == RefundStatus.awaitingOwner)
        .fold<num>(0, (s, r) => s + r.amount),
  );
}

final weeklyReportProvider = Provider<WeeklyReport>(
  (ref) => buildWeeklyReport(
    weekStart: bookableWeek(ref.watch(clockProvider)()),
    bookings: ref.watch(weekBookingsProvider),
    refunds: ref.watch(refundsProvider),
    planner: FleetPlanner(vehicleOptions),
    zones: demoZones,
  ),
);
