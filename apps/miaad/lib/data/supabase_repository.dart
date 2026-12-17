import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:miaad_core/miaad_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin/data/admin_data.dart' show PriceRule, ReturnTime, VehicleRate, VehicleType;
import '../admin/data/money.dart';
import '../admin/data/staff_session.dart' show StaffMember;

import 'captain.dart';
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

  // Filled by app_start when the app opens; the first read uses them, later reads (refresh) ask again.
  List<Stop>? _seedStops;
  List<ReturnSlot>? _seedSlots;
  num? _seedPrice;

  /// Ticks whenever an order, booking, payment or refund changes, so the admin
  /// pages refresh while open. RLS decides which rows each user hears about.
  Stream<int> staffChanges() {
    var n = 0;
    final out = StreamController<int>();
    final channel = _db.channel('admin-changes');
    // One reload per 3 seconds at most: a busy evening sends hundreds of row changes,
    // and each reload reads the whole week.
    Timer? pending;
    for (final table in const ['orders', 'bookings', 'payments', 'refunds']) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => pending ??= Timer(const Duration(seconds: 3), () {
          pending = null;
          if (!out.isClosed) out.add(++n);
        }),
      );
    }
    channel.subscribe();
    out.onCancel = () async {
      pending?.cancel();
      await _db.removeChannel(channel);
    };
    return out.stream;
  }

  /// Set when the signed-in user is in the staff table (role comes from there).
  StaffMember? currentStaff;

  /// Fires when the staff row was read again after the database said "forbidden"
  /// (removed from staff, or a new role), so the admin screens follow at once.
  final staffRoleChanges = StreamController<void>.broadcast();

  GoTrueClient get _auth => _db.auth;

  /// Loads the profile for a session restored from the device.
  @override
  Future<void> restore() async {
    if (_auth.currentUser == null) return;
    await _guard(_loadProfile);
  }

  Future<void> _loadProfile() async {
    final uid = _auth.currentUser?.id;
    if (uid == null) {
      _profile = null;
      currentStaff = null;
      return;
    }
    // One request for what the first screen needs. RLS lets every user read their own staff row only.
    final start = await _db.rpc<Map<String, dynamic>>('app_start');
    final row = start['profile'] as Row?;
    final staff = start['staff'] as Row?;
    _routeId ??= start['route_id'] as String?;
    _seedStops = [for (final r in start['stops'] as List) stopFromRow(r as Row)];
    _seedSlots = [for (final r in start['return_slots'] as List) returnSlotFromRow(r as Row)];
    _seedPrice = start['price'] as num?;
    _profile = row == null ? null : profileFromRow(row);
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

  /// Every row: the server sends at most 1000 per request, so ask page by page.
  /// [page] must give a fresh query with a stable order for the rows [from]..[to].
  static Future<List<Map<String, dynamic>>> _all(
    PostgrestTransformBuilder<List<Map<String, dynamic>>> Function(int from, int to) page,
  ) async {
    const size = 1000;
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final batch = await page(rows.length, rows.length + size - 1);
      rows.addAll(batch);
      if (batch.length < size) return rows;
    }
  }

  /// Turns Postgres / auth errors into the shared error codes.
  Future<T> _guard<T>(Future<T> Function() call) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _guardOnce(call);
      } on _Busy {
        if (attempt == 3) throw const RepositoryException('server_busy');
        // Spread the retries so a crowd of phones doesn't hit the server again in the same second.
        await Future<void>.delayed(Duration(milliseconds: 1000 * attempt + Random().nextInt(1000)));
      }
    }
  }

  Future<T> _guardOnce<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      // No free database connection: the call never ran, so it's safe to try again.
      if (e.code == 'PGRST003') throw const _Busy();
      if (e.message == 'forbidden' && currentStaff != null) {
        await _loadProfile();
        staffRoleChanges.add(null);
      }
      throw RepositoryException(e.message);
    } on StorageException catch (e) {
      throw RepositoryException(e.statusCode == '413' ? 'proof_too_big' : 'upload_failed');
    } on AuthException catch (e) {
      // Sign-in timed out under load: signing in again is harmless.
      if (e.statusCode == '504' || e.code == 'request_timeout') throw const _Busy();
      throw RepositoryException(switch (e.code) {
        'invalid_credentials' => 'invalid_credentials',
        'user_already_exists' || 'email_exists' => 'user_already_exists',
        'weak_password' => 'weak_password',
        'over_request_rate_limit' => 'too_many_requests',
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
    final AuthResponse res;
    try {
      res = await _auth.signUp(email: phoneEmail(normalized), password: password);
    } on AuthException catch (e) {
      if (e.code != 'user_already_exists' && e.code != 'email_exists') rethrow;
      // Under load the gateway can retry a sign-up that already went through: same number and
      // password means it's this student's own account, so carry on. Anyone else gets "already exists".
      try {
        await _auth.signInWithPassword(email: phoneEmail(normalized), password: password);
      } on AuthException {
        throw e;
      }
      return registerProfile(fullName: fullName, university: university);
    }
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
    final seed = _seedStops;
    _seedStops = null;
    if (seed != null) return seed;
    final route = await _route();
    final rows = await _db
        .from('stops')
        .select('id, name, sort_order, zones!inner(name, departure_time, sort_order, route_id, is_active, is_start)')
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
    final seed = _seedSlots;
    _seedSlots = null;
    if (seed != null) return seed;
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
    final seed = _seedPrice;
    _seedPrice = null;
    if (seed != null) return seed;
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
  Future<WeekOrder> submitPayment({required String orderId, required PaymentMethod method, required Uint8List proof}) =>
      _guard(() async {
        // The database checks the file is in this student's folder for this order.
        final path = '${_auth.currentUser!.id}/$orderId/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await _proofs.uploadBinary(path, proof, fileOptions: const FileOptions(contentType: 'image/jpeg'));
        await _db.rpc<dynamic>(
          'submit_payment',
          params: {'p_order': orderId, 'p_method': method.wire, 'p_proof_path': path},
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
    final rows = await _all(
      (from, to) => _db
          .from('orders')
          .select(staffOrderSelect)
          .inFilter('status', ['pending_payment', 'payment_submitted'])
          .order('created_at')
          .order('id')
          .range(from, to),
    );
    return [for (final r in rows) staffOrderFromRow(r)];
  });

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

  StorageFileApi get _proofs => _db.storage.from('payment-proofs');

  @override
  Future<Uint8List> staffProof(String path) => _guard(() => _proofs.download(path));

  @override
  Future<void> staffPurgeOldProofs() => _guard(() async {
    final paths = [for (final p in await _db.rpc<List<dynamic>>('old_payment_proofs')) p as String];
    if (paths.isEmpty) return;
    await _proofs.remove(paths);
    await _db.rpc<dynamic>('clear_purged_proofs');
  });

  @override
  Future<List<AppNotification>> notifications() => _guard(() async {
    final rows = await _db
        .from('notifications')
        .select('id, title, body, created_at, read_at')
        .order('created_at', ascending: false)
        .limit(50);
    return [for (final r in rows) notificationFromRow(r)];
  });

  @override
  Future<void> markNotificationsRead() => _guard(() => _db.rpc<dynamic>('mark_notifications_read'));

  @override
  Stream<void> notificationChanges() {
    final out = StreamController<void>();
    final uid = _auth.currentUser?.id;
    if (uid == null) return out.stream;
    final channel = _db
        .channel('my-notifications')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          // Only this student's rows: without it every insert is checked against every open app.
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'student_id', value: uid),
          callback: (_) => out.add(null),
        )
        .subscribe();
    out.onCancel = () => _db.removeChannel(channel);
    return out.stream;
  }

  @override
  Future<void> savePushToken(String token) =>
      _guard(() => _db.rpc<dynamic>('save_push_token', params: {'p_token': token}));

  @override
  Future<void> changePassword({required String current, required String next}) => _guard(() async {
    final user = _auth.currentUser;
    if (user == null) throw const RepositoryException('not_authenticated');
    // Signing in again proves the old password; Supabase alone would accept any open session.
    final email = user.email;
    if (email != null && email.isNotEmpty) {
      await _auth.signInWithPassword(email: email, password: current);
    } else {
      await _auth.signInWithPassword(phone: user.phone, password: current);
    }
    await _auth.updateUser(UserAttributes(password: next));
  });

  @override
  Future<void> submitComplaint(String body) => _guard(() => _db.from('complaints').insert({'body': body.trim()}));

  @override
  Future<void> requestRoute({required String destination, required String area}) =>
      _guard(() => _db.from('route_requests').insert({'destination': destination.trim(), 'area': area.trim()}));

  @override
  Future<void> deleteAccount() => _guard(() => _db.rpc<dynamic>('delete_my_account'));

  @override
  Future<List<StudentMessage>> staffMessages() => _guard(() async {
    const who = 'profiles(full_name, phone)';
    final complaints = await _all(
      (from, to) => _db.from('complaints').select('id, body, resolution, created_at, $who').order('id').range(from, to),
    );
    final requests = await _all(
      (from, to) =>
          _db.from('route_requests').select('id, destination, area, created_at, $who').order('id').range(from, to),
    );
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
        .update({'status': 'closed', 'resolution': resolution.trim(), 'handled_by': _auth.currentUser!.id})
        .eq('id', id),
  );

  @override
  Future<void> staffSavePickupPoints(List<PickupPoint> points) => _guard(
    () => _db.rpc<dynamic>(
      'save_pickup_points',
      params: {
        'p_points': [
          for (final p in points) {'id': p.id, 'name': p.name.trim(), 'departure': p.departure, 'is_start': p.isStart},
        ],
      },
    ),
  );

  @override
  Future<List<TodayTrip>> myTripsToday() => _guard(() async {
    final rows = await _db.rpc<List<dynamic>>('my_trips_today');
    return [for (final r in rows) todayTripFromJson(r as Map<String, dynamic>)];
  });

  @override
  Future<Trip> captainTrip(String tripId) => _guard(() async {
    final t = await _db.rpc<Map<String, dynamic>>('captain_trip', params: {'p_trip': tripId});
    return tripFromJson(t);
  });

  @override
  Future<void> markAttendance(String tripId, String bookingId, Attendance attendance) => _guard(
    () => _db.rpc<dynamic>(
      'mark_attendance',
      params: {'p_trip': tripId, 'p_booking': bookingId, 'p_attendance': attendance.name},
    ),
  );

  @override
  Future<void> tripEvent(String tripId, {required bool departed}) => _guard(
    () => _db.rpc<dynamic>('trip_event', params: {'p_trip': tripId, 'p_event': departed ? 'departed' : 'arrived'}),
  );

  @override
  Future<void> reportTripIssue(String tripId, String kind, String? note) =>
      _guard(() => _db.rpc<dynamic>('report_trip_issue', params: {'p_trip': tripId, 'p_kind': kind, 'p_note': note}));

  @override
  Future<List<Trip>> staffDayTrips(DateTime date) => _guard(() async {
    await _db.rpc<dynamic>('build_day_trips', params: {'p_date': formatDate(date)});
    final rows = await _db.rpc<List<dynamic>>('day_trips', params: {'p_date': formatDate(date)});
    // One read per trip: a day has a handful of trips.
    return [
      for (final r in rows)
        (await captainTrip(r['trip_id'] as String)).copyWith(captainId: () => r['captain_id'] as String?),
    ];
  });

  @override
  Future<void> staffSetTripCaptain(String tripId, String? studentId) =>
      _guard(() => _db.rpc<dynamic>('set_trip_captain', params: {'p_trip': tripId, 'p_student': studentId}));

  /// Owners only: everyone on staff (the database returns nothing to others).
  Future<List<StaffMember>> staffList() => _guard(() async {
    final rows = await _db.rpc<List<dynamic>>('staff_list');
    return [
      for (final r in rows)
        StaffMember(
          id: r['user_id'] as String,
          name: r['display_name'] as String,
          phone: '+${r['phone']}',
          role: StaffRole.values.byName(r['role'] as String),
        ),
    ];
  });

  // Owners only; the database checks the role and keeps at least one owner.
  Future<void> staffAdd(String phone, String name, StaffRole role) =>
      _guard(() => _db.rpc<void>('staff_add', params: {'p_phone': phone, 'p_name': name, 'p_role': role.name}));
  Future<void> staffSetRole(String userId, StaffRole role) =>
      _guard(() => _db.rpc<void>('staff_set_role', params: {'p_user': userId, 'p_role': role.name}));
  Future<void> staffRemove(String userId) => _guard(() => _db.rpc<void>('staff_remove', params: {'p_user': userId}));

  @override
  Future<List<StudentRow>> staffStudents() => _guard(() async {
    final rows = await _db.rpc<List<dynamic>>('staff_students');
    return [
      for (final r in rows)
        StudentRow(
          id: r['id'] as String,
          name: r['full_name'] as String,
          phone: r['phone'] as String,
          university: r['university'] as String,
          active: r['status'] == 'active',
          joined: DateTime.parse(r['created_at'] as String),
          upcoming: r['upcoming'] as int,
        ),
    ];
  });

  @override
  Future<void> staffSetStudentActive(String studentId, bool active) => _guard(
    () => _db.rpc<dynamic>(
      'set_student_status',
      params: {'p_student': studentId, 'p_status': active ? 'active' : 'suspended'},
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
    final rows = await _all((from, to) {
      var query = _db.from('refunds').select(refundSelect);
      if (weekStart != null) query = query.eq('orders.week_start', formatDate(weekStart));
      return query.order('created_at', ascending: false).order('id').range(from, to);
    });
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
    final names = {
      for (final s in await _db.from('staff').select('user_id, display_name')) s['user_id']: s['display_name'],
    };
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

  Future<List<VehicleType>> staffVehicleTypes() => _guard(() async {
    final rows = await _db.from('vehicle_types').select('kind, name, default_seats').order('default_seats');
    return [
      for (final r in rows) (kind: r['kind'] as String, name: r['name'] as String, seats: r['default_seats'] as int),
    ];
  });

  /// Rate history, newest first (owners only; others get nothing under RLS).
  Future<List<VehicleRate>> staffVehicleRates() => _guard(() async {
    final rows = await _db
        .from('vehicle_type_rates')
        .select('daily_rate, effective_from, vehicle_types(kind, name)')
        .order('effective_from', ascending: false);
    return [
      for (final r in rows)
        (
          kind: r['vehicle_types']['kind'] as String,
          name: r['vehicle_types']['name'] as String,
          dailyRate: r['daily_rate'] as num,
          effectiveFrom: parseDate(r['effective_from'] as String),
        ),
    ];
  });

  /// Owners only. V1 has one operator (مكتب السياحة).
  Future<void> staffAddVehicleRate({required String kind, required num dailyRate, required DateTime effectiveFrom}) =>
      _guard(() async {
        final operator = await _db.from('operators').select('id').order('created_at').limit(1).single();
        final type = await _db.from('vehicle_types').select('id').eq('kind', kind).single();
        await _db.from('vehicle_type_rates').insert({
          'operator_id': operator['id'],
          'vehicle_type_id': type['id'],
          'daily_rate': dailyRate,
          'effective_from': formatDate(effectiveFrom),
        });
      });

  /// Vehicle types with an agreed rate today. The rate is null for non-owners.
  Future<List<({String kind, String name, int seats, num? dailyRate})>> staffVehicleOptions() => _guard(() async {
    final rows = await _db.rpc<List<dynamic>>('fleet_vehicle_options');
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (
          kind: r['kind'] as String,
          name: r['name'] as String,
          seats: r['seats'] as int,
          dailyRate: r['daily_rate'] as num?,
        ),
    ];
  });

  /// Vehicles management set for each day of the week of [weekStart].
  Future<Map<DateTime, List<FleetRow>>> staffDayFleet(DateTime weekStart) => _guard(() async {
    final days = operatingDays(weekStart);
    final rows = await _db
        .from('day_fleet')
        .select('service_date, start_zone_id, vehicles, vehicle_types(kind), return_slots(is_main)')
        .eq('route_id', await _route())
        .gte('service_date', formatDate(days.first))
        .lte('service_date', formatDate(days.last));
    final out = <DateTime, List<FleetRow>>{};
    for (final r in rows) {
      final slot = r['return_slots'] as Map?;
      (out[parseDate(r['service_date'] as String)] ??= []).add((
        startZoneId: r['start_zone_id'] as String?,
        returnTime: slot == null ? null : (slot['is_main'] == true ? ReturnTime.main : ReturnTime.early),
        kind: r['vehicle_types']['kind'] as String,
        vehicles: r['vehicles'] as int,
      ));
    }
    return out;
  });

  /// Replaces [day]'s plan (managers and owners).
  Future<void> staffSaveDayFleet(DateTime day, List<FleetRow> rows) => _guard(() async {
    final slots = await returnSlots();
    String? slotId(ReturnTime? t) => t == null ? null : slots.firstWhere((s) => s.isMain == (t == ReturnTime.main)).id;
    await _db.rpc<dynamic>(
      'save_day_fleet',
      params: {
        'p_date': formatDate(day),
        'p_rows': [
          for (final r in rows)
            {
              'start_zone_id': r.startZoneId,
              'return_slot_id': slotId(r.returnTime),
              'kind': r.kind,
              'vehicles': r.vehicles,
            },
        ],
      },
    );
  });

  /// Moves one student's day to another return time (managers and owners).
  Future<void> staffSetReturnSlot(String bookingId, String slotId) =>
      _guard(() => _db.rpc<dynamic>('staff_set_return_slot', params: {'p_booking': bookingId, 'p_slot': slotId}));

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

    final bookingRows = await _all(
      (from, to) => _db
          .from('bookings')
          .select(weekBookingSelect)
          .eq('route_id', route)
          .eq('status', 'active')
          .eq('orders.status', 'paid')
          .gte('service_date', formatDate(days.first))
          .lte('service_date', formatDate(days.last))
          .order('id')
          .range(from, to),
    );
    final bookings = [for (final r in bookingRows) adminBookingFromRow(r, zones)];
    // A zone switched off after students booked it still needs vehicles.
    for (final b in bookings) {
      if (!zones.any((z) => z.name == b.zone.name)) zones.add(b.zone);
    }

    final paymentRows = await _all(
      (from, to) => _db
          .from('payments')
          .select('id, method, amount, orders!inner(week_start, route_id)')
          .eq('status', 'confirmed')
          .eq('orders.week_start', formatDate(weekStart))
          .eq('orders.route_id', route)
          .order('id')
          .range(from, to),
    );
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

class _Busy implements Exception {
  const _Busy();
}
