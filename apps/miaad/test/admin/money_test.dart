import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_app/admin/data/admin_data.dart';
import 'package:miaad_app/admin/data/money.dart';
import 'package:miaad_app/admin/data/staff_session.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => now)]);
    addTearDown(c.dispose);
    c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
    return c;
  }

  group('refund rules', () {
    test('assistant pays out a policy refund', () async {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      await c.read(refundsProvider.notifier).markPaidOut('r1');
      final r1 = c.read(refundsProvider).firstWhere((r) => r.id == 'r1');
      expect(r1.status, RefundStatus.paidOut);
      expect(r1.paidOutBy, StaffRole.assistant);
    });

    test('assistant cannot approve an exception or pay it out before approval', () async {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      final refunds = c.read(refundsProvider.notifier);
      await expectLater(refunds.approve('r3'), throwsA(isA<RefundRuleError>()));
      await expectLater(refunds.markPaidOut('r3'), throwsA(isA<RefundRuleError>()));
    });

    test('after owner approval, assistant can pay out the exception', () async {
      final c = container();
      await c.read(refundsProvider.notifier).approve('r3'); // owner by default
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      await c.read(refundsProvider.notifier).markPaidOut('r3');
      expect(c.read(refundsProvider).firstWhere((r) => r.id == 'r3').status, RefundStatus.paidOut);
    });

    test("assistant's exception request waits for the owner; owner's is approved at once", () async {
      final c = container();
      final refunds = c.read(refundsProvider.notifier);
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      await refunds.requestException(
        studentName: 'x',
        phone: '+201000000000',
        referenceCode: 'MI-1',
        amount: 60,
        method: PaymentMethod.cash,
        note: 'سبب',
      );
      expect(c.read(refundsProvider).last.status, RefundStatus.awaitingOwner);

      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
      await refunds.requestException(
        studentName: 'y',
        phone: '+201000000001',
        referenceCode: 'MI-2',
        amount: 60,
        method: PaymentMethod.cash,
        note: 'سبب',
      );
      expect(c.read(refundsProvider).last.status, RefundStatus.pending);
    });

    test('an exception needs a reason', () async {
      final c = container();
      await expectLater(
        c
            .read(refundsProvider.notifier)
            .requestException(
              studentName: 'x',
              phone: '+201000000000',
              referenceCode: '',
              amount: 60,
              method: PaymentMethod.cash,
              note: '  ',
            ),
        throwsA(isA<RefundRuleError>()),
      );
    });
  });

  group('weekly report', () {
    const microbus = VehicleOption(id: 'mb', name: 'ميكروباص', seats: 14, dailyRate: 1000);
    const zone = Zone('منطقة', '07:00', ['نقطة']);
    final saturday = DateTime(2027, 2, 6);

    AdminBooking booking(DateTime day, PaymentMethod method) => AdminBooking(
      studentName: 's',
      phone: '+201000000000',
      date: day,
      zone: zone,
      stop: 'نقطة',
      returnTime: ReturnTime.main,
      method: method,
      price: 120,
    );

    test('adds up collections, operator cost, refunds and margin', () {
      final bookings = [
        for (var i = 0; i < 10; i++) booking(saturday, i < 6 ? PaymentMethod.instapay : PaymentMethod.cash),
        for (var i = 0; i < 15; i++) booking(saturday.add(const Duration(days: 1)), PaymentMethod.wallet),
      ];
      const refunds = [
        Refund(
          id: 'a',
          studentName: '',
          phone: '',
          referenceCode: '',
          amount: 120,
          method: PaymentMethod.wallet,
          reason: RefundReason.studentCancelBeforeCutoff,
          status: RefundStatus.paidOut,
        ),
        Refund(
          id: 'b',
          studentName: '',
          phone: '',
          referenceCode: '',
          amount: 120,
          method: PaymentMethod.wallet,
          reason: RefundReason.exception,
          status: RefundStatus.rejected,
        ),
      ];
      final report = buildWeeklyReport(
        weekStart: saturday,
        bookings: bookings,
        refunds: refunds,
        fleet: {
          saturday: [(startZoneId: 'z', returnTime: null, kind: 'mb', vehicles: 1)],
          // 2 in the morning, 1 + 1 back: still 2 vehicles hired that day.
          saturday.add(const Duration(days: 1)): [
            (startZoneId: 'z', returnTime: null, kind: 'mb', vehicles: 2),
            (startZoneId: null, returnTime: ReturnTime.early, kind: 'mb', vehicles: 1),
            (startZoneId: null, returnTime: ReturnTime.main, kind: 'mb', vehicles: 1),
          ],
        },
        options: [microbus],
      );

      expect(report.studentDays, 25);
      expect(report.collected, 25 * 120);
      expect(report.collectedByMethod[PaymentMethod.instapay], 6 * 120);
      expect(report.collectedByMethod[PaymentMethod.cash], 4 * 120);
      expect(report.collectedByMethod[PaymentMethod.wallet], 15 * 120);
      expect(report.vehicleDays, 3);
      expect(report.operatorCost, 3000);
      expect(report.refundsPaidOut, 120);
      expect(report.refundsOutstanding, 0, reason: 'rejected refunds are not owed');
      expect(report.margin, 3000 - 120 - 3000);
      expect(report.toCsv(), contains('total,25,3000,3,3000'));
    });

    test('before management sets vehicles, the riders still need (and cost) a van', () {
      final report = buildWeeklyReport(
        weekStart: saturday,
        bookings: [booking(saturday, PaymentMethod.cash)],
        refunds: const [],
        fleet: const {},
        options: [microbus],
      );
      expect(report.studentDays, 1);
      expect(report.vehicleDays, 1);
      expect(report.days.first.extra, 1);
      expect(report.operatorCost, microbus.dailyRate);
    });

    test('a plan with too few seats is topped up, so cost and margin are real', () {
      final report = buildWeeklyReport(
        weekStart: saturday,
        bookings: [for (var i = 0; i < 30; i++) booking(saturday, PaymentMethod.instapay)],
        refunds: const [],
        fleet: {
          saturday: [(startZoneId: 'z1', returnTime: null, kind: microbus.id, vehicles: 1)],
        },
        options: [microbus],
      );
      expect(report.days.first.extra, 2); // 30 riders need 3 vans of 14
      expect(report.days.first.vehicles, 3);
      expect(report.operatorCost, 3 * microbus.dailyRate);
    });

    test('with Supabase, collected is the confirmed payments, not the active days', () {
      final report = buildWeeklyReport(
        weekStart: saturday,
        bookings: [booking(saturday, PaymentMethod.instapay)],
        refunds: const [],
        fleet: const {},
        options: [microbus],
        collectedByMethod: {PaymentMethod.instapay: 240},
      );
      expect(report.collected, 240, reason: 'a paid day cancelled later was still collected');
      expect(report.days.first.revenue, 120);
    });

    test('a week paid then fully refunded nets to zero', () {
      final report = buildWeeklyReport(
        weekStart: saturday,
        bookings: const [],
        refunds: const [
          Refund(
            id: 'r',
            studentName: '',
            phone: '',
            referenceCode: '',
            amount: 440,
            method: PaymentMethod.instapay,
            reason: RefundReason.studentCancelBeforeCutoff,
            status: RefundStatus.paidOut,
          ),
        ],
        fleet: const {},
        options: [microbus],
        collectedByMethod: {PaymentMethod.instapay: 440},
      );
      expect(report.collected, 440);
      expect(report.netCollected, 0);
      expect(report.revenue, 0);
      expect(report.margin, 0);
    });
  });

  group('Supabase rows', () {
    test('a policy refund on a transfer', () {
      final r = refundFromRow(
        {
          'id': 'f1',
          'amount': 120,
          'reason': 'student_cancel_before_cutoff',
          'policy_based': true,
          'status': 'paid_out',
          'approved_by': null,
          'paid_out_by': 'u-owner',
          'orders': {
            'reference_code': 'MI-079070',
            'week_start': '2026-12-12',
            'profiles': {'full_name': 'Student Test', 'phone': '201000000002'},
            'payments': [
              {'method': 'wallet', 'status': 'rejected'},
              {'method': 'instapay', 'status': 'confirmed'},
            ],
          },
        },
        roles: {'u-owner': StaffRole.owner},
      );
      expect(r.referenceCode, 'MI-079070');
      expect(r.phone, '+201000000002');
      expect(r.method, PaymentMethod.instapay);
      expect(r.reason, RefundReason.studentCancelBeforeCutoff);
      expect(r.status, RefundStatus.paidOut);
      expect(r.paidOutBy, StaffRole.owner);
      expect(r.note, '');
    });

    test('an exception keeps the written reason as its note', () {
      final r = refundFromRow({
        'id': 'f2',
        'amount': 60,
        'reason': 'ظرف عائلي',
        'policy_based': false,
        'status': 'awaiting_owner',
        'approved_by': null,
        'paid_out_by': null,
        'orders': {'reference_code': 'MI-1', 'profiles': null, 'payments': []},
      });
      expect(r.reason, RefundReason.exception);
      expect(r.note, 'ظرف عائلي');
      expect(r.status, RefundStatus.awaitingOwner);
      expect(r.studentName, 'طالب');
    });

    test('a booking row finds its zone by name', () {
      final zone = zoneFromRow({
        'id': 'z1',
        'is_start': true,
        'name': 'منطقة ١',
        'departure_time': '06:45:00',
        'stops': [
          {'name': 'ب', 'sort_order': 2, 'is_active': true},
          {'name': 'أ', 'sort_order': 1, 'is_active': true},
          {'name': 'مقفولة', 'sort_order': 3, 'is_active': false},
        ],
      });
      expect(zone.departure, '06:45');
      expect(zone.stops, ['أ', 'ب']);
      expect(zone.isStart, isTrue);

      final b = adminBookingFromRow(
        {
          'id': 'b1',
          'service_date': '2026-12-12',
          'price': 120,
          'profiles': {'full_name': 'Student Test', 'phone': '201000000002'},
          'stops': {
            'name': 'أ',
            'zones': {'name': 'منطقة ١'},
          },
          'return_slots': {'is_main': false},
          'orders': {
            'status': 'paid',
            'payments': [
              {'method': 'cash', 'status': 'confirmed'},
            ],
          },
        },
        [zone],
      );
      expect(b.zone, same(zone));
      expect(b.date, DateTime(2026, 12, 12));
      expect(b.method, PaymentMethod.cash);
      expect(b.returnTime, ReturnTime.early);
    });

    test('reference codes are normalised', () {
      expect(normalizeReferenceCode(' mi-079070 '), 'MI-079070');
      expect(normalizeReferenceCode('079070'), 'MI-079070');
    });
  });
}
