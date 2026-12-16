import 'dart:math';
import 'dart:typed_data';

import 'package:miaad_core/miaad_core.dart';

import 'captain.dart';
import 'models.dart';

/// What the student app needs from the backend. The Supabase implementation
/// calls the RPCs in supabase/migrations; the demo one keeps everything in memory
/// so the UI can be built and tested before the backend project exists.
abstract interface class BookingRepository {
  /// Restore a saved session at app start (no-op for the demo).
  Future<void> restore();

  bool get isSignedIn;

  /// Signed-in phone (E.164): the mobile is the username.
  String? get currentPhone;

  /// The student's profile, or null if they haven't registered yet.
  StudentProfile? get currentProfile;

  /// [phone] as typed; normalised here.
  Future<void> signIn({required String phone, required String password});

  /// Creates the account and the profile in one go, then stays signed in.
  Future<StudentProfile> signUp({
    required String fullName,
    required String phone,
    required String password,
    required String university,
  });

  /// Only for an account whose profile is missing (e.g. the network dropped mid sign-up).
  Future<StudentProfile> registerProfile({required String fullName, required String university});
  Future<void> signOut();

  Future<List<Stop>> stops();
  Future<List<ReturnSlot>> returnSlots();
  Future<num> pricePerDay();
  Future<List<WeekOrder>> orders();
  Future<WeekOrder> createOrder({required DateTime weekStart, required Stop stop, required List<DayChoice> days});

  /// [proof] is the screenshot of the transfer (JPEG), checked by staff.
  Future<WeekOrder> submitPayment({required String orderId, required PaymentMethod method, required Uint8List proof});

  /// Cancel one day before the weekly cutoff. Paid days become a refund due.
  Future<WeekOrder> cancelDay({required String orderId, required DateTime date});

  // Staff only: the database refuses these for anyone not in the staff table.

  /// Orders waiting for payment or for a transfer check, oldest first.
  Future<List<StaffOrder>> staffOrdersAwaitingPayment();

  Future<void> staffConfirmTransfer(String orderId);

  /// The student sees [reason] and is asked to pay again.
  Future<void> staffRejectTransfer(String orderId, String reason);

  /// The transfer screenshot at [path] (from [StaffOrder.transfer]).
  Future<Uint8List> staffProof(String path);

  /// Removes screenshots of weeks that are over; they are only needed while staff check them.
  Future<void> staffPurgeOldProofs();

  /// The student's in-app messages, newest first.
  Future<List<AppNotification>> notifications();
  Future<void> markNotificationsRead();

  /// Fires when a new message arrives for the signed-in student.
  Stream<void> notificationChanges();

  /// Where to send phone notifications for the signed-in student (one per browser).
  Future<void> savePushToken(String token);

  /// [current] is checked first, so an open phone can't change it unnoticed.
  Future<void> changePassword({required String current, required String next});

  // Student → management, from the account page.
  Future<void> submitComplaint(String body);
  Future<void> requestRoute({required String destination, required String area});

  /// Refused with `has_upcoming_bookings` while a booking or payment is open.
  /// The caller signs out afterwards.
  Future<void> deleteAccount();

  /// Staff: complaints and route requests, newest first.
  Future<List<StudentMessage>> staffMessages();
  Future<void> staffCloseComplaint(String id, String resolution);

  /// Managers: [points] become the pickup points, in this order; a null id adds one.
  /// Each point is its own zone, named by position ("المحطة ١" …).
  Future<void> staffSavePickupPoints(List<PickupPoint> points);

  /// Trips today that the signed-in student leads as captain.
  /// Trips the student rides today, earliest first.
  Future<List<TodayTrip>> myTripsToday();

  /// The captain (on the trip day) or staff: the trip and its riders.
  Future<Trip> captainTrip(String tripId);
  Future<void> markAttendance(String tripId, String bookingId, Attendance attendance);

  /// [departed] true: "اتحركنا" (riders get a notification); false: "وصلنا".
  Future<void> tripEvent(String tripId, {required bool departed});
  Future<void> reportTripIssue(String tripId, String kind, String? note);

  /// Staff: builds the day's trips from its paid bookings (safe to repeat), then lists them.
  Future<List<Trip>> staffDayTrips(DateTime date);

  /// Staff: [studentId] must ride the trip; null clears the captain.
  Future<void> staffSetTripCaptain(String tripId, String? studentId);
  Future<List<StudentRow>> staffStudents();

  /// A suspended student can sign in but can't book.
  Future<void> staffSetStudentActive(String studentId, bool active);
}

