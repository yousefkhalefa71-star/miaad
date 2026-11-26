import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authProvider).profile;
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (profile != null)
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(profile.fullName),
                subtitle: Text('${profile.university}\n${displayEgyptianMobile(profile.phone)}'),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 16),
          const ListTile(leading: Icon(Icons.chat_outlined), title: Text('كلّم الإدارة على واتساب')),
          const ListTile(leading: Icon(Icons.report_outlined), title: Text('قدّم شكوى')),
          const ListTile(leading: Icon(Icons.add_road), title: Text('عاوز خط لجامعتي')),
          const ListTile(leading: Icon(Icons.privacy_tip_outlined), title: Text('سياسة الخصوصية')),
          const ListTile(leading: Icon(Icons.delete_outline), title: Text('حذف الحساب')),
          ListTile(
            key: const Key('sign-out'),
            leading: const Icon(Icons.logout),
            title: const Text('تسجيل الخروج'),
            onTap: () => ref.read(authProvider.notifier).signOut(),
          ),
        ],
      ),
    );
  }
}
