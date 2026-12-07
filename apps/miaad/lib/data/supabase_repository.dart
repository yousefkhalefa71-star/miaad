import 'package:miaad_core/miaad_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin/data/admin_data.dart' show PriceRule;
import '../admin/data/money.dart';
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
        'invalid_credentials' => 'invalid_credentials',
        'user_already_exists' || 'email_exists' => 'user_already_exists',
        'weak_password' => 'weak_password',
        _ => e.message,
      });
    }
  }

  @override
  bool get isSignedIn => _auth.currentUser != null;

  @override
  String? get currentPhone {
    final user = _auth.currentUser;
    final phone = user?.phone;
    return phone == null || phone.isEmpty ? phoneFromEmail(user?.email) : e164(phone);
  }

  @override
  StudentProfile? get currentProfile => _profile;

  @override
  Future<void> signIn({required String phone, required String password}) => _guard(() async {
    final normalized = normalizeEgyptianMobile(phone);
    if (normalized == null) throw const RepositoryException('invalid_phone');
    await _auth.signInWithPassword(email: phoneEmail(normalized), password: password);
    await _loadProfile();
  });

  @override
  Future<StudentProfile> signUp({
    required String fullName,
    required String phone,
    required String password,
    required String university,
  }) => _guard(() async {
    final normalized = normalizeEgyptianMobile(phone);
    if (normalized == null) throw const RepositoryException('invalid_phone');
    final res = await _auth.signUp(email: phoneEmail(normalized), password: password);
    // No session means Supabase still wants the (internal, unreachable) email confirmed.
    if (res.session == null) throw const RepositoryException('email_confirm_on');
    return registerProfile(fullName: fullName, university: university);
  });

  /// The database takes the phone from the account itself, never from the app.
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
    final row = await _db.from('payments').select('id').eq('order_id', orderId).eq('status', 'submitted').maybeSingle();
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

  @override
  Future<void> submitComplaint(String body) =>
      _guard(() => _db.from('complaints').insert({'body': body.trim()}));

  @override
  Future<void> requestRoute({required String destination, required String area}) =>
      _guard(() => _db.from('route_requests').insert({'destination': destination.trim(), 'area': area.trim()}));

  @override
  Future<void> deleteAccount() => _guard(() => _db.rpc<dynamic>('delete_my_account'));

  @override
  Future<List<StudentMessage>> staffMessages() => _guard(() async {
    const who = 'profiles(full_name, phone)';
    final complaints = await _db.from('complaints').select('id, body, resolution, created_at, $who');
    final requests = await _db.from('route_requests').select('id, destination, area, created_at, $who');
    StudentMessage msg(Map<String, dynamic> r, {required bool complaint, required String text}) => StudentMessage(
      id: r['id'] as String,
      isComplaint: complaint,
      studentName: r['profiles']['full_name'] as String,
      phone: r['profiles']['phone'] as String,
      text: text,
      createdAt: DateTime.parse(r['created_at'] as String),
      resolution: r['resolution'] as String?,
    );
    return [
      for (final r in complaints) msg(r, complaint: true, text: r['body'] as String),
      for (final r in requests) msg(r, complaint: false, text: '${r['destination']} — ${r['area']}'),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  });

  @override
  Future<void> staffCloseComplaint(String id, String resolution) => _guard(
    () => _db
        .from('complaints')
        .update({
          'status': 'closed',
          'resolution': resolution.trim(),
          'handled_by': _auth.currentUser!.id,
        })
        .eq('id', id),
  );

  @override
  Future<void> staffSavePickupPoints(List<PickupPoint> points) => _guard(
    () => _db.rpc<dynamic>(
      'save_pickup_points',
      params: {
        'p_points': [for (final p in points) {'id': p.id, 'name': p.name.trim(), 'departure': p.departure}],
      },
    ),
  );

  // -------------------------------------------------------------------------
  // Refunds and the weekly report (admin pages; not part of BookingRepository
  // because the demo keeps these in the admin providers).
  // -------------------------------------------------------------------------

  /// Staff user id → role. Owners read every staff row; others only their own.
  Future<Map<String, StaffRole>> _staffRoles() async {
    final rows = await _db.from('staff').select('user_id, role');
    return {for (final r in rows) r['user_id'] as String: StaffRole.values.byName(r['role'] as String)};
  }

  /// Refunds newest first; only those on orders of [weekStart] when given.
  Future<List<Refund>> staffRefunds({DateTime? weekStart}) => _guard(() async {
    var query = _db.from('refunds').select(refundSelect);
    if (weekStart != null) query = query.eq('orders.week_start', formatDate(weekStart));
    final rows = await query.order('created_at', ascending: false);
    final roles = await _staffRoles();
    return [for (final r in rows) refundFromRow(r, roles: roles)];
  });

  Future<void> staffMarkRefundPaid(String refundId) =>
      _guard(() => _db.rpc<dynamic>('mark_refund_paid', params: {'p_refund': refundId}));

  Future<void> staffApproveRefund(String refundId) =>
      _guard(() => _db.rpc<dynamic>('approve_refund', params: {'p_refund': refundId}));

  Future<void> staffRejectRefund(String refundId) =>
      _guard(() => _db.rpc<dynamic>('reject_refund', params: {'p_refund': refundId}));

  /// An exception refund on the order with [referenceCode] (whole order, no single day).
  Future<void> staffRequestExceptionRefund({
    required String referenceCode,
    required num amount,
    required String reason,
  }) => _guard(() async {
    final order = await _db.from('orders').select('id').eq('reference_code', referenceCode).maybeSingle();
    if (order == null) throw const RepositoryException('order_not_found');
    await _db.rpc<dynamic>(
      'request_exception_refund',
      params: {'p_order': order['id'], 'p_booking': null, 'p_amount': amount, 'p_reason': reason},
    );
  });

  /// Price history for the route, oldest first. Owners see who added each price.
  Future<List<PriceRule>> staffPriceRules() => _guard(() async {
    final rows = await _db
        .from('price_rules')
        .select('price_per_day, late_surcharge, effective_from, note, created_at, created_by')
        .eq('route_id', await _route())
        .order('effective_from');
    final names = {for (final s in await _db.from('staff').select('user_id, display_name')) s['user_id']: s['display_name']};
    return [
      for (final r in rows)
        PriceRule(
          pricePerDay: r['price_per_day'] as num,
          lateSurcharge: r['late_surcharge'] as num,
          effectiveFrom: DateTime.parse(r['effective_from'] as String).toLocal(),
          createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
          createdBy: (names[r['created_by']] as String?) ?? 'النظام',
          note: (r['note'] as String?) ?? '',
        ),
    ];
  });

  /// Owners only (the database refuses anyone else).
  Future<void> staffAddPriceRule({
    required num pricePerDay,
    required num lateSurcharge,
    required DateTime effectiveFrom,
    required String note,
  }) => _guard(() async {
    await _db.from('price_rules').insert({
      'route_id': await _route(),
      'price_per_day': pricePerDay,
      'late_surcharge': lateSurcharge,
      'effective_from': effectiveFrom.toUtc().toIso8601String(),
      'note': note.isEmpty ? null : note,
    });
  });

  /// Vehicle types with an agreed rate today. The rate is null for non-owners.
  Future<List<({String kind, String name, int seats, num? dailyRate})>> staffVehicleOptions() => _guard(() async {
    final rows = await _db.rpc<List<dynamic>>('fleet_vehicle_options');
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (kind: r['kind'] as String, name: r['name'] as String, seats: r['seats'] as int, dailyRate: r['daily_rate'] as num?),
    ];
  });

  /// Zones, paid bookings, confirmed payments and refunds for the week of [weekStart].
  Future<LiveWeek> staffWeek(DateTime weekStart) => _guard(() async {
    final route = await _route();
    final days = operatingDays(weekStart);
    final zoneRows = await _db
        .from('zones')
        .select(zoneSelect)
        .eq('route_id', route)
        .eq('is_active', true)
        .order('sort_order');
    final zones = [for (final r in zoneRows) zoneFromRow(r)];

    final bookingRows = await _db
        .from('bookings')
        .select(weekBookingSelect)
        .eq('route_id', route)
        .eq('status', 'active')
        .eq('orders.status', 'paid')
        .gte('service_date', formatDate(days.first))
        .lte('service_date', formatDate(days.last));
    final bookings = [for (final r in bookingRows) adminBookingFromRow(r, zones)];
    // A zone switched off after students booked it still needs vehicles.
    for (final b in bookings) {
      if (!zones.any((z) => z.name == b.zone.name)) zones.add(b.zone);
    }

    final paymentRows = await _db
        .from('payments')
        .select('method, amount, orders!inner(week_start, route_id)')
        .eq('status', 'confirmed')
        .eq('orders.week_start', formatDate(weekStart))
        .eq('orders.route_id', route);
    final collected = <PaymentMethod, num>{};
    for (final p in paymentRows) {
      final method = PaymentMethod.values.firstWhere((m) => m.wire == p['method']);
      collected[method] = (collected[method] ?? 0) + (p['amount'] as num);
    }

    return LiveWeek(
      zones: zones,
      bookings: bookings,
      collectedByMethod: collected,
      refunds: await staffRefunds(weekStart: weekStart),
    );
  });
}
