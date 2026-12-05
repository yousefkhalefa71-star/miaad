import 'dart:math';

import 'package:miaad_core/miaad_core.dart';

import 'models.dart';

/// What the student app needs from the backend. The Supabase implementation
/// calls the RPCs in supabase/migrations; the demo one keeps everything in memory
/// so the UI can be built and tested before the backend project exists.
abstract interface class BookingRepository {
  /// Restore a saved session at app start (no-op for the demo).
  Future<void> restore();

  /// Whether someone is signed in (by phone or email).
  bool get isSignedIn;

  /// Signed-in phone (E.164), or null (also null when signed in by email).
  String? get currentPhone;

  /// The student's profile, or null if they haven't registered yet.
  StudentProfile? get currentProfile;

  /// [login] is an email or a mobile, as returned by `normalizeLogin`.
  Future<void> sendCode(String login);
  Future<void> verifyCode({required String login, required String code});

  /// [phone] is required when the user signed in by email (it's how staff reach them).
  Future<StudentProfile> registerProfile({required String fullName, required String university, String? phone});
  Future<void> signOut();

  Future<List<Stop>> stops();
  Future<List<ReturnSlot>> returnSlots();
  Future<num> pricePerDay();
  Future<List<WeekOrder>> orders();
  Future<WeekOrder> createOrder({required DateTime weekStart, required Stop stop, required List<DayChoice> days});
  Future<WeekOrder> submitPayment({
    required String orderId,
    required PaymentMethod method,
    required String transactionRef,
  });

  /// Cancel one day before the weekly cutoff. Paid days become a refund due.
  Future<WeekOrder> cancelDay({required String orderId, required DateTime date});

  // Staff only: the database refuses these for anyone not in the staff table.

  /// Orders waiting for cash or for a transfer check, oldest first.
  Future<List<StaffOrder>> staffOrdersAwaitingPayment();

  /// Cash handed over in person; [amount] must equal the order total.
  Future<void> staffRecordCash(String orderId, num amount);
  Future<void> staffConfirmTransfer(String orderId);

  /// The student sees [reason] and is asked to pay again.
  Future<void> staffRejectTransfer(String orderId, String reason);
}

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
  final _accounts = <String, StudentProfile>{};
  final _transfers = <String, ({PaymentMethod method, String ref})>{};
  final _random = Random();
  String? _login;
  StudentProfile? _profile;

  static const _stops = [
    Stop(id: 's1', name: 'الموقف الرئيسي', zoneName: 'منطقة ١', departure: '06:45'),
    Stop(id: 's2', name: 'المدرسة الثانوية', zoneName: 'منطقة ١', departure: '06:45'),
    Stop(id: 's3', name: 'المزلقان', zoneName: 'منطقة ٢', departure: '06:50'),
    Stop(id: 's4', name: 'الكوبري', zoneName: 'منطقة ٣', departure: '07:00'),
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
  String? get currentPhone => _login != null && !_login!.contains('@') ? _login : null;

  @override
  StudentProfile? get currentProfile => _profile;

  @override
  Future<void> sendCode(String login) async {
    if (normalizeLogin(login) == null) throw const RepositoryException('invalid_login');
  }

  /// Demo: any 6-digit code works.
  @override
  Future<void> verifyCode({required String login, required String code}) async {
    final normalized = normalizeLogin(login);
    if (normalized == null) throw const RepositoryException('invalid_login');
    if (!RegExp(r'^\d{6}$').hasMatch(code.trim())) throw const RepositoryException('invalid_code');
    _login = normalized;
    _profile = _accounts[normalized];
  }

  @override
  Future<StudentProfile> registerProfile({required String fullName, required String university, String? phone}) async {
    final login = _login;
    if (login == null) throw const RepositoryException('not_authenticated');
    if (fullName.trim().length < 3) throw const RepositoryException('name_required');
    if (university.trim().length < 2) throw const RepositoryException('university_required');
    final contact = currentPhone ?? normalizeEgyptianMobile(phone ?? '');
    if (contact == null) throw const RepositoryException('phone_required');
    return _profile = _accounts[login] = StudentProfile(
      fullName: fullName.trim(),
      phone: contact,
      university: university.trim(),
    );
  }

  @override
  Future<void> signOut() async {
    _login = null;
    _profile = null;
  }

  @override
  Future<List<Stop>> stops() async => _stops;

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
    required String transactionRef,
  }) async {
    if (transactionRef.trim().length < 4) throw const RepositoryException('transaction_ref_required');
    final i = _indexOf(orderId);
    if (_orders[i].status != OrderStatus.pendingPayment) throw const RepositoryException('order_not_awaiting_payment');
    if (!_clock().isBefore(_orders[i].payBy)) throw const RepositoryException('payment_deadline_passed');
    _transfers[orderId] = (method: method, ref: transactionRef.trim());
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
  // Staff side of the demo (the database does these with confirm_payment,
  // reject_payment and record_cash_payment).
  // -------------------------------------------------------------------------

  @override
  Future<List<StaffOrder>> staffOrdersAwaitingPayment() async => [
    for (final o in _orders)
      if (o.status == OrderStatus.pendingPayment || o.status == OrderStatus.paymentSubmitted)
        StaffOrder(
          orderId: o.id,
          referenceCode: o.referenceCode,
          total: o.total,
          status: o.status,
          studentName: _accounts[_orderOwner[o.id]]?.fullName ?? 'طالب',
          transfer: o.status == OrderStatus.paymentSubmitted ? _transfers[o.id] : null,
        ),
  ];

  int _staffIndex(String orderId) {
    final i = _orders.indexWhere((o) => o.id == orderId);
    if (i < 0) throw const RepositoryException('order_not_found');
    return i;
  }

  @override
  Future<void> staffRecordCash(String orderId, num amount) async {
    final i = _staffIndex(orderId);
    if (_orders[i].status != OrderStatus.pendingPayment) throw const RepositoryException('order_not_awaiting_payment');
    if (amount != _orders[i].total) throw const RepositoryException('amount_mismatch');
    _orders[i] = _orders[i].copyWith(status: OrderStatus.paid);
  }

  @override
  Future<void> staffConfirmTransfer(String orderId) async {
    final i = _staffIndex(orderId);
    if (_orders[i].status != OrderStatus.paymentSubmitted) throw const RepositoryException('payment_not_pending');
    _orders[i] = _orders[i].copyWith(status: OrderStatus.paid);
  }

  @override
  Future<void> staffRejectTransfer(String orderId, String reason) async {
    final i = _staffIndex(orderId);
    if (_orders[i].status != OrderStatus.paymentSubmitted) throw const RepositoryException('payment_not_pending');
    _orders[i] = _orders[i].copyWith(status: OrderStatus.pendingPayment);
  }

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
    this.transfer,
  });

  final String orderId;
  final String referenceCode;
  final num total;
  final OrderStatus status;
  final String studentName;

  /// The transfer waiting for a check, when there is one.
  final ({PaymentMethod method, String ref})? transfer;
}