typedef PickupPoint = ({String? id, String name, String departure, bool isStart});

/// Thrown with the same codes the database raises, so the UI handles both alike.
class RepositoryException implements Exception {
  const RepositoryException(this.code);
  final String code;
  @override
  String toString() => code;
}

class DemoBookingRepository implements BookingRepository {
  DemoBookingRepository({DateTime Function()? clock, StudentProfile? signedInAs})
    : _clock = clock ?? DateTime.now,
      _login = signedInAs?.phone,
      _profile = signedInAs;

  final DateTime Function() _clock;

  /// Every student's orders: the demo stands in for one shared database, so
  /// what a student books is what staff see on the same device.
  final _orders = <WeekOrder>[];
  final _orderOwner = <String, String>{};
  final _accounts = <String, StudentProfile>{
    demoCaptainPhone: const StudentProfile(
      fullName: 'كابتن تجريبي',
      phone: demoCaptainPhone,
      university: 'أكاديمية الشروق',
    ),
  };
  final _passwords = <String, String>{};
  final _transfers = <String, PaymentMethod>{};
  final _proofs = <String, Uint8List>{};
  final _messages = <StudentMessage>[];
  final _notes = <String, List<AppNotification>>{};
  final _random = Random();
  String? _login;
  StudentProfile? _profile;
  final _suspended = <String>{};

  /// Demo: this number signs in as a student who captains today's morning trip.
  static const demoCaptainPhone = '+201000000009';
  late final _trips = _demoTrips();
  final _departedAt = <String, DateTime>{};

  var _stops = const [
    Stop(id: 's1', name: 'شبين القناطر — بجوار المحكمة', zoneName: 'المحطة ١', departure: '08:00', isStart: true),
    Stop(id: 's2', name: 'المرور', zoneName: 'المحطة ٢', departure: '08:05'),
    Stop(id: 's3', name: 'الطبالين', zoneName: 'المحطة ٣', departure: '08:10'),
    Stop(id: 's4', name: 'كفر الشوبك', zoneName: 'المحطة ٤', departure: '08:20'),
  ];

  static const _slots = [
    ReturnSlot(id: 'r1600', label: '٤:٠٠', isMain: true, requiresFullVehicle: false),
    ReturnSlot(id: 'r1430', label: '٢:٣٠', isMain: false, requiresFullVehicle: true),
  ];

  @override
  Future<void> restore() async {}

  @override
  bool get isSignedIn => _login != null;

  @override
  String? get currentPhone => _login;

  @override
  StudentProfile? get currentProfile => _profile;

  /// Demo: a number with an account needs its password; any other number
  /// signs in with any password (so the demo staff numbers just work).
  @override
  Future<void> signIn({required String phone, required String password}) async {
    final normalized = normalizeEgyptianMobile(phone);
    if (normalized == null) throw const RepositoryException('invalid_phone');
    final saved = _passwords[normalized];
    if (saved != null && saved != password) throw const RepositoryException('invalid_credentials');
    _login = normalized;
    _profile = _accounts[normalized];
  }

  @override
  Future<StudentProfile> signUp({
    required String fullName,
    required String phone,
    required String password,
    required String university,
  }) async {
    final normalized = normalizeEgyptianMobile(phone);
    if (normalized == null) throw const RepositoryException('invalid_phone');
    if (password.length < 8) throw const RepositoryException('weak_password');
    if (_passwords.containsKey(normalized)) throw const RepositoryException('user_already_exists');
    _passwords[normalized] = password;
    _login = normalized;
    return registerProfile(fullName: fullName, university: university);
  }

  @override
  Future<StudentProfile> registerProfile({required String fullName, required String university}) async {
    final phone = _login;
    if (phone == null) throw const RepositoryException('not_authenticated');
    if (fullName.trim().length < 3) throw const RepositoryException('name_required');
    if (university.trim().length < 2) throw const RepositoryException('university_required');
    return _profile = _accounts[phone] = StudentProfile(
      fullName: fullName.trim(),
      phone: phone,
      university: university.trim(),
    );
  }

  @override
  Future<void> signOut() async {
    _login = null;
    _profile = null;
  }

  @override
  Future<List<Stop>> stops() async => List.unmodifiable(_stops);

  @override
  Future<List<ReturnSlot>> returnSlots() async => _slots;

  @override
  Future<num> pricePerDay() async => 120;

  @override
  Future<List<WeekOrder>> orders() async =>
      List.unmodifiable(_orders.reversed.where((o) => _orderOwner[o.id] == _login));

