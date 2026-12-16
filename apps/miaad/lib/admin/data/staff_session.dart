import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart' show repositoryProvider;
import '../../data/repository.dart' show RepositoryException;
import '../../data/supabase_repository.dart';

/// Who works for Miaad and in which role. In production this is the `staff`
/// table, written only by owners through RPCs; here it is demo data in memory.
class StaffMember {
  const StaffMember({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    this.active = true,
  });

  final String id;
  final String name;

  /// E.164, e.g. +201000000001.
  final String phone;
  final StaffRole role;
  final bool active;

  StaffMember copyWith({StaffRole? role, bool? active}) =>
      StaffMember(id: id, name: name, phone: phone, role: role ?? this.role, active: active ?? this.active);
}

class StaffRuleError implements Exception {
  const StaffRuleError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Demo accounts (any 6-digit code signs in).
const demoStaff = [
  StaffMember(id: 'u1', name: 'المؤسس', phone: '+201000000001', role: StaffRole.owner),
  StaffMember(id: 'u2', name: 'شريك التشغيل', phone: '+201000000002', role: StaffRole.owner),
  StaffMember(id: 'u3', name: 'مدير تشغيل (تجريبي)', phone: '+201000000003', role: StaffRole.manager),
  StaffMember(id: 'u4', name: 'مساعد (تجريبي)', phone: '+201000000004', role: StaffRole.assistant),
];

class StaffDirectoryNotifier extends Notifier<List<StaffMember>> {
  /// With Supabase it starts with the signed-in member (from the `staff` table),
  /// and an owner then loads everyone. The demo list is never used there, so a
  /// real phone that matches a demo number gets no admin access.
  @override
  List<StaffMember> build() => switch (ref.watch(repositoryProvider)) {
    final SupabaseBookingRepository r => () {
      if (r.currentStaff?.role == StaffRole.owner) Future(_reload);
      return [?r.currentStaff];
    }(),
    _ => demoStaff,
  };

  SupabaseBookingRepository? get _live => switch (ref.read(repositoryProvider)) {
    final SupabaseBookingRepository r => r,
    _ => null,
  };

  Future<void> _reload() async {
    final list = await _live?.staffList().catchError((_) => const <StaffMember>[]);
    if (list != null && list.isNotEmpty) state = list;
  }

  /// Runs an owner change in the database, then reloads the list.
  Future<void> _remote(Future<void> Function(SupabaseBookingRepository r) change) async {
    try {
      await change(_live!);
    } on RepositoryException catch (e) {
      throw StaffRuleError(switch (e.code) {
        'forbidden' => 'إدارة الموظفين للمالك بس.',
        'last_owner' => 'لازم يفضل مالك واحد على الأقل.',
        'cannot_remove_self' => 'ما تقدرش توقف حسابك انت.',
        'no_account' => 'الرقم ده مالوش حساب في ميعاد. خليه يعمل حساب من الأبلكيشن بنفس الرقم، وبعدين ضيفه.',
        'already_staff' => 'الرقم ده مسجّل كموظف بالفعل.',
        'invalid_name' => 'اكتب اسم الموظف.',
        _ => 'حصلت مشكلة، جرّب تاني.',
      });
    }
    await _reload();
  }

  /// The signed-in member, looked up in this directory's own state (reading
  /// [currentStaffProvider] here would be a circular dependency).
  StaffMember? get _me {
    final id = ref.read(staffSessionProvider);
    return state.where((m) => m.id == id && m.active).firstOrNull;
  }

  void _requireOwner() {
    final me = _me;
    if (me == null || !can(me.role, Permission.manageStaff)) {
      throw const StaffRuleError('إدارة الموظفين للمالك بس.');
    }
  }

  int get _activeOwners => state.where((m) => m.active && m.role == StaffRole.owner).length;

  int _index(String id) {
    final i = state.indexWhere((m) => m.id == id);
    if (i < 0) throw const StaffRuleError('الموظف مش موجود.');
    return i;
  }

