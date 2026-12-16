import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_app/screens/review_pay_screen.dart';

void main() {
  // Wednesday 3 Feb 2027, 12:00 — before Thursday's cutoff, so the
  // bookable week is the one starting Saturday 6 Feb.
  final now = DateTime(2027, 2, 3, 12);
  const student = StudentProfile(fullName: 'طالب تجريبي', phone: '+201012345678', university: 'أكاديمية الشروق');

  Widget app(BookingRepository repo) => ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      repositoryProvider.overrideWithValue(repo),
      pickProofProvider.overrideWithValue(() async => Uint8List.fromList([1, 2, 3])),
    ],
    child: const MiaadApp(),
  );

  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('new student makes an account on one page, then signs back in with the password', (tester) async {
    await phoneSize(tester);
    final repo = DemoBookingRepository(clock: () => now);
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('go-signup')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('full-name')), 'مريم أحمد علي');
    await tester.enterText(find.byKey(const Key('phone')), '0101234567'); // one digit short
    await tester.enterText(find.byKey(const Key('password')), '1234'); // too short
    await tester.ensureVisible(find.byKey(const Key('consent')));
    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('sign-up')));
    await tester.tap(find.byKey(const Key('sign-up')));
    await tester.pumpAndSettle();
    expect(find.textContaining('رقم موبايل مصري صحيح'), findsOneWidget);
    expect(find.textContaining('٨ حروف أو أرقام على الأقل.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone')), '010 1234 5678');
    await tester.enterText(find.byKey(const Key('password')), 'mariam-2027');
    await tester.ensureVisible(find.byKey(const Key('sign-up')));
    await tester.tap(find.byKey(const Key('sign-up')));
    await tester.pumpAndSettle();
    expect(repo.currentProfile?.phone, '+201012345678');
    expect(find.textContaining('آخر موعد لحجز'), findsOneWidget);
  });

  testWidgets('a wrong password is refused', (tester) async {
    await phoneSize(tester);
    final repo = DemoBookingRepository(clock: () => now);
    await repo.signUp(fullName: 'مريم أحمد', phone: '01012345678', password: 'mariam-2027', university: 'الشروق');
    await repo.signOut();
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('phone')), '01012345678');
    await tester.enterText(find.byKey(const Key('password')), 'wrong-pass');
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pumpAndSettle();
    expect(find.textContaining('الرقم أو الباسورد غلط'), findsOneWidget);
    expect(repo.isSignedIn, isFalse);

    await tester.enterText(find.byKey(const Key('password')), 'mariam-2027');
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pumpAndSettle();
    expect(repo.currentProfile?.fullName, 'مريم أحمد');
  });

  testWidgets('after booking, the student can add the other days; booked ones are locked', (tester) async {
    await phoneSize(tester);
    final repo = DemoBookingRepository(clock: () => now, signedInAs: student);
    final week = bookableWeek(now);
    final stop = (await repo.stops()).first;
    final slot = (await repo.returnSlots()).firstWhere((s) => s.isMain);
    await repo.createOrder(
      weekStart: week,
      stop: stop,
      days: [DayChoice(date: week, returnSlotId: slot.id)],
    );
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open-week')), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-days')));
    await tester.pumpAndSettle();

    expect(find.text('محجوز'), findsOneWidget);
    await tester.tap(find.byKey(const Key('day-${DateTime.saturday}')));
    await tester.tap(find.byKey(const Key('day-${DateTime.monday}')));
    await tester.pumpAndSettle();
    expect(find.text('يوم واحد'), findsOneWidget, reason: 'Saturday is already booked, only Monday is new');
  });

  testWidgets('student books two days, then reports a transfer', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(app(DemoBookingRepository(clock: () => now, signedInAs: student)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('book-week')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('stop-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('بجوار المحكمة').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('day-${DateTime.saturday}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('day-${DateTime.monday}')));
    await tester.pumpAndSettle();
    expect(find.text('٢٤٠ ج'), findsOneWidget);
    expect(find.text('يومين'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('continue')));
    await tester.tap(find.byKey(const Key('continue')));
    await tester.pumpAndSettle();
    // Transfer only, no cash, and the booking code stays out of the student's way.
    expect(find.byKey(const Key('method-cash')), findsNothing);
    expect(find.textContaining('MI-'), findsNothing);
    expect(find.byKey(const Key('pay-destination')), findsOneWidget);
    await tester.tap(find.byKey(const Key('method-wallet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('method-instapay')));
    await tester.pumpAndSettle();
    // No screenshot yet: can't send.
    await tester.ensureVisible(find.byKey(const Key('submit-payment')));
    expect(tester.widget<FilledButton>(find.byKey(const Key('submit-payment'))).onPressed, isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('pick-proof')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-proof')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('proof-preview')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('submit-payment')));
    await tester.tap(find.byKey(const Key('submit-payment')));
    await tester.pumpAndSettle();

    // Success screen: sent, not yet confirmed (staff confirms the transfer).
    expect(find.text('حجزك وصلنا 🎉'), findsOneWidget);
    await tester.tap(find.byKey(const Key('back-home')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('open-week')));
    await tester.pumpAndSettle();
    expect(find.text('تم إرسال الدفع'), findsWidgets);
    // While the transfer is under review, days can't be cancelled.
    expect(find.byKey(const Key('cancel-${DateTime.saturday}')), findsNothing);
  });

  testWidgets('cancelling a paid day before cutoff shows the refund', (tester) async {
    await phoneSize(tester);
    final repo = DemoBookingRepository(clock: () => now, signedInAs: student);
    const stop = Stop(id: 's1', name: 'الموقف الرئيسي', zoneName: 'منطقة ١', departure: '06:45');
    final order = await repo.createOrder(
      weekStart: DateTime(2027, 2, 6),
      stop: stop,
      days: [
        DayChoice(date: DateTime(2027, 2, 6), returnSlotId: 'r1600'),
        DayChoice(date: DateTime(2027, 2, 8), returnSlotId: 'r1430'),
      ],
    );
    repo.debugConfirmPayment(order.id);

    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    // Home → رحلاتي → Monday's trip → cancel that day.
    await tester.tap(find.text('رحلاتي'));
    await tester.pumpAndSettle();
    expect(find.text('مؤكد'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('trip-2027-02-08')));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل الرحلة'), findsOneWidget);
    // Paid trip: three steps ticked, the trip day is current.
    expect(find.text('✓'), findsNWidgets(3));

    await tester.scrollUntilVisible(find.byKey(const Key('cancel-${DateTime.monday}')), 200);
    await tester.tap(find.byKey(const Key('cancel-${DateTime.monday}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();

    expect(find.textContaining('هيرجعلك ١٢٠ ج'), findsOneWidget);
    expect(find.textContaining('ملغي'), findsOneWidget);
  });

  test('cancelling after the Thursday cutoff is refused', () async {
    final late = DateTime(2027, 2, 4, 23, 45);
    final repo = DemoBookingRepository(clock: () => late, signedInAs: student);
    const stop = Stop(id: 's1', name: 'x', zoneName: 'y', departure: '06:45');
    final order = await repo.createOrder(
      weekStart: DateTime(2027, 2, 6),
      stop: stop,
      days: [DayChoice(date: DateTime(2027, 2, 6), returnSlotId: 'r1600')],
    );
    expect(
      () => repo.cancelDay(orderId: order.id, date: DateTime(2027, 2, 6)),
      throwsA(isA<RepositoryException>().having((e) => e.code, 'code', 'cancellation_closed')),
    );
  });
}