  @override
  Future<WeekOrder> createOrder({
    required DateTime weekStart,
    required Stop stop,
    required List<DayChoice> days,
  }) async {
    if (_suspended.contains(_login)) throw const RepositoryException('account_not_active');
    if (days.isEmpty) throw const RepositoryException('no_days_selected');
    final order = WeekOrder(
      id: 'o${_orders.length + 1}',
      weekStart: weekStart,
      referenceCode: 'MI-${_random.nextInt(1000000).toString().padLeft(6, '0')}',
      days: List.unmodifiable(days),
      stop: stop,
      unitPrice: await pricePerDay(),
      status: OrderStatus.pendingPayment,
      payBy: weeklyCutoff(weekStart),
    );
    _orders.add(order);
    _orderOwner[order.id] = _login!;
    return order;
  }

  int _indexOf(String orderId) {
    final i = _orders.indexWhere((o) => o.id == orderId && _orderOwner[o.id] == _login);
    if (i < 0) throw const RepositoryException('order_not_found');
    return i;
  }

  @override
  Future<WeekOrder> submitPayment({
    required String orderId,
    required PaymentMethod method,
    required Uint8List proof,
  }) async {
    if (proof.isEmpty) throw const RepositoryException('proof_required');
    final i = _indexOf(orderId);
    if (_orders[i].status != OrderStatus.pendingPayment) throw const RepositoryException('order_not_awaiting_payment');
    if (!_clock().isBefore(_orders[i].payBy)) throw const RepositoryException('payment_deadline_passed');
    _transfers[orderId] = method;
    _proofs[orderId] = proof;
    return _orders[i] = _orders[i].copyWith(status: OrderStatus.paymentSubmitted);
  }

  @override
  Future<WeekOrder> cancelDay({required String orderId, required DateTime date}) async {
    final i = _indexOf(orderId);
    final order = _orders[i];
    if (!_clock().isBefore(weeklyCutoff(order.weekStart))) throw const RepositoryException('cancellation_closed');
    if (order.status == OrderStatus.paymentSubmitted) throw const RepositoryException('payment_under_review');
    final day = order.days.where((d) => d.date == date).firstOrNull;
    if (day == null) throw const RepositoryException('booking_not_active');

    final remaining = [...order.days]..remove(day);
    final cancelled = [...order.cancelledDays, day];
    final updated = order.status == OrderStatus.paid
        ? order.copyWith(days: remaining, cancelledDays: cancelled, refundDue: order.refundDue + order.unitPrice)
        : order.copyWith(
            days: remaining,
            cancelledDays: cancelled,
            status: remaining.isEmpty ? OrderStatus.cancelled : order.status,
          );
    return _orders[i] = updated;
  }

  // -------------------------------------------------------------------------
  // Staff side of the demo (the database does these with confirm_payment
  // and reject_payment).
  // -------------------------------------------------------------------------

  @override
  Future<List<StaffOrder>> staffOrdersAwaitingPayment() async => [
    for (final o in _orders)
      if (o.status == OrderStatus.pendingPayment || o.status == OrderStatus.paymentSubmitted)
        StaffOrder(
          orderId: o.id,
          referenceCode: o.referenceCode,
          total: o.total,
          days: o.days.length,
          status: o.status,
          studentName: _accounts[_orderOwner[o.id]]?.fullName ?? 'طالب',
          transfer: o.status == OrderStatus.paymentSubmitted
              ? (method: _transfers[o.id]!, ref: '', proofPath: o.id)
              : null,
        ),
  ];

  int _staffIndex(String orderId) {
    final i = _orders.indexWhere((o) => o.id == orderId);
    if (i < 0) throw const RepositoryException('order_not_found');
    return i;
  }

  @override
  Future<void> staffConfirmTransfer(String orderId) async {
    final i = _staffIndex(orderId);
    if (_orders[i].status != OrderStatus.paymentSubmitted) throw const RepositoryException('payment_not_pending');
    _orders[i] = _orders[i].copyWith(status: OrderStatus.paid);
    _notify(_orderOwner[orderId], 'الدفع اتأكد ✅', 'حجزك اتأكد وكرسيك محجوز.');
  }

  @override
  Future<void> staffRejectTransfer(String orderId, String reason) async {
    final i = _staffIndex(orderId);
    if (_orders[i].status != OrderStatus.paymentSubmitted) throw const RepositoryException('payment_not_pending');
    _orders[i] = _orders[i].copyWith(status: OrderStatus.pendingPayment);
    _notify(_orderOwner[orderId], 'صورة التحويل اترفضت', 'السبب: $reason. حوّل وارفع صورة تانية قبل القفل.');
  }

