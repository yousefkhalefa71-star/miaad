import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/captain.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_app/screens/home_screen.dart';
import 'package:miaad_core/miaad_core.dart';

/// The captain's checklist, the captain rules, and suspending a student.
void main() {
  final now = DateTime(2027, 2, 3, 7, 30);

  Future<DemoBookingRepository> signIn(WidgetTester tester, String phone) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = DemoBookingRepository(clock: () => now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone')), phone);
    await tester.enterText(find.byKey(const Key('password')), 'any-password');
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('the captain marks who got on and tells riders the vehicle left', (tester) async {
    final repo = await signIn(tester, '01000000009');
    await tester.tap(find.byKey(const Key('captain-t-am')));
    await tester.pumpAndSettle();
    expect(find.text('ركب ٠ من ٤'), findsOneWidget);

    await tester.tap(find.byKey(const Key('present-b-st1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('absent-b-st2')));
    await tester.pumpAndSettle();
    expect(find.text('ركب ١ من ٤ · ماجاش ١'), findsOneWidget);

    await tester.tap(find.byKey(const Key('trip-event')));
    await tester.pumpAndSettle();
    expect(find.text('وصلنا'), findsOneWidget);
    expect((await repo.captainTrip('t-am')).phase, TripPhase.departed);
  });

  testWidgets('a student who is not a captain sees no captain banner', (tester) async {
    await signIn(tester, '01000000009');
    expect(find.byKey(const Key('captain-t-am')), findsOneWidget);
    final other = DemoBookingRepository(clock: () => now);
    await other.signUp(fullName: 'سارة السيد', phone: '01012345678', password: 'sara-2027', university: 'الشروق');
    expect(await other.myTripsToday(), isEmpty);
  });

  testWidgets('a rider sees where the vehicle is', (tester) async {
    // The demo captain also rides the return trip, as a plain rider.
    final repo = await signIn(tester, '01000000009');
    expect(find.text('عربية الرجوع لسه ماتحركتش · ميعادها ٤:٠٠ م'), findsOneWidget);
    await repo.tripEvent('t-pm', departed: true);
    expect((await repo.myTripsToday()).last.departedAt, now);

    final left = DateTime(2027, 2, 3, 8, 2);
    TodayTrip am({DateTime? eta}) => TodayTrip(
      id: 't',
      toCampus: true,
      departs: '08:00',
      phase: TripPhase.departed,
      isCaptain: false,
      departedAt: left,
      eta: eta,
    );
    expect(whereIsTheVan(am(eta: DateTime(2027, 2, 3, 8, 7))), 'العربية اتحركت ٨:٠٢ ص · هتوصلك حوالي ٨:٠٧ ص');
    expect(whereIsTheVan(am()), 'العربية اتحركت ٨:٠٢ ص وجاية في السكة');
  });

  test('the captain must ride the trip; a suspended student cannot book', () async {
    final repo = DemoBookingRepository(clock: () => now);
    await expectLater(repo.staffSetTripCaptain('t-am', 'nobody'), throwsA(isA<RepositoryException>()));
    await repo.staffSetTripCaptain('t-pm', 'st1');
    expect((await repo.staffDayTrips(now)).last.captainName, 'سارة محمود');

    await repo.signUp(fullName: 'سارة السيد', phone: '01012345678', password: 'sara-2027', university: 'الشروق');
    final me = (await repo.staffStudents()).firstWhere((s) => s.name == 'سارة السيد');
    await repo.staffSetStudentActive(me.id, false);
    expect((await repo.staffStudents()).firstWhere((s) => s.id == me.id).active, isFalse);
    final stop = (await repo.stops()).first;
    await expectLater(
      repo.createOrder(
        weekStart: bookableWeek(now),
        stop: stop,
        days: [DayChoice(date: bookableWeek(now), returnSlotId: 'r1600')],
      ),
      throwsA(isA<RepositoryException>().having((e) => e.code, 'code', 'account_not_active')),
    );
  });

  testWidgets('staff see the day trips and the students list', (tester) async {
    await signIn(tester, '01000000001');
    await tester.tap(find.text('رحلات اليوم').first);
    await tester.pumpAndSettle();
    expect(find.text('من شبين القناطر — بجوار المحكمة'), findsOneWidget);
    await tester.tap(find.text('الطلاب').first);
    await tester.pumpAndSettle();
    expect(find.text('كابتن تجريبي'), findsOneWidget);
  });
}
