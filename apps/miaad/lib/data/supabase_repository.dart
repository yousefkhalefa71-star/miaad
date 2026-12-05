import 'package:miaad_core/miaad_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin/data/staff_session.dart' show StaffMember;

import 'models.dart';
import 'repository.dart';
import 'supabase_mapping.dart';

/// Talks to the Supabase project: phone OTP sign-in, table reads under RLS,
/// and every write through the RPCs in supabase/migrations.
class SupabaseBookingRepository implements BookingRepository {
  SupabaseBookingRepository(this._db);

  final SupabaseClient _db;
  StudentProfile? _profile;
  String? _routeId;

  /// Set when the signed-in user is in the staff table (role comes from there).
  StaffMember? currentStaff;

  GoTrueClient get _auth => _db.auth;

  /// Loads the profile for a session restored from the device.
  @override
  Future<void> restore() async {
    if (_auth.currentUser == null) return;
    await _loadProfile();
  }

  Future<void> _loadProfile() async {
    final uid = _auth.currentUser?.id;
    if (uid == null) {
      _profile = null;
      currentStaff = null;
      return;
    }
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    _profile = row == null ? null : profileFromRow(row);
    // RLS lets every user read their own staff row only.
    final staff = await _db.from('staff').select('role, display_name').eq('user_id', uid).maybeSingle();
    currentStaff = staff == null
        ? null
        : StaffMember(
            id: uid,
            name: staff['display_name'] as String,
            phone: currentPhone ?? '',
            role: StaffRole.values.byName(staff['role'] as String),
          );
  }

  /// V1 has one route (Shorouk); pick the active one.
  Future<String> _route() async {
    if (_routeId != null) return _routeId!;
    final row = await _db.from('routes').select('id').eq('is_active', true).order('created_at').limit(1).single();
    return _routeId = row['id'] as String;
  }

