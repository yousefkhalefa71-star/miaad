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
    test('assistant pays out a policy refund', () {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      c.read(refundsProvider.notifier).markPaidOut('r1');
      final r1 = c.read(refundsProvider).firstWhere((r) => r.id == 'r1');
      expect(r1.status, RefundStatus.paidOut);
      expect(r1.paidOutBy, StaffRole.assistant);
    });

    test('assistant cannot approve an exception or pay it out before approval', () {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      final refunds = c.read(refundsProvider.notifier);
      expect(() => refunds.approve('r3'), throwsA(isA<RefundRuleError>()));
      expect(() => refunds.markPaidOut('r3'), throwsA(isA<RefundRuleError>()));
    });

    test('after owner approval, assistant can pay out the exception', () {
      final c = container();
      c.read(refundsProvider.notifier).approve('r3'); // owner by default
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      c.read(refundsProvider.notifier).markPaidOut('r3');
      expect(c.read(refundsProvider).firstWhere((r) => r.id == 'r3').status, RefundStatus.paidOut);
    });

    test("assistant's exception request waits for the owner; owner's is approved at once", () {
      final c = container();
      final refunds = c.read(refundsProvider.notifier);
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
      refunds.requestException(
        studentName: 'x',
        phone: '+201000000000',
        referenceCode: 'MI-1',
        amount: 60,
        method: PaymentMethod.cash,
        note: 'سبب',
      );
      expect(c.read(refundsProvider).last.status, RefundStatus.awaitingOwner);

      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
      refunds.requestException(
        studentName: 'y',
        phone: '+201000000001',
        referenceCode: 'MI-2',
        amount: 60,
        method: PaymentMethod.cash,
        note: 'سبب',
      );
      expect(c.read(refundsProvider).last.status, RefundStatus.pending);
    });

    test('an exception needs a reason', () {
      final c = container();
      expect(
        () => c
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
        planner: FleetPlanner([microbus]),
        zones: [zone],
      );

      expect(report.studentDays, 25);
      expect(report.collected, 25 * 120);
      expect(report.collectedByMethod[PaymentMethod.instapay], 6 * 120);
      expect(report.collectedByMethod[PaymentMethod.cash], 4 * 120);
      expect(report.collectedByMethod[PaymentMethod.wallet], 15 * 120);
      // Saturday 10 students → 1 microbus; Sunday 15 → 2 microbuses (microbus only).
      expect(report.vehicleDays, 3);
      expect(report.operatorCost, 3000);
      expect(report.refundsPaidOut, 120);
      expect(report.refundsOutstanding, 0, reason: 'rejected refunds are not owed');
      expect(report.margin, 3000 - 120 - 3000);
      expect(report.toCsv(), contains('total,25,3000,3,3000'));
    });
  });
}
