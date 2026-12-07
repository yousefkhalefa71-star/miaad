import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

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

  testWidgets('a manager adds, removes and reorders pickup points', (tester) async {
    final repo = await signIn(tester, '01000000003'); // manager
    await tester.tap(find.text('المحطات').first);
    await tester.pumpAndSettle();
    expect(find.text('كفر الشوبك'), findsOneWidget);

    Future<void> menu(int i, String item) async {
      await tester.tap(find.byKey(Key('point-menu-$i')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await menu(3, 'شيل النقطة');
    await tester.tap(find.byKey(const Key('add-point')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('point-name')), 'قليوب');
    await tester.pump();
    await tester.tap(find.byKey(const Key('point-ok')));
    await tester.pumpAndSettle();
    await menu(3, 'لفوق ↑');
    await tester.tap(find.byKey(const Key('save-points')));
    await tester.pumpAndSettle();

    final stops = await repo.stops();
    expect([for (final s in stops) '${s.zoneName} ${s.departure} ${s.name}'], [
      'المحطة ١ 08:00 شبين القناطر — بجوار المحكمة',
      'المحطة ٢ 08:05 المرور',
      'المحطة ٣ 08:00 قليوب',
      'المحطة ٤ 08:10 الطبالين',
    ]);
    expect(find.textContaining('اتحفظت'), findsOneWidget);
  });

  testWidgets('assistants do not get the page', (tester) async {
    await signIn(tester, '01000000004');
    expect(find.text('المحطات'), findsNothing);
  });
}
