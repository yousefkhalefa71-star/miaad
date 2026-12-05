import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_admin/data/admin_data.dart';
import 'package:miaad_admin/data/staff_session.dart';
import 'package:miaad_admin/main.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => now)]);
    addTearDown(c.dispose);
    return c;
  }

  group('sign-in', () {
    test('a phone that is not staff never gets a code', () {
      final c = container();
      expect(() => c.read(staffSessionProvider.notifier).sendCode('01099999999'), throwsA(isA<StaffRuleError>()));
    });

    test('the role comes from the staff list, not from the sign-in', () async {
      final c = container();
      await c.read(staffSessionProvider.notifier).verify('010 0000 0004', '123456');
      expect(c.read(currentStaffProvider)!.role, StaffRole.assistant);
    });

    test('a suspended member is signed out at once', () async {
      final c = container();
      await c.read(staffSessionProvider.notifier).verify('01000000004', '123456');
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
      c.read(staffDirectoryProvider.notifier).setActive('u4', false);
      expect(() => c.read(staffSessionProvider.notifier).sendCode('01000000004'), throwsA(isA<StaffRuleError>()));
    });
  });

  group('staff management', () {
    test('only owners manage staff', () {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.manager);
      expect(
        () =>
            c.read(staffDirectoryProvider.notifier).add(name: 'موظف جديد', phone: '01011111111', role: StaffRole.owner),
        throwsA(isA<StaffRuleError>()),
      );
      expect(
        () => c.read(staffDirectoryProvider.notifier).setRole('u3', StaffRole.owner),
        throwsA(isA<StaffRuleError>()),
        reason: 'a manager cannot promote himself',
      );
    });

    test('the last owner cannot be demoted or suspended', () {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner); // u1
      final dir = c.read(staffDirectoryProvider.notifier);
      dir.setRole('u2', StaffRole.manager); // two owners → one
      expect(() => dir.setRole('u1', StaffRole.assistant), throwsA(isA<StaffRuleError>()));
      expect(() => dir.setActive('u1', false), throwsA(isA<StaffRuleError>()));
    });

    test('owner adds an assistant who can then sign in', () async {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
      c.read(staffDirectoryProvider.notifier).add(name: 'سارة', phone: '01122223333', role: StaffRole.assistant);
      await c.read(staffSessionProvider.notifier).verify('01122223333', '111111');
      expect(c.read(currentStaffProvider)!.name, 'سارة');
    });
  });

  group('what each role sees', () {
    Future<void> signInAs(WidgetTester tester, String phone) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: [clockProvider.overrideWithValue(() => now)], child: const MiaadAdminApp()),
      );
      await tester.enterText(find.byKey(const Key('staff-phone')), phone);
      await tester.tap(find.byKey(const Key('staff-continue')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('staff-code')), '123456');
      await tester.tap(find.byKey(const Key('staff-continue')));
      await tester.pumpAndSettle();
    }

    const ownerOnly = ['الكشف الأسبوعي', 'الأسعار', 'الموظفين'];

    testWidgets('assistant', (tester) async {
      await signInAs(tester, '01000000004');
      expect(find.text('التحويلات'), findsOneWidget);
      expect(find.text('خطة العربيات'), findsNothing);
      for (final page in ownerOnly) {
        expect(find.text(page), findsNothing, reason: page);
      }
    });

    testWidgets('operations manager', (tester) async {
      await signInAs(tester, '01000000003');
      expect(find.text('خطة العربيات'), findsOneWidget);
      for (final page in ownerOnly) {
        expect(find.text(page), findsNothing, reason: page);
      }
    });

    testWidgets('owner', (tester) async {
      await signInAs(tester, '01000000001');
      for (final page in ['خطة العربيات', ...ownerOnly]) {
        expect(find.text(page), findsWidgets, reason: page);
      }
    });

    testWidgets('unknown number stays on the sign-in screen', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: [clockProvider.overrideWithValue(() => now)], child: const MiaadAdminApp()),
      );
      await tester.enterText(find.byKey(const Key('staff-phone')), '01099999999');
      await tester.tap(find.byKey(const Key('staff-continue')));
      await tester.pumpAndSettle();
      expect(find.textContaining('مش مسجّل كموظف'), findsOneWidget);
      expect(find.byKey(const Key('staff-code')), findsNothing);
    });
  });
}
