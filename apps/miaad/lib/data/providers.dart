import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:miaad_core/miaad_core.dart';

import '../admin/data/staff_session.dart';
import '../config.dart';
import '../push/push.dart';
import 'models.dart';
import 'repository.dart';

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final repositoryProvider = Provider<BookingRepository>((ref) => DemoBookingRepository(clock: ref.watch(clockProvider)));

// ---------------------------------------------------------------------------
// Sign-in
// ---------------------------------------------------------------------------

/// [staff]: the number is on the staff list, so the app opens the admin
/// screens instead of the student ones.
enum AuthStage { signedOut, staff, needsProfile, ready }

class AuthState {
  const AuthState(this.stage, {this.profile});
  final AuthStage stage;
  final StudentProfile? profile;
}

class AuthNotifier extends Notifier<AuthState> {
  BookingRepository get _repo => ref.read(repositoryProvider);

  AuthState _fromRepo() {
    final repo = ref.read(repositoryProvider);
    if (!repo.isSignedIn) return const AuthState(AuthStage.signedOut);
    if (ref.read(currentStaffProvider) != null) return const AuthState(AuthStage.staff);
    final profile = repo.currentProfile;
    return profile == null ? const AuthState(AuthStage.needsProfile) : AuthState(AuthStage.ready, profile: profile);
  }

  @override
  AuthState build() {
    ref.watch(repositoryProvider);
    // A role change or suspension applies at once.
    ref.watch(currentStaffProvider);
    return _fromRepo();
  }

  Future<void> signIn(String phone, String password) async {
    await _repo.signIn(phone: phone, password: password);
    ref.read(staffSessionProvider.notifier).signInIfStaff(phone);
    state = _fromRepo();
  }

  Future<void> signUp({
    required String fullName,
    required String phone,
    required String password,
    required String university,
  }) async {
    await _repo.signUp(fullName: fullName, phone: phone, password: password, university: university);
    ref.read(staffSessionProvider.notifier).signInIfStaff(phone);
    state = _fromRepo();
  }

  Future<void> register(String fullName, String university) async {
    await _repo.registerProfile(fullName: fullName, university: university);
    state = _fromRepo();
  }

