import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/captain.dart';
import '../../data/providers.dart';
import '../../widgets/ui.dart';
import '../data/staff_session.dart';
import '../widgets/table_card.dart';

final studentsProvider = FutureProvider<List<StudentRow>>((ref) => ref.watch(repositoryProvider).staffStudents());

/// Everyone who signed up, searchable; a suspended student can't book.
class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  var _query = '';

  bool _matches(StudentRow s) {
    final q = _query.trim();
    if (q.isEmpty) return true;
    final digits = normalizeEgyptianMobile(q)?.substring(1) ?? q;
    return s.name.contains(q) || s.university.contains(q) || s.phone.contains(digits);
  }

  Future<void> _toggle(StudentRow s) async {
    if (s.active) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('توقف حساب ${s.name}؟'),
          content: const Text('مش هيقدر يحجز أيام جديدة لحد ما ترجّعه. حجوزاته اللي اتعملت بتفضل زي ما هي.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
            FilledButton(
              key: const Key('confirm-suspend'),
              style: FilledButton.styleFrom(backgroundColor: MiaadColors.cancelled, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('وقّف الحساب'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await ref.read(repositoryProvider).staffSetStudentActive(s.id, !s.active);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    }
    ref.invalidate(studentsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final canSuspend = can(ref.watch(currentStaffProvider)?.role ?? StaffRole.assistant, Permission.suspendStudents);
    final all = ref.watch(studentsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('الطلاب${all.value == null ? '' : ' — ${arabicDigits(all.value!.length)}'}'),
        actions: [
          IconButton(
            tooltip: 'حدّث',
            onPressed: () => ref.invalidate(studentsProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('student-search'),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'دوّر بالاسم أو الموبايل أو الجامعة',
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 12),
          switch (all) {
            AsyncData(:final value) when value.isEmpty => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('لسه محدش سجّل.')),
            ),
            AsyncData(:final value) => TableCard(
              columns: const ['الاسم', 'الموبايل', 'الجامعة', 'أيام جاية', 'الحالة'],
              flex: const [2, 1.4, 1.6, 0.8, 1.4],
              rows: [
                for (final s in value.where(_matches))
                  [
                    Text(s.name),
                    Text(displayEgyptianMobile(s.phone)),
                    Text(s.university),
                    Text(arabicDigits(s.upcoming)),
                    Row(
                      children: [
                        StatusText(
                          label: s.active ? 'نشط' : 'موقوف',
                          color: s.active ? MiaadColors.paid : MiaadColors.cancelled,
                        ),
                        if (canSuspend) ...[
                          const Spacer(),
                          TextButton(
                            key: Key('toggle-${s.id}'),
                            style: TextButton.styleFrom(
                              foregroundColor: s.active ? MiaadColors.cancelled : MiaadColors.ink,
                            ),
                            onPressed: () => _toggle(s),
                            child: Text(s.active ? 'وقّف' : 'رجّعه'),
                          ),
                        ],
                      ],
                    ),
                  ],
              ],
            ),
            AsyncError(:final error) => Text(messageForRpcError('$error')),
            _ => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        ],
      ),
    );
  }
}
