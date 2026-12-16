import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';

final studentMessagesProvider = FutureProvider<List<StudentMessage>>(
  (ref) => ref.watch(repositoryProvider).staffMessages(),
);

/// Complaints and route requests students send from their account page.
class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  Future<void> _close(BuildContext context, WidgetRef ref, StudentMessage m) async {
    var reply = '';
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تقفل الشكوى؟'),
        content: TextField(
          key: const Key('resolution'),
          onChanged: (v) => reply = v,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'اتحلّت إزاي؟'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
          FilledButton(
            key: const Key('close-complaint'),
            onPressed: () => Navigator.pop(context, reply.trim()),
            child: const Text('اقفل الشكوى'),
          ),
        ],
      ),
    );
    if (text == null || text.isEmpty) return;
    try {
      await ref.read(repositoryProvider).staffCloseComplaint(m.id, text);
      ref.invalidate(studentMessagesProvider);
    } on RepositoryException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('رسائل الطلاب'),
      actions: [
        IconButton(
          tooltip: 'حدّث',
          onPressed: () => ref.invalidate(studentMessagesProvider),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: switch (ref.watch(studentMessagesProvider)) {
      AsyncData(value: final list) when list.isEmpty => const Center(
        child: Text('مفيش رسائل لسه. الشكاوى وطلبات الخطوط الجديدة هتظهر هنا.'),
      ),
      AsyncData(value: final list) => ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final m = list[i];
          final open = m.isComplaint && m.resolution == null;
          return Card(
            child: ListTile(
              leading: Icon(m.isComplaint ? Icons.report_outlined : Icons.add_road),
              title: Text(m.text),
              subtitle: Text(
                '${m.isComplaint ? 'شكوى' : 'طلب خط'} · ${m.studentName} · ${displayEgyptianMobile(m.phone)}'
                '${m.resolution == null ? '' : '\nالرد: ${m.resolution}'}',
              ),
              isThreeLine: m.resolution != null,
              trailing: open
                  ? TextButton(onPressed: () => _close(context, ref, m), child: const Text('اقفل الشكوى'))
                  : null,
            ),
          );
        },
      ),
      AsyncError(:final error) => Center(child: Text(messageForRpcError('$error'))),
      _ => const Center(child: CircularProgressIndicator()),
    },
  );
}