  /// What the database triggers do on Supabase.
  void _notify(String? phone, String title, String body) {
    if (phone == null) return;
    (_notes[phone] ??= []).insert(
      0,
      AppNotification(id: 'n${_random.nextInt(1 << 30)}', title: title, body: body, createdAt: _clock()),
    );
  }

  @override
  Future<List<AppNotification>> notifications() async => List.unmodifiable(_notes[_login] ?? const []);

  @override
  Future<void> markNotificationsRead() async {
    final list = _notes[_login];
    if (list == null) return;
    for (var i = 0; i < list.length; i++) {
      final n = list[i];
      list[i] = AppNotification(id: n.id, title: n.title, body: n.body, createdAt: n.createdAt, read: true);
    }
  }

  @override
  Stream<void> notificationChanges() => const Stream.empty();

  @override
  Future<void> savePushToken(String token) async {}

  @override
  Future<void> changePassword({required String current, required String next}) async {
    final phone = _me().phone;
    if (_passwords[phone] != current) throw const RepositoryException('invalid_credentials');
    if (next.length < 8) throw const RepositoryException('weak_password');
    _passwords[phone] = next;
  }

  @override
  Future<Uint8List> staffProof(String path) async =>
      _proofs[path] ?? (throw const RepositoryException('proof_not_found'));

  @override
  Future<void> staffPurgeOldProofs() async {}

  StudentProfile _me() => _profile ?? (throw const RepositoryException('not_authenticated'));

  void _addMessage({required bool isComplaint, required String text}) => _messages.add(
    StudentMessage(
      id: 'm${_messages.length}',
      isComplaint: isComplaint,
      studentName: _me().fullName,
      phone: _me().phone,
      text: text,
      createdAt: _clock(),
    ),
  );

  @override
  Future<void> submitComplaint(String body) async => _addMessage(isComplaint: true, text: body.trim());

  @override
  Future<void> requestRoute({required String destination, required String area}) async =>
      _addMessage(isComplaint: false, text: '${destination.trim()} — ${area.trim()}');

  @override
  Future<void> deleteAccount() async {
    final phone = _me().phone;
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final open = _orders.any(
      (o) =>
          _orderOwner[o.id] == phone &&
          (o.status == OrderStatus.pendingPayment ||
              o.status == OrderStatus.paymentSubmitted ||
              (o.status == OrderStatus.paid && o.days.any((d) => !d.date.isBefore(today)))),
    );
    if (open) throw const RepositoryException('has_upcoming_bookings');
    _accounts.remove(phone);
    _passwords.remove(phone);
  }

  @override
  Future<List<StudentMessage>> staffMessages() async => _messages.reversed.toList();

  @override
  Future<void> staffCloseComplaint(String id, String resolution) async {
    final i = _messages.indexWhere((m) => m.id == id);
    _messages[i] = _messages[i].close(resolution.trim());
  }