  /// Turns Postgres / auth errors into the shared error codes.
  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw RepositoryException(e.message);
    } on AuthException catch (e) {
      throw RepositoryException(switch (e.code) {
        'otp_expired' || 'invalid_credentials' => 'invalid_code',
        _ => e.message,
      });
    }
  }

  @override
  String? get currentPhone {
    final phone = _auth.currentUser?.phone;
    return phone == null || phone.isEmpty ? null : e164(phone);
  }

  @override
  StudentProfile? get currentProfile => _profile;

  @override
  Future<void> sendCode(String phone) => _guard(() async {
    final normalized = normalizeEgyptianMobile(phone);
    if (normalized == null) throw const RepositoryException('invalid_phone');
    await _auth.signInWithOtp(phone: normalized);
  });

  @override
  Future<void> verifyCode({required String phone, required String code}) => _guard(() async {
    await _auth.verifyOTP(phone: phone, token: code.trim(), type: OtpType.sms);
    await _loadProfile();
  });

  @override
  Future<StudentProfile> registerProfile({required String fullName, required String university}) => _guard(() async {
    final row = await _db.rpc<Map<String, dynamic>>(
      'register_profile',
      params: {'p_full_name': fullName, 'p_university': university},
    );
    return _profile = profileFromRow(row);
  });

  @override
  Future<void> signOut() async {
    await _auth.signOut();
    _profile = null;
    currentStaff = null;
  }

  @override
  Future<List<Stop>> stops() => _guard(() async {
    final route = await _route();
    final rows = await _db
        .from('stops')
        .select('id, name, sort_order, zones!inner(name, departure_time, sort_order, route_id, is_active)')
        .eq('is_active', true)
        .eq('zones.route_id', route)
        .eq('zones.is_active', true);
    final list = [for (final r in rows) r];
    list.sort((a, b) {
      final z = ((a['zones'] as Map)['sort_order'] as int).compareTo((b['zones'] as Map)['sort_order'] as int);
      return z != 0 ? z : (a['sort_order'] as int).compareTo(b['sort_order'] as int);
    });
    return [for (final r in list) stopFromRow(r)];
  });

  @override
  Future<List<ReturnSlot>> returnSlots() => _guard(() async {
    final route = await _route();
    final rows = await _db
        .from('return_slots')
        .select('id, departs_at, is_main, requires_full_vehicle')
        .eq('route_id', route)
        .eq('is_active', true)
        .order('is_main', ascending: false)
        .order('departs_at');
    return [for (final r in rows) returnSlotFromRow(r)];
  });

  @override
  Future<num> pricePerDay() => _guard(() async {
    final route = await _route();
    final rows = await _db.rpc<List<dynamic>>('current_price', params: {'p_route': route});
    if (rows.isEmpty) throw const RepositoryException('no_price_configured');
    return (rows.first as Map)['price_per_day'] as num;
  });

  @override
  Future<List<WeekOrder>> orders() => _guard(() async {
    if (_auth.currentUser == null) return const <WeekOrder>[];
    final rows = await _db.from('orders').select(orderSelect).order('created_at', ascending: false).limit(20);
    return [for (final r in rows) orderFromRow(r)];
  });

  Future<WeekOrder> _order(String id) async =>
      orderFromRow(await _db.from('orders').select(orderSelect).eq('id', id).single());

  @override
  Future<WeekOrder> createOrder({required DateTime weekStart, required Stop stop, required List<DayChoice> days}) =>
      _guard(() async {
        final route = await _route();
        final row = await _db.rpc<Map<String, dynamic>>(
          'create_order',
          params: {'p_route': route, 'p_week_start': formatDate(weekStart), 'p_items': orderItems(stop, days)},
        );
        return _order(row['id'] as String);
      });

  @override
  Future<WeekOrder> submitPayment({
    required String orderId,
    required PaymentMethod method,
    required String transactionRef,
  }) => _guard(() async {
    await _db.rpc<dynamic>(
      'submit_payment',
      params: {'p_order': orderId, 'p_method': method.wire, 'p_transaction_ref': transactionRef},
    );
    return _order(orderId);
  });

  @override
  Future<WeekOrder> cancelDay({required String orderId, required DateTime date}) => _guard(() async {
    final booking = await _db
        .from('bookings')
        .select('id')
        .eq('order_id', orderId)
        .eq('service_date', formatDate(date))
        .eq('status', 'active')
        .maybeSingle();
    if (booking == null) throw const RepositoryException('booking_not_active');
    await _db.rpc<dynamic>('cancel_booking', params: {'p_booking': booking['id']});
    return _order(orderId);
  });

  @override
  Future<List<StaffOrder>> staffOrdersAwaitingPayment() => _guard(() async {
    final rows = await _db
        .from('orders')
        .select(staffOrderSelect)
        .inFilter('status', ['pending_payment', 'payment_submitted'])
        .order('created_at');
    return [for (final r in rows) staffOrderFromRow(r)];
  });

  @override
  Future<void> staffRecordCash(String orderId, num amount) =>
      _guard(() => _db.rpc<dynamic>('record_cash_payment', params: {'p_order': orderId, 'p_amount': amount}));

  Future<String> _submittedPayment(String orderId) async {
    final row = await _db
        .from('payments')
        .select('id')
        .eq('order_id', orderId)
        .eq('status', 'submitted')
        .maybeSingle();
    if (row == null) throw const RepositoryException('payment_not_found');
    return row['id'] as String;
  }

  @override
  Future<void> staffConfirmTransfer(String orderId) => _guard(() async {
    await _db.rpc<dynamic>('confirm_payment', params: {'p_payment': await _submittedPayment(orderId)});
  });

  @override
  Future<void> staffRejectTransfer(String orderId, String reason) => _guard(() async {
    await _db.rpc<dynamic>(
      'reject_payment',
      params: {'p_payment': await _submittedPayment(orderId), 'p_reason': reason},
    );
  });
}
