import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/staff_session.dart';
import '../widgets/table_card.dart';

/// Owner only: who works here and in which role.
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  Future<void> _guard(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } on StaffRuleError catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffDirectoryProvider);
    final me = ref.watch(currentStaffProvider);
    final directory = ref.read(staffDirectoryProvider.notifier);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('الموظفين والأدوار')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        key: const Key('add-staff'),
        onPressed: () => showDialog<void>(context: context, builder: (_) => const _AddStaffDialog()),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('ضيف موظف'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
        children: [
          TableCard(
            columns: const ['الاسم', 'الموبايل', 'الدور', 'الحالة'],
            flex: const [1.4, 1.2, 1.3, 1],
            rows: [
              for (final m in staff)
                [
                  Text(m.id == me?.id ? '${m.name} (انت)' : m.name),
                  Text(displayEgyptianMobile(m.phone), textDirection: TextDirection.ltr),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DropdownButton<StaffRole>(
                      key: Key('role-${m.id}'),
                      value: m.role,
                      underline: const SizedBox.shrink(),
                      items: [for (final r in StaffRole.values) DropdownMenuItem(value: r, child: Text(r.label))],
                      onChanged: !m.active
                          ? null
                          : (r) {
                              if (r != null && r != m.role) _guard(context, () => directory.setRole(m.id, r));
                            },
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Switch(
                      key: Key('active-${m.id}'),
                      value: m.active,
                      onChanged: (v) async {
                        if (!v &&
                            await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: Text('توقف ${m.name}؟'),
                                    content: const Text('مش هيقدر يدخل الإدارة تاني، وحسابه يفضل حساب عادي.'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(context, false),
                                        child: const Text('رجوع'),
                                      ),
                                      FilledButton(
                                        key: const Key('confirm-stop-staff'),
                                        onPressed: () => Navigator.pop(context, true),
                                        child: const Text('وقّفه'),
                                      ),
                                    ],
                                  ),
                                ) !=
                                true) {
                          return;
                        }
                        if (context.mounted) await _guard(context, () => directory.setActive(m.id, v));
                      },
                    ),
                  ),
                ],
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('مين يقدر يعمل إيه', style: text.titleMedium),
                  const SizedBox(height: 8),
                  Text('${StaffRole.owner.label}: كل حاجة، بما فيها الفلوس والأسعار والموظفين.'),
                  Text('${StaffRole.manager.label}: العربيات والمناطق والمواعيد والكشوف وإيقاف الطلاب — من غير فلوس.'),
                  Text('${StaffRole.assistant.label}: التحويلات والحجوزات والكشوف والاستردادات حسب السياسة.'),
                  const SizedBox(height: 8),
                  Text(
                    'الموظف الجديد لازم يكون عامل حساب في ميعاد بنفس رقم الموبايل. '
                    'لازم يفضل مالك واحد على الأقل، وما تقدرش توقف حسابك انت.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddStaffDialog extends ConsumerStatefulWidget {
  const _AddStaffDialog();

  @override
  ConsumerState<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends ConsumerState<_AddStaffDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  var _role = StaffRole.assistant;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await ref.read(staffDirectoryProvider.notifier).add(name: _name.text, phone: _phone.text, role: _role);
      if (mounted) Navigator.pop(context);
    } on StaffRuleError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('ضيف موظف'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('new-staff-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('new-staff-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩+ ]'))],
              decoration: const InputDecoration(labelText: 'الموبايل'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<StaffRole>(
              segments: [for (final r in StaffRole.values) ButtonSegment(value: r, label: Text(r.label))],
              selected: {_role},
              onSelectionChanged: (v) => setState(() => _role = v.first),
              showSelectedIcon: false,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: MiaadColors.cancelled)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
        FilledButton(key: const Key('save-staff'), onPressed: _save, child: const Text('ضيف')),
      ],
    );
  }
}