  @override
  Future<void> staffSavePickupPoints(List<PickupPoint> points) async {
    if (points.isEmpty) throw const RepositoryException('stops_required');
    if (!points.any((p) => p.isStart)) throw const RepositoryException('start_point_required');
    for (final p in points) {
      if (p.name.trim().length < 2) throw const RepositoryException('stop_name_required');
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(p.departure)) throw const RepositoryException('invalid_time');
    }
    _stops = [
      for (final (i, p) in points.indexed)
        Stop(
          id: p.id ?? 's${_random.nextInt(1 << 30)}',
          name: p.name.trim(),
          zoneName: 'المحطة ${arabicDigits(i + 1)}',
          departure: p.departure,
          isStart: p.isStart,
        ),
    ];
  }

  List<Trip> _demoTrips() {
    Rider r(String id, String name, String phone, String stop) =>
        Rider(bookingId: 'b-$id', studentId: id, name: name, phone: phone, stop: stop);
    final riders = [
      r('cap', 'كابتن تجريبي', demoCaptainPhone.substring(1), 'شبين القناطر — بجوار المحكمة'),
      r('st1', 'سارة محمود', '201011112222', 'المرور'),
      r('st2', 'عمر خالد', '201033334444', 'الطبالين'),
      r('st3', 'نور حسن', '201055556666', 'كفر الشوبك'),
    ];
    return [
      Trip(
        id: 't-am',
        toCampus: true,
        label: 'شبين القناطر — بجوار المحكمة',
        departs: '08:00',
        phase: TripPhase.planned,
        riders: riders,
        captainId: 'cap',
      ),
      Trip(
        id: 't-pm',
        toCampus: false,
        label: 'رجوع ٤:٠٠ م',
        departs: '16:00',
        phase: TripPhase.planned,
        riders: riders,
      ),
    ];
  }

  int _trip(String id) {
    final i = _trips.indexWhere((t) => t.id == id);
    if (i < 0) throw const RepositoryException('trip_not_found');
    return i;
  }

  @override
  Future<List<TodayTrip>> myTripsToday() async => [
    for (final t in _trips)
      if (t.riders.any((r) => '+${r.phone}' == _login))
        TodayTrip(
          id: t.id,
          toCampus: t.toCampus,
          departs: t.departs,
          phase: t.phase,
          isCaptain: t.riders.any((r) => r.studentId == t.captainId && '+${r.phone}' == _login),
          departedAt: _departedAt[t.id],
          // Demo riders board at the start point, so the vehicle reaches them as it leaves.
          eta: t.toCampus ? _departedAt[t.id] : null,
        ),
  ];

  @override
  Future<Trip> captainTrip(String tripId) async => _trips[_trip(tripId)];

  @override
  Future<void> markAttendance(String tripId, String bookingId, Attendance attendance) async {
    final i = _trip(tripId);
    _trips[i] = _trips[i].copyWith(
      riders: [for (final r in _trips[i].riders) r.bookingId == bookingId ? r.mark(attendance) : r],
    );
  }

  @override
  Future<void> tripEvent(String tripId, {required bool departed}) async {
    final i = _trip(tripId);
    _trips[i] = _trips[i].copyWith(phase: departed ? TripPhase.departed : TripPhase.arrived);
    if (departed) _departedAt[tripId] = _clock();
  }

  @override
  Future<void> reportTripIssue(String tripId, String kind, String? note) async =>
      _addMessage(isComplaint: true, text: '🚐 $kind${note == null || note.isEmpty ? '' : ': $note'}');

  @override
  Future<List<Trip>> staffDayTrips(DateTime date) async => List.unmodifiable(_trips);

  @override
  Future<void> staffSetTripCaptain(String tripId, String? studentId) async {
    final i = _trip(tripId);
    if (studentId != null && !_trips[i].riders.any((r) => r.studentId == studentId)) {
      throw const RepositoryException('captain_not_on_trip');
    }
    _trips[i] = _trips[i].copyWith(captainId: () => studentId);
  }

  @override
  Future<List<StudentRow>> staffStudents() async => [
    for (final a in _accounts.values)
      StudentRow(
        id: a.phone,
        name: a.fullName,
        phone: a.phone.substring(1),
        university: a.university,
        active: !_suspended.contains(a.phone),
        joined: _clock(),
        upcoming: _orders
            .where((o) => _orderOwner[o.id] == a.phone && o.status != OrderStatus.cancelled)
            .fold(0, (n, o) => n + o.days.length),
      ),
  ];

  @override
  Future<void> staffSetStudentActive(String studentId, bool active) async =>
      active ? _suspended.remove(studentId) : _suspended.add(studentId);

  /// Tests only.
  void debugConfirmPayment(String orderId) =>
      _orders[_staffIndex(orderId)] = _orders[_staffIndex(orderId)].copyWith(status: OrderStatus.paid);
}

/// An order as staff see it on the payments page.
class StaffOrder {
  const StaffOrder({
    required this.orderId,
    required this.referenceCode,
    required this.total,
    required this.status,
    required this.studentName,
    this.days = 0,
    this.transfer,
  });

  final String orderId;
  final String referenceCode;
  final num total;

  /// Days still booked, so staff can check the amount against them.
  final int days;
  final OrderStatus status;
  final String studentName;

  /// The transfer waiting for a check, when there is one: its screenshot, or
  /// the code typed before screenshots (older payments).
  final ({PaymentMethod method, String ref, String? proofPath})? transfer;
}

/// A complaint or a route request, as staff see it.
class StudentMessage {
  const StudentMessage({
    required this.id,
    required this.isComplaint,
    required this.studentName,
    required this.phone,
    required this.text,
    required this.createdAt,
    this.resolution,
  });

  final String id;
  final bool isComplaint;
  final String studentName;
  final String phone;
  final String text;
  final DateTime createdAt;

  /// Staff's reply; set once the complaint is closed.
  final String? resolution;

  StudentMessage close(String resolution) => StudentMessage(
    id: id,
    isComplaint: isComplaint,
    studentName: studentName,
    phone: phone,
    text: text,
    createdAt: createdAt,
    resolution: resolution,
  );
}
