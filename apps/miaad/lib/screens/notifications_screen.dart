import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../widgets/ui.dart';

/// The student's messages from management: payment confirmed, the Thursday reminder…
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Opening the page counts as reading them; the list keeps the dots until it reloads.
    ref.read(repositoryProvider).markNotificationsRead().then((_) {
      if (mounted) ref.invalidate(notificationsProvider);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات')),
      body: switch (ref.watch(notificationsProvider)) {
        AsyncData(value: final list) when list.isEmpty => const Center(
          child: Text('مفيش إشعارات لسه', style: TextStyle(color: MiaadColors.muted)),
        ),
        AsyncData(value: final list) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final n = list[i];
            return Panel(
              color: n.read ? null : MiaadColors.infoBg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(n.title, style: text.titleSmall)),
                      Text(
                        '${arabicDayMonth(n.createdAt)} · ${arabicClock('${n.createdAt.hour.toString().padLeft(2, '0')}:${n.createdAt.minute.toString().padLeft(2, '0')}')}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(n.body),
                ],
              ),
            );
          },
        ),
        AsyncError() => const Center(child: Text('مقدرناش نجيب الإشعارات، جرّب تاني')),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
