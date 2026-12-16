import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../widgets/push_banner.dart';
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
        AsyncData(value: final list) => RefreshIndicator(
          onRefresh: () => ref.refresh(notificationsProvider.future),
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            itemCount: list.length + 1,
            separatorBuilder: (_, i) => i == 0 ? const SizedBox(height: 8) : const Divider(),
            itemBuilder: (_, i) {
              if (i == 0) {
                return Column(
                  children: [
                    const PushBanner(explain: true),
                    if (list.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 48),
                        child: Text(
                          'مفيش إشعارات لسه. هنا هتلاقي تأكيد الدفع وأي تغيير في رحلتك.',
                          style: TextStyle(color: MiaadColors.muted),
                        ),
                      ),
                  ],
                );
              }
              final n = list[i - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!n.read) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(color: MiaadColors.amber, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                        ],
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
        ),
        AsyncError() => const Center(child: Text('مقدرناش نجيب الإشعارات، جرّب تاني')),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
