import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import 'admin/admin_shell.dart' deferred as admin;
import 'data/models.dart';
import 'data/providers.dart';
import 'screens/account_pages.dart';
import 'screens/account_screen.dart';
import 'screens/book_week_screen.dart';
import 'screens/booking_done_screen.dart';
import 'screens/trip_details_screen.dart';
import 'screens/captain_screen.dart';
import 'screens/home_screen.dart';
import 'screens/my_bookings_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/review_pay_screen.dart';
import 'screens/sign_in_screens.dart';

Page<void> _page(GoRouterState state, Widget child) => MaterialPage<void>(key: state.pageKey, child: child);

const _signInPaths = {'/welcome', '/signup'};

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run redirects whenever the sign-in stage changes.
  final refresh = ValueNotifier(0);
  ref.listen(authProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    refreshListenable: refresh,
    redirect: (context, state) {
      final stage = ref.read(authProvider).stage;
      final path = state.matchedLocation;
      if (path == '/privacy') return null; // linked from the sign-up consent too
      return switch (stage) {
        AuthStage.signedOut => _signInPaths.contains(path) ? null : '/welcome',
        AuthStage.staff => path == '/admin' || path.startsWith('/captain/') ? null : '/admin',
        AuthStage.needsProfile => path == '/register' ? null : '/register',
        AuthStage.ready => (_signInPaths.contains(path) || path == '/register' || path == '/admin') ? '/' : null,
      };
    },
    routes: [
      GoRoute(path: '/welcome', pageBuilder: (context, state) => _page(state, const SignInScreen())),
      GoRoute(path: '/signup', pageBuilder: (context, state) => _page(state, const SignUpScreen())),
      GoRoute(path: '/register', pageBuilder: (context, state) => _page(state, const RegisterScreen())),
      GoRoute(path: '/privacy', pageBuilder: (context, state) => _page(state, const PrivacyScreen())),
      GoRoute(path: '/notifications', pageBuilder: (context, state) => _page(state, const NotificationsScreen())),
      GoRoute(
        path: '/captain/:tripId',
        pageBuilder: (context, state) => _page(state, CaptainScreen(tripId: state.pathParameters['tripId']!)),
      ),
      GoRoute(path: '/admin', pageBuilder: (context, state) => _page(state, const _Admin())),
      GoRoute(
        path: '/done/:orderId',
        pageBuilder: (context, state) => _page(state, BookingDoneScreen(orderId: state.pathParameters['orderId']!)),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                pageBuilder: (context, state) => _page(state, const HomeScreen()),
                routes: [
                  GoRoute(
                    path: 'book',
                    pageBuilder: (context, state) =>
                        _page(state, BookWeekScreen(prefillFromLastWeek: state.uri.queryParameters['repeat'] == '1')),
                  ),
                  GoRoute(
                    path: 'pay/:orderId',
                    pageBuilder: (context, state) =>
                        _page(state, ReviewPayScreen(orderId: state.pathParameters['orderId']!)),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/trips',
                pageBuilder: (context, state) => _page(state, const MyBookingsScreen()),
                routes: [
                  GoRoute(
                    path: ':orderId/:date',
                    pageBuilder: (context, state) => _page(
                      state,
                      TripDetailsScreen(
                        orderId: state.pathParameters['orderId']!,
                        date: DateTime.parse(state.pathParameters['date']!),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/account',
                pageBuilder: (context, state) => _page(state, const AccountScreen()),
                routes: [
                  GoRoute(path: 'complaint', pageBuilder: (context, state) => _page(state, const ComplaintScreen())),
                  GoRoute(
                    path: 'route-request',
                    pageBuilder: (context, state) => _page(state, const RouteRequestScreen()),
                  ),
                  GoRoute(
                    path: 'password',
                    pageBuilder: (context, state) => _page(state, const ChangePasswordScreen()),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class MiaadApp extends ConsumerWidget {
  const MiaadApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'ميعاد',
      debugShowCheckedModeBanner: false,
      // The approved design is light; dark mode comes later.
      theme: miaadTheme(),
      themeMode: ThemeMode.light,
      locale: miaadLocale,
      supportedLocales: const [miaadLocale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// Management's screens load only for staff: on the web, students never download them.
class _Admin extends StatefulWidget {
  const _Admin();

  @override
  State<_Admin> createState() => _AdminState();
}

class _AdminState extends State<_Admin> {
  final _loaded = admin.loadLibrary();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _loaded,
    builder: (context, snap) => snap.connectionState == ConnectionState.done
        ? admin.AdminShell()
        : const Scaffold(body: Center(child: CircularProgressIndicator())),
  );
}

class _Shell extends ConsumerWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The booking reminder opens the week ready to pay, or last week's days ready to book.
    ref.listen(openedPushProvider, (_, next) async {
      if (next.value?.$2 != 'reminder') return;
      await ref.read(ordersProvider.future).catchError((_) => const <WeekOrder>[]);
      if (!context.mounted) return;
      final week = ref.read(weekOrdersProvider);
      final pending = week.where((o) => o.status == OrderStatus.pendingPayment).firstOrNull;
      context.go(pending != null ? '/pay/${pending.id}' : (week.isEmpty ? '/book?repeat=1' : '/'));
    });
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(
            icon: Icon(Icons.directions_bus_outlined),
            selectedIcon: Icon(Icons.directions_bus),
            label: 'رحلاتي',
          ),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'حسابي'),
        ],
      ),
    );
  }
}
