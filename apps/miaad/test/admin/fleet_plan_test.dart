import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

  testWidgets('no "full" before management sets vehicles; the plan then sets the seats', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          repositoryProvider.overrideWithValue(DemoBookingRepository(clock: () => now)),
        ],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone')), '01000000003'); // manager
    await tester.enterText(find.byKey(const Key('password')), 'any-password');
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الحجوزات').first);
    await tester.pumpAndSettle();
    expect(find.text('ممتلئة'), findsNothing);
    expect(find.text('العربيات لسه متحددتش'), findsNWidgets(6 + 2)); // 6 days + 2 return times

    // 4 microbuses from Shibin for every day of the week.
    await tester.tap(find.text('خطة العربيات').first);
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('more-z1-microbus')));
      await tester.pump();
    }
    expect(find.text('٤ ميكروباص'), findsOneWidget);
    await tester.tap(find.byKey(const Key('copy-fleet-week')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الحجوزات').first);
    await tester.pumpAndSettle();
    expect(find.text('العربيات لسه متحددتش'), findsNWidgets(2)); // only the return times, not set yet
    // The demo has well over 56 students a day, so every day is short.
    expect(find.textContaining('ناقص'), findsWidgets);
  });
}
