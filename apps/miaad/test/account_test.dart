import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_core/miaad_core.dart';

/// The account page: messages reach staff, privacy opens, delete is guarded.
void main() {
  final now = DateTime(2027, 2, 3, 12);

  Future<DemoBookingRepository> openAccount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = DemoBookingRepository(clock: () => now);
    await repo.signUp(
      fullName: 'سارة السيد',
      phone: '01012345678',
      password: 'sara-2027',
      university: 'أكاديمية الشروق',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now), repositoryProvider.overrideWithValue(repo)],
        child: const MiaadApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('حسابي'));
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('complaint and route request reach staff, who close the complaint', (tester) async {
    await openAccount(tester);

    await tapKey(tester, 'complaint');
    await tester.enterText(find.byKey(const Key('complaint-body')), 'قصير');
    await tapKey(tester, 'send');
    expect(find.text('اكتب 10 حروف على الأقل'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('complaint-body')), 'العربية اتأخرت نص ساعة يوم السبت');
    await tapKey(tester, 'send');
    expect(find.text('وصلتنا، وهنرد عليك قريب ✅'), findsOneWidget);
    expect(find.byKey(const Key('delete-account')), findsOneWidget); // back on the account page

    await tapKey(tester, 'route-request');
    await tester.enterText(find.byKey(const Key('route-destination')), 'جامعة عين شمس');
    await tester.enterText(find.byKey(const Key('route-area')), 'مدينة نصر');
    await tapKey(tester, 'send');

    await tapKey(tester, 'privacy');
    expect(find.text('بناخد منك إيه'), findsOneWidget);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();

    // The assistant sees both and closes the complaint with a reply.
    await tapKey(tester, 'sign-out');
    await tester.enterText(find.byKey(const Key('phone')), '01000000004');
    await tester.enterText(find.byKey(const Key('password')), 'any-password');
    await tapKey(tester, 'sign-in');
    await tester.tap(find.text('رسائل الطلاب').first);
    await tester.pumpAndSettle();
    expect(find.text('العربية اتأخرت نص ساعة يوم السبت'), findsOneWidget);
    expect(find.text('جامعة عين شمس — مدينة نصر'), findsOneWidget);
    await tester.tap(find.text('اقفل الشكوى').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('resolution')), 'اتكلمنا مع السواق');
    await tapKey(tester, 'close-complaint');
    expect(find.textContaining('الرد: اتكلمنا مع السواق'), findsOneWidget);
  });

  testWidgets('delete is refused with an unpaid week, then works once it is cancelled', (tester) async {
    final repo = await openAccount(tester);
    final week = bookableWeek(now);
    final order = await repo.createOrder(
      weekStart: week,
      stop: (await repo.stops()).first,
      days: [DayChoice(date: week, returnSlotId: 'r1600')],
    );

    await tapKey(tester, 'delete-account');
    await tapKey(tester, 'confirm-delete');
    expect(find.text(messageForRpcError('has_upcoming_bookings')), findsOneWidget);
    expect(find.byKey(const Key('delete-account')), findsOneWidget);

    await repo.cancelDay(orderId: order.id, date: week);
    await tapKey(tester, 'delete-account');
    await tapKey(tester, 'confirm-delete');
    expect(find.byKey(const Key('sign-in')), findsOneWidget);
    await expectLater(
      repo.signUp(fullName: 'سارة السيد', phone: '01012345678', password: 'new-pass-1', university: 'الشروق'),
      completes, // the number is free again
    );
  });

  testWidgets('WhatsApp falls back to showing the number when it cannot open', (tester) async {
    await openAccount(tester);
    // The test platform has no WhatsApp or browser, so opening fails for real.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('whatsapp')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.textContaining('201032453163'), findsOneWidget);
  });
}
