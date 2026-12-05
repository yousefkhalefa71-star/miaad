import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import 'data/staff_session.dart';
import 'screens/bookings_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/fleet_plan_screen.dart';
import 'screens/payments_review_screen.dart';
import 'screens/prices_screen.dart';
import 'screens/refunds_screen.dart';
import 'screens/staff_screen.dart';
import 'screens/staff_sign_in_screen.dart';
import 'screens/weekly_report_screen.dart';

// Runs on demo data until the Supabase project is connected.
void main() {
  runApp(const ProviderScope(child: MiaadAdminApp()));
}

class MiaadAdminApp extends StatelessWidget {
  const MiaadAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ميعاد — الإدارة',
      debugShowCheckedModeBanner: false,
      theme: miaadTheme(),
      themeMode: ThemeMode.light,
      locale: miaadLocale,
      supportedLocales: const [miaadLocale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const _Gate(),
    );
  }
}

/// No staff session → sign-in. Nothing in the panel renders without one.
class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentStaffProvider);
    return me == null ? const StaffSignInScreen() : AdminShell(key: ValueKey(me.id));
  }
}

class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  var _index = 0;

  /// (icon, label, page, permission needed). Pages a role may not see are
  /// not built at all.
  static const _pages = <(IconData, String, Widget, Permission)>[
    (Icons.home_rounded, 'لوحة التحكم', DashboardScreen(), Permission.viewDashboard),
    (Icons.payments_outlined, 'التحويلات', PaymentsReviewScreen(), Permission.reviewPayments),
    (Icons.event_note_outlined, 'الحجوزات', BookingsScreen(), Permission.viewBookingsAndManifests),
    (Icons.undo, 'الاستردادات', RefundsScreen(), Permission.payOutPolicyRefund),
    (Icons.airport_shuttle_outlined, 'خطة العربيات', FleetPlanScreen(), Permission.viewFleetPlan),
    (Icons.summarize_outlined, 'الكشف الأسبوعي', WeeklyReportScreen(), Permission.viewWeeklyReport),
    (Icons.sell_outlined, 'الأسعار', PricesScreen(), Permission.managePricesAndRates),
    (Icons.badge_outlined, 'الموظفين', StaffScreen(), Permission.manageStaff),
  ];

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentStaffProvider)!;
    final pages = [
      for (final p in _pages)
        if (can(me.role, p.$4)) p,
    ];
    final index = _index.clamp(0, pages.length - 1);

    final wide = MediaQuery.sizeOf(context).width >= 900;

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: wide ? 230 : 76,
            color: MiaadColors.navy,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                    child: Row(
                      mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.directions_bus_rounded, color: MiaadColors.yellow, size: 30),
                        if (wide) ...[
                          const SizedBox(width: 8),
                          const Text(
                            'ميعاد',
                            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'الإدارة',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  for (final (i, (icon, label, _, _)) in pages.indexed)
                    _SideItem(
                      icon: icon,
                      label: label,
                      selected: i == index,
                      wide: wide,
                      onTap: () => setState(() => _index = i),
                    ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    child: Column(
                      children: [
                        if (wide) ...[
                          Text(
                            me.name,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            textAlign: TextAlign.center,
                          ),
                          Container(
                            key: const Key('my-role'),
                            margin: const EdgeInsets.only(top: 4, bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: MiaadColors.yellow.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(me.role.label, style: const TextStyle(color: MiaadColors.yellow, fontSize: 12)),
                          ),
                        ],
                        IconButton(
                          key: const Key('sign-out'),
                          tooltip: 'تسجيل الخروج',
                          icon: const Icon(Icons.logout, color: Colors.white70),
                          onPressed: () => ref.read(staffSessionProvider.notifier).signOut(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(index: index, children: [for (final p in pages) p.$3]),
          ),
        ],
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.wide,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final bool wide;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : Colors.white.withValues(alpha: 0.72);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Material(
        color: selected ? Colors.white.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Tooltip(
            message: wide ? '' : label,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                children: [
                  Icon(icon, color: color, size: 22),
                  if (wide) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(color: color, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