  Future<void> add({required String name, required String phone, required StaffRole role}) async {
    _requireOwner();
    final normalized = normalizeEgyptianMobile(phone);
    if (name.trim().length < 3) throw const StaffRuleError('اكتب اسم الموظف.');
    if (normalized == null) throw const StaffRuleError('رقم الموبايل مش صحيح.');
    if (state.any((m) => m.phone == normalized)) throw const StaffRuleError('الرقم ده مسجّل كموظف بالفعل.');
    if (_live != null) return _remote((r) => r.staffAdd(normalized, name.trim(), role));
    state = [...state, StaffMember(id: 'u${state.length + 1}', name: name.trim(), phone: normalized, role: role)];
  }

  Future<void> setRole(String id, StaffRole role) async {
    _requireOwner();
    final i = _index(id);
    final m = state[i];
    if (m.role == StaffRole.owner && role != StaffRole.owner && m.active && _activeOwners == 1) {
      throw const StaffRuleError('لازم يفضل مالك واحد على الأقل.');
    }
    if (_live != null) return _remote((r) => r.staffSetRole(id, role));
    state = [...state]..[i] = m.copyWith(role: role);
  }

  /// Live, turning someone off removes them from staff (their account stays a normal one).
  Future<void> setActive(String id, bool active) async {
    _requireOwner();
    final i = _index(id);
    final m = state[i];
    if (!active && m.id == _me?.id) {
      throw const StaffRuleError('ما تقدرش توقف حسابك انت.');
    }
    if (!active && m.role == StaffRole.owner && m.active && _activeOwners == 1) {
      throw const StaffRuleError('لازم يفضل مالك واحد على الأقل.');
    }
    if (_live != null) return active ? null : _remote((r) => r.staffRemove(id));
    state = [...state]..[i] = m.copyWith(active: active);
  }
}

final staffDirectoryProvider = NotifierProvider<StaffDirectoryNotifier, List<StaffMember>>(StaffDirectoryNotifier.new);

/// The signed-in staff member's id. The role is never stored here: it is
/// always read from the directory, so a role change or suspension applies at once.
class StaffSessionNotifier extends Notifier<String?> {
  @override
  String? build() => switch (ref.watch(repositoryProvider)) {
    final SupabaseBookingRepository r => () {
      final changes = r.staffRoleChanges.stream.listen((_) {
        ref.invalidate(staffDirectoryProvider);
        ref.invalidateSelf();
      });
      ref.onDispose(changes.cancel);
      return r.currentStaff?.id;
    }(),
    _ => null,
  };

  /// Called after the phone code is verified (one sign-in for the whole app).
  /// Returns true when [phone] belongs to an active staff member.
  bool signInIfStaff(String phone) {
    if (ref.read(repositoryProvider) case final SupabaseBookingRepository r) {
      // The repository already read the staff row while verifying the code.
      ref.invalidate(staffDirectoryProvider);
      state = r.currentStaff?.id;
      return state != null;
    }
    final normalized = normalizeEgyptianMobile(phone);
    final member = ref.read(staffDirectoryProvider).where((m) => m.phone == normalized && m.active).firstOrNull;
    state = member?.id;
    return member != null;
  }

  void signOut() {
    state = null;
    ref.invalidate(staffDirectoryProvider);
  }

  /// Tests only.
  void debugSignInAs(StaffRole role) =>
      state = ref.read(staffDirectoryProvider).firstWhere((m) => m.role == role && m.active).id;
}

final staffSessionProvider = NotifierProvider<StaffSessionNotifier, String?>(StaffSessionNotifier.new);

/// The signed-in, still-active staff member, or null.
final currentStaffProvider = Provider<StaffMember?>((ref) {
  final id = ref.watch(staffSessionProvider);
  if (id == null) return null;
  return ref.watch(staffDirectoryProvider).where((m) => m.id == id && m.active).firstOrNull;
});

/// Convenience: does the signed-in member have [permission]?
final canProvider = Provider.family<bool, Permission>((ref, permission) {
  final me = ref.watch(currentStaffProvider);
  return me != null && can(me.role, permission);
});
