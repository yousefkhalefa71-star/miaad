import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_core/miaad_core.dart';

/// Students and staff use the same app and the same data: cash a student
/// owes is recorded by staff and the student then sees the week as paid.
void main() {
  final now = DateTime(2027, 2, 3, 12);

  testWidgets('student pays cash, staff records it, student sees it paid', (tester) async {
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

    Future<void> signIn(String phone) async {
      await tester.enterText(find.byKey(const Key('phone')), phone);
      await tester.tap(find.byKey(const Key('send-code')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('code')), '123456');
      await tester.tap(find.byKey(const Key('verify')));
      await tester.pumpAndSettle();
    }

    // 1. A student books two days (cash, the default).
    await repo.verifyCode(login: '+201012345678', code: '123456');
    await repo.registerProfile(fullName: 'سارة السيد', university: 'أكاديمية الشروق');
    final stop = (await repo.stops()).first;
    final week = bookableWeek(now);
    final order = await repo.createOrder(
      weekStart: week,
      stop: stop,
      days: [
        DayChoice(date: week, returnSlotId: 'r1600'),
        DayChoice(date: week.add(const Duration(days: 2)), returnSlotId: 'r1600'),
      ],
    );
    await repo.signOut();

    // 2. The assistant signs in on the same app and records the cash.
    await signIn('01000000004');
    await tester.tap(find.text('الدفع'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('cash-code')), order.referenceCode);
    await tester.pump();
    expect(find.text('سارة السيد · ${order.referenceCode}'), findsOneWidget);
    await tester.tap(find.byKey(const Key('record-cash')));
    await tester.pumpAndSettle();
    expect(find.textContaining('سجّله مساعد'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // let the confirmation snackbar go
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sign-out')));
    await tester.pumpAndSettle();

    // 3. The student signs back in: the week is paid.
    await signIn('01012345678');
    expect(find.byKey(const Key('full-name')), findsNothing, reason: 'the profile is kept');
    expect((await repo.orders()).single.status, OrderStatus.paid);
  });
}
