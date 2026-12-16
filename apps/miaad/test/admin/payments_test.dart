import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_app/admin/data/staff_session.dart';
import 'package:miaad_app/admin/screens/payments_review_screen.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.assistant);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Directionality(textDirection: TextDirection.rtl, child: PaymentsReviewScreen()),
        ),
      ),
    );
    await tester.pump(); // orders load asynchronously
    return container;
  }

  testWidgets('rejecting a transfer needs a reason', (tester) async {
    await pump(tester);
    await tester.tap(find.text('ارفض').first);
    await tester.pumpAndSettle();
    final reject = find.widgetWithText(FilledButton, 'ارفض التحويل');
    expect(tester.widget<FilledButton>(reject).onPressed, isNull);
    await tester.tap(find.text('المبلغ ناقص'));
    await tester.pumpAndSettle();
    await tester.tap(reject);
    await tester.pumpAndSettle();
    expect(find.textContaining('مرفوض (المبلغ ناقص)'), findsOneWidget);
  });
}
