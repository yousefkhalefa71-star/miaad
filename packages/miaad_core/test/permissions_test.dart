import 'package:flutter_test/flutter_test.dart';
import 'package:miaad_core/src/permissions.dart';

void main() {
  test('owner can do everything', () {
    for (final p in Permission.values) {
      expect(can(StaffRole.owner, p), isTrue, reason: '$p');
    }
  });

  test('manager runs operations but never sees money or staff', () {
    for (final p in [Permission.viewFleetPlan, Permission.manageZonesStopsTimes, Permission.suspendStudents]) {
      expect(can(StaffRole.manager, p), isTrue, reason: '$p');
    }
    for (final p in [
      Permission.viewMoneyOnDashboard,
      Permission.viewFleetCosts,
      Permission.viewWeeklyReport,
      Permission.managePricesAndRates,
      Permission.approveExceptionRefund,
      Permission.manageStaff,
    ]) {
      expect(can(StaffRole.manager, p), isFalse, reason: '$p');
    }
  });

  test('assistant handles payments and refunds only', () {
    expect(can(StaffRole.assistant, Permission.reviewPayments), isTrue);
    expect(can(StaffRole.assistant, Permission.payOutPolicyRefund), isTrue);
    expect(can(StaffRole.assistant, Permission.viewFleetPlan), isFalse);
    expect(can(StaffRole.assistant, Permission.suspendStudents), isFalse);
    expect(can(StaffRole.assistant, Permission.manageStaff), isFalse);
  });
}
