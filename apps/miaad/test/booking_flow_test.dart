import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';

void main() {
  // Wednesday 3 Feb 2027, 12:00 — before Thursday's cutoff, so the
  // bookable week is the one starting Saturday 6 Feb.
  final now = DateTime(2027, 2, 3, 12);
  const student = StudentProfile(fullName: 'طالب تجريبي', phone: '+201012345678', university: 'أكاديمية الشروق');

  Widget app(BookingRepository repo) => ProviderScope(
    overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
    child: const MiaadApp(),
  );

  Future<void> phoneSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('new student signs in with phone and code, then registers', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(app(DemoBookingRepository(clock: () => now)));
    await tester.pumpAndSettle();

    expect(find.text('أهلًا بيك في ميعاد'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('phone')), '0101234567'); // one digit short
    await tester.tap(find.byKey(const Key('send-code')));
    await tester.pumpAndSettle();
    expect(find.textContaining('إيميل صحيح أو رقم موبايل'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone')), '010 1234 5678');
    await tester.tap(find.byKey(const Key('send-code')));
    await tester.pumpAndSettle();
    expect(find.textContaining('010 1234 5678'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('code')), '482913'); // auto-submits at 6 digits
    await tester.pumpAndSettle();
    expect(find.text('عرّفنا بيك'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('full-name')), 'مريم أحمد علي');
    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('register')));
    await tester.pumpAndSettle();

    expect(find.textContaining('آخر موعد لحجز'), findsOneWidget);
  });

  testWidgets('signing in by email asks for a mobile at registration', (tester) async {
    await phoneSize(tester);
    final repo = DemoBookingRepository(clock: () => now);
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('phone')), ' Mariam@Gmail.com ');
    await tester.tap(find.byKey(const Key('send-code')));
    await tester.pumpAndSettle();
    expect(find.textContaining('mariam@gmail.com'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('code')), '482913');
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('full-name')), 'مريم أحمد علي');
    await tester.tap(find.byKey(const Key('consent')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('register')));
    await tester.pumpAndSettle();
    expect(find.textContaining('رقم موبايل مصري صحيح'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('register-phone')), '011 5555 0000');
    await tester.tap(find.byKey(const Key('register')));
    await tester.pumpAndSettle();
    expect(repo.currentProfile?.phone, '+201155550000');
  });

  testWidgets('student books two days, then reports a transfer', (tester) async {
    await phoneSize(tester);
    await tester.pumpWidget(app(DemoBookingRepository(clock: () => now, signedInAs: student)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('book-week')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('stop-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('الموقف الرئيسي').last);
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
    expect(find.textContaining('MI-'), findsWidgets);

    // Cash is the default (V1): instructions, no transfer form.
    expect(find.byKey(const Key('cash-instructions')), findsOneWidget);
    expect(find.byKey(const Key('transaction-ref')), findsNothing);

    // InstaPay shows where to send the money, then the transfer form.
    await tester.tap(find.byKey(const Key('method-instapay')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pay-destination')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('transaction-ref')));
    await tester.enterText(find.byKey(const Key('transaction-ref')), '123456789');
    await tester.ensureVisible(find.byKey(const Key('submit-payment')));
    await tester.tap(find.byKey(const Key('submit-payment')));
    await tester.pumpAndSettle();

    // Success screen: sent, not yet confirmed (staff confirms the transfer).
    expect(find.text('تم إرسال حجزك 🎉'), findsOneWidget);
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

    await tester.ensureVisible(find.byKey(const Key('cancel-${DateTime.monday}')));
    await tester.tap(find.byKey(const Key('cancel-${DateTime.monday}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();

    expect(find.textContaining('هيرجعلك ١٢٠ ج'), findsOneWidget);
    expect(find.text('ملغي'), findsOneWidget);
  });

  test('cancelling after the Thursday cutoff is refused', () async {
    final late = DateTime(2027, 2, 4, 22, 30);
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
