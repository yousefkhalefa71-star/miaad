import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

  Future<DemoBookingRepository> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = DemoBookingRepository(clock: () => now);
    await repo.signUp(
      fullName: 'سارة السيد',
      phone: '01012345678',
      password: 'sara-2027',
      university: 'أكاديمية الشروق',
    );
    return repo;
  }

  Future<void> pumpApp(WidgetTester tester, DemoBookingRepository repo) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a confirmed payment shows on the bell, then reads as seen', (tester) async {
    final repo = await start(tester);
    final week = bookableWeek(now);
    final order = await repo.createOrder(
      weekStart: week,
      stop: (await repo.stops()).first,
      days: [DayChoice(date: week, returnSlotId: 'r1600')],
    );
    await repo.submitPayment(orderId: order.id, method: PaymentMethod.instapay, proof: Uint8List.fromList([1]));
    await repo.staffConfirmTransfer(order.id);

    await pumpApp(tester, repo);
    expect(find.descendant(of: find.byKey(const Key('notifications')), matching: find.text('١')), findsOneWidget);
    await tester.tap(find.byKey(const Key('notifications')));
    await tester.pumpAndSettle();
    expect(find.text('الدفع اتأكد ✅'), findsOneWidget);
    expect((await repo.notifications()).single.read, isTrue);
  });

  testWidgets('student changes the password only with the current one', (tester) async {
    final repo = await start(tester);
    await pumpApp(tester, repo);
    await tester.tap(find.text('حسابي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-password')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('current-password')), 'wrong-one');
    await tester.enterText(find.byKey(const Key('new-password')), 'new-pass-1');
    await tester.enterText(find.byKey(const Key('repeat-password')), 'new-pass-1');
    await tester.tap(find.byKey(const Key('save-password')));
    await tester.pumpAndSettle();
    expect(find.text('الباسورد الحالي غلط.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('current-password')), 'sara-2027');
    await tester.tap(find.byKey(const Key('save-password')));
    await tester.pumpAndSettle();
    expect(find.text('الباسورد اتغيّر ✅'), findsOneWidget);

    await repo.signOut();
    await expectLater(repo.signIn(phone: '01012345678', password: 'sara-2027'), throwsA(isA<RepositoryException>()));
    await repo.signIn(phone: '01012345678', password: 'new-pass-1');
  });
}
