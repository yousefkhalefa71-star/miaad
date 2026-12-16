import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_core/miaad_core.dart';

/// "Book the same days" on the home page, a week after the student booked.
void main() {
  testWidgets('home offers last week\'s days and the booking opens with them picked', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var now = DateTime(2027, 2, 3, 12);
    const student = StudentProfile(fullName: 'طالب تجريبي', phone: '+201012345678', university: 'أكاديمية الشروق');
    final repo = DemoBookingRepository(clock: () => now, signedInAs: student);
    final week = bookableWeek(now);
    final stop = (await repo.stops()).firstWhere((s) => s.name == 'المرور');
    await repo.createOrder(
      weekStart: week,
      stop: stop,
      days: [
        DayChoice(date: week, returnSlotId: 'r1600'),
        DayChoice(date: week.add(const Duration(days: 2)), returnSlotId: 'r1600'),
      ],
    );
    now = now.add(const Duration(days: 7));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('السبت · الاتنين · من المرور'), findsOneWidget);
    await tester.tap(find.byKey(const Key('repeat-last-week')));
    await tester.pumpAndSettle();
    expect(find.text('يومين'), findsOneWidget);
    expect(find.textContaining('المرور', findRichText: true), findsWidgets);
  });
  testWidgets('a stop closed since last week is not picked again', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var now = DateTime(2027, 2, 3, 12);
    const student = StudentProfile(fullName: 'طالب تجريبي', phone: '+201012345678', university: 'أكاديمية الشروق');
    final repo = DemoBookingRepository(clock: () => now, signedInAs: student);
    final week = bookableWeek(now);
    final stops = await repo.stops();
    await repo.createOrder(
      weekStart: week,
      stop: stops.firstWhere((s) => s.name == 'المرور'),
      days: [DayChoice(date: week, returnSlotId: 'r1600')],
    );
    await repo.staffSavePickupPoints([
      for (final s in stops)
        if (s.name != 'المرور') (id: s.id, name: s.name, departure: s.departure, isStart: s.isStart),
    ]);
    now = now.add(const Duration(days: 7));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('repeat-last-week')));
    await tester.pumpAndSettle();
    expect(find.text('يوم واحد'), findsOneWidget, reason: 'the day is still picked');
    expect(find.textContaining('المرور', findRichText: true), findsNothing, reason: 'the closed stop is not');
  });
}
