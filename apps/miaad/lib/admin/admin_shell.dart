import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../widgets/ui.dart';
import 'data/money.dart' show liveChangesProvider, liveRefundsProvider, liveWeekProvider;
import 'data/staff_session.dart';
import 'screens/bookings_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/fleet_plan_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/payments_review_screen.dart';
import 'screens/pickup_points_screen.dart';
import 'screens/prices_screen.dart';
import 'screens/refunds_screen.dart';
import 'screens/staff_screen.dart';
import 'screens/students_screen.dart';
import 'screens/trips_screen.dart';
import 'screens/weekly_report_screen.dart';

/// The staff side of the app. The router only opens it for a signed-in,
/// active staff member; each page is built only if the role may see it.
class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> {
  var _index = 0;

  /// Pages opened so far. The rest aren't built, so they don't load their data until visited.
  final _opened = <int>{0};

  /// (icon, label, page, permission needed). Pages a role may not see are
  /// not built at all.
  static const _pages = <(IconData, String, Widget, Permission)>[
    (Icons.home_rounded, 'لوحة التحكم', DashboardScreen(), Permission.viewDashboard),
    (Icons.payments_outlined, 'الدفع', PaymentsReviewScreen(), Permission.reviewPayments),
    (Icons.event_note_outlined, 'الحجوزات', BookingsScreen(), Permission.viewBookingsAndManifests),
    (Icons.directions_bus_outlined, 'رحلات اليوم', TripsScreen(), Permission.viewBookingsAndManifests),
    (Icons.school_outlined, 'الطلاب', StudentsScreen(), Permission.viewBookingsAndManifests),
    (Icons.forum_outlined, 'رسائل الطلاب', MessagesScreen(), Permission.viewBookingsAndManifests),
    (Icons.undo, 'الاستردادات', RefundsScreen(), Permission.payOutPolicyRefund),
    (Icons.airport_shuttle_outlined, 'خطة العربيات', FleetPlanScreen(), Permission.viewFleetPlan),
    (Icons.summarize_outlined, 'الكشف الأسبوعي', WeeklyReportScreen(), Permission.viewWeeklyReport),
    (Icons.pin_drop_outlined, 'المحطات', PickupPointsScreen(), Permission.manageZonesStopsTimes),
    (Icons.sell_outlined, 'الأسعار', PricesScreen(), Permission.managePricesAndRates),
    (Icons.badge_outlined, 'الموظفين', StaffScreen(), Permission.manageStaff),
  ];

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentStaffProvider);
    ref.listen(liveChangesProvider, (_, _) {
      ref
        ..invalidate(liveWeekProvider)
        ..invalidate(liveRefundsProvider)
        ..invalidate(awaitingOrdersProvider);
    });
    // Signed out or suspended: the router is about to leave this page.
    if (me == null) return const SizedBox.shrink();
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
            color: MiaadColors.ink,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                    child: Row(
                      mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                      children: [
                        Wordmark(size: wide ? 30 : 20),
                        if (wide) ...[
                          const SizedBox(width: 8),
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
                  // Scrolls on short screens; the account block stays at the bottom.
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        for (final (i, (icon, label, _, _)) in pages.indexed)
                          _SideItem(
                            icon: icon,
                            label: label,
                            selected: i == index,
                            wide: wide,
                            onTap: () => setState(() => _opened.add(_index = i)),
                          ),
                      ],
                    ),
                  ),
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
                              color: MiaadColors.amber.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(me.role.label, style: const TextStyle(color: MiaadColors.amber, fontSize: 12)),
                          ),
                        ],
                        IconButton(
                          key: const Key('sign-out'),
                          tooltip: 'اخرج',
                          icon: const Icon(Icons.logout, color: Colors.white70),
                          onPressed: () => ref.read(authProvider.notifier).signOut(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: index,
              children: [for (final (i, p) in pages.indexed) _opened.contains(i) ? p.$3 : const SizedBox.shrink()],
            ),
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
      // Icon-only on narrow screens: screen readers still need the page name.
      child: Semantics(
        button: true,
        selected: selected,
        label: wide ? null : label,
        child: Material(
          color: selected ? Colors.white.withValues(alpha: 0.1) : Colors.transparent,
          shape: selected
              ? const BorderDirectional(start: BorderSide(color: MiaadColors.amber, width: 3))
              : const Border(),
          child: InkWell(
            onTap: onTap,
            child: Tooltip(
              message: wide ? '' : label,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child: Row(
                  mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: selected ? MiaadColors.amber : color, size: 22),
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
      ),
    );
  }
}