  Future<void> signOut() async {
    await _repo.signOut();
    ref.read(staffSessionProvider.notifier).signOut();
    ref.invalidate(ordersProvider);
    state = _fromRepo();
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

// ---------------------------------------------------------------------------
// Network and price
// ---------------------------------------------------------------------------

final stopsProvider = FutureProvider((ref) => ref.watch(repositoryProvider).stops());
final returnSlotsProvider = FutureProvider((ref) => ref.watch(repositoryProvider).returnSlots());
final priceProvider = FutureProvider((ref) => ref.watch(repositoryProvider).pricePerDay());

// ---------------------------------------------------------------------------
// Orders
// ---------------------------------------------------------------------------

class OrdersNotifier extends AsyncNotifier<List<WeekOrder>> {
  BookingRepository get _repo => ref.read(repositoryProvider);

  @override
  Future<List<WeekOrder>> build() {
    ref.watch(notificationTickProvider); // a confirmed or rejected payment changes the order
    return ref.watch(repositoryProvider).orders();
  }

  Future<T> _mutate<T>(Future<T> Function() action) async {
    final result = await action();
    ref.invalidateSelf();
    return result;
  }

  Future<WeekOrder> create({required DateTime weekStart, required Stop stop, required List<DayChoice> days}) =>
      _mutate(() => _repo.createOrder(weekStart: weekStart, stop: stop, days: days));

  Future<WeekOrder> pay({required String orderId, required PaymentMethod method, required Uint8List proof}) =>
      _mutate(() => _repo.submitPayment(orderId: orderId, method: method, proof: proof));

  Future<WeekOrder> cancelDay({required String orderId, required DateTime date}) =>
      _mutate(() => _repo.cancelDay(orderId: orderId, date: date));
}

final ordersProvider = AsyncNotifierProvider<OrdersNotifier, List<WeekOrder>>(OrdersNotifier.new);

// ---------------------------------------------------------------------------
// In-app messages (the bell)
// ---------------------------------------------------------------------------

/// Ticks when a message arrives while the app is open, and when the student comes back
/// to the app, so the bell and the orders reload. Coming back matters when the live
/// connection is full (the free plan allows about 200 at once) or was dropped.
final notificationTickProvider = StreamProvider<int>((ref) {
  var n = 0;
  final out = StreamController<int>();
  final live = ref.watch(repositoryProvider).notificationChanges().listen((_) => out.add(++n), onError: (_) {});
  final life = AppLifecycleListener(onResume: () => out.add(++n));
  ref.onDispose(() {
    live.cancel();
    life.dispose();
    out.close();
  });
  return out.stream;
});

final notificationsProvider = FutureProvider<List<AppNotification>>((ref) {
  ref.watch(notificationTickProvider);
  final repo = ref.watch(repositoryProvider);
  if (ref.watch(authProvider).stage != AuthStage.ready) return const [];
  return repo.notifications();
});

/// True when the installed Android app is older than the newest release, so the
/// student is offered the download (there is no store to update it).
final newAndroidVersionProvider = FutureProvider<bool>((ref) async {
  if (AppConfig.androidBuild == 0) return false;
  try {
    final req = http.Request('GET', Uri.parse(AppConfig.latestReleasePage))..followRedirects = false;
    final res = await req.send().timeout(const Duration(seconds: 10));
    final tag = res.headers['location']?.split('/').last ?? '';
    return (int.tryParse(tag.replaceFirst('android-', '')) ?? 0) > AppConfig.androidBuild;
  } catch (_) {
    return false;
  }
});

/// The browser's (or Android app's) answer about phone notifications ('granted', 'default', 'denied', 'unsupported').
/// When already allowed, the token for this device is sent again, as Firebase may change it.
final pushStateProvider = FutureProvider<String>((ref) async {
  final signedIn = ref.watch(authProvider).stage == AuthStage.ready;
  final state = await pushState();
  if (state == 'granted' && signedIn) {
    try {
      final token = await refreshPush();
      if (token != null) await ref.read(repositoryProvider).savePushToken(token);
    } catch (_) {
      // No phone notifications this time; the bell inside the app still works.
    }
  }
  return state;
});

final unreadNotificationsProvider = Provider<int>(
  (ref) => (ref.watch(notificationsProvider).value ?? const []).where((n) => !n.read).length,
);

/// The week the student should book now.
final bookableWeekProvider = Provider<DateTime>((ref) => bookableWeek(ref.watch(clockProvider)()));

/// This week's orders that still have a day booked; an order whose days were
/// all cancelled doesn't stop the student booking again.
final weekOrdersProvider = Provider<List<WeekOrder>>((ref) {
  final week = ref.watch(bookableWeekProvider);
  return [
    for (final o in ref.watch(ordersProvider).value ?? const <WeekOrder>[])
      if (o.weekStart == week && o.status != OrderStatus.cancelled && o.days.isNotEmpty) o,
  ];
});

/// Days of this week already booked, which can't be booked twice.
final bookedDaysProvider = Provider<Set<DateTime>>(
  (ref) => {
    for (final o in ref.watch(weekOrdersProvider))
      for (final d in o.days) d.date,
  },
);

/// Most recent order with at least one active day, for "same days as last week".
final lastOrderProvider = Provider<WeekOrder?>((ref) {
  final orders = ref.watch(ordersProvider).value ?? const [];
  return orders.where((o) => o.status != OrderStatus.cancelled && o.days.isNotEmpty).firstOrNull;
});

/// Each tap on a phone notification that opened the app, numbered so the same kind twice still counts.
final openedPushProvider = StreamProvider<(int, String)>((ref) {
  var n = 0;
  return openedPushKinds().map((kind) => (++n, kind));
});
