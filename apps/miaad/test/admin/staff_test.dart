import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/admin/data/admin_data.dart';
import 'package:miaad_app/admin/data/staff_session.dart';
import 'package:miaad_app/app.dart';
import 'package:miaad_core/miaad_core.dart';

void main() {
  final now = DateTime(2027, 2, 3, 12);

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => now)]);
    addTearDown(c.dispose);
    return c;
  }

  group('sign-in', () {
    test('a phone that is not staff stays a student', () {
      final c = container();
      expect(c.read(staffSessionProvider.notifier).signInIfStaff('01099999999'), isFalse);
      expect(c.read(currentStaffProvider), isNull);
    });

    test('the role comes from the staff list, not from the sign-in', () {
      final c = container();
      c.read(staffSessionProvider.notifier).signInIfStaff('010 0000 0004');
      expect(c.read(currentStaffProvider)!.role, StaffRole.assistant);
    });

    test('a suspended member is signed out at once', () {
      final c = container();
      c.read(staffSessionProvider.notifier).debugSignInAs(StaffRole.owner);
      c.read(staffDirectoryProvider.notifier).setActive('u4', false);
      expect(c.read(staffSessionProvider.notifier).signInIfStaff('01000000004'), isFalse);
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
      c.read(staffSessionProvider.notifier).signInIfStaff('01122223333');
      expect(c.read(currentStaffProvider)!.name, 'سارة');
    });
  });

  group('what each role sees', () {
    Future<void> signInAs(WidgetTester tester, String phone) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: [clockProvider.overrideWithValue(() => now)], child: const MiaadApp()),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('phone')), phone);
      await tester.tap(find.byKey(const Key('send-code')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('code')), '123456');
      await tester.tap(find.byKey(const Key('verify')));
      await tester.pumpAndSettle();
    }

    const ownerOnly = ['الكشف الأسبوعي', 'الأسعار', 'الموظفين'];

    testWidgets('assistant', (tester) async {
      await signInAs(tester, '01000000004');
      expect(find.text('الدفع'), findsOneWidget);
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

    testWidgets('a number that is not staff opens the student side', (tester) async {
      await signInAs(tester, '01099999999');
      expect(find.byKey(const Key('full-name')), findsOneWidget);
      expect(find.text('خطة العربيات'), findsNothing);
    });

    testWidgets('signing out of the staff side returns to sign-in', (tester) async {
      await signInAs(tester, '01000000004');
      await tester.tap(find.byKey(const Key('sign-out')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('phone')), findsOneWidget);
    });
  });
}
