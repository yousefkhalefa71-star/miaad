/// Staff roles and what each may do. The single source of truth for the
/// admin panel UI; the database enforces the same rules (RLS + RPCs).
library;

enum StaffRole {
  owner('مالك'),
  manager('مدير تشغيل'),
  assistant('مساعد');

  const StaffRole(this.label);
  final String label;
}

enum Permission {
  viewDashboard,
  viewMoneyOnDashboard,
  reviewPayments,
  viewBookingsAndManifests,
  payOutPolicyRefund,
  requestExceptionRefund,
  approveExceptionRefund,
  viewFleetPlan,
  viewFleetCosts,
  manageZonesStopsTimes,
  assignVehiclesAndCaptains,
  suspendStudents,
  viewWeeklyReport,
  managePricesAndRates,
  manageStaff,
}

const _assistant = {
  Permission.viewDashboard,
  Permission.reviewPayments,
  Permission.viewBookingsAndManifests,
  Permission.payOutPolicyRefund,
  Permission.requestExceptionRefund,
};

const _manager = {
  ..._assistant,
  Permission.viewFleetPlan,
  Permission.manageZonesStopsTimes,
  Permission.assignVehiclesAndCaptains,
  Permission.suspendStudents,
};

bool can(StaffRole role, Permission permission) => switch (role) {
  StaffRole.owner => true,
  StaffRole.manager => _manager.contains(permission),
  StaffRole.assistant => _assistant.contains(permission),
};
