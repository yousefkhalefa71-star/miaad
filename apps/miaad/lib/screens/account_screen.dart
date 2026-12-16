import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/providers.dart';
import 'account_pages.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(authProvider).profile;
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (profile != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: MiaadColors.ink,
                    child: Text(
                      profile.fullName.characters.firstOrNull ?? '؟',
                      style: miaadDisplay.copyWith(color: MiaadColors.amber, fontSize: 26),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(profile.fullName, style: Theme.of(context).textTheme.titleMedium),
                        Text(
                          '${profile.university}\n\u2066${displayEgyptianMobile(profile.phone)}\u2069',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const Divider(),
          ListTile(
            key: const Key('whatsapp'),
            leading: const Icon(Icons.chat_outlined),
            title: const Text('كلّم الإدارة على واتساب'),
            onTap: () => openSupportWhatsapp(context, ref),
          ),
          ListTile(
            key: const Key('complaint'),
            leading: const Icon(Icons.report_outlined),
            title: const Text('قدّم شكوى'),
            onTap: () => context.push('/account/complaint'),
          ),
          ListTile(
            key: const Key('route-request'),
            leading: const Icon(Icons.add_road),
            title: const Text('عاوز خط لجامعتي'),
            onTap: () => context.push('/account/route-request'),
          ),
          ListTile(
            key: const Key('change-password'),
            leading: const Icon(Icons.lock_outline),
            title: const Text('غيّر الباسورد'),
            onTap: () => context.push('/account/password'),
          ),
          if (kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            ListTile(
              key: const Key('download-android'),
              leading: const Icon(Icons.android),
              title: const Text('نزّل تطبيق ميعاد للأندرويد'),
              onTap: () => launchUrl(Uri.parse(AppConfig.apkUrl)),
            ),
          ListTile(
            key: const Key('privacy'),
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('سياسة الخصوصية'),
            onTap: () => context.push('/privacy'),
          ),
          ListTile(
            key: const Key('delete-account'),
            leading: const Icon(Icons.delete_outline, color: MiaadColors.cancelled),
            title: const Text('امسح حسابي', style: TextStyle(color: MiaadColors.cancelled)),
            onTap: () => confirmDeleteAccount(context, ref),
          ),
          ListTile(
            key: const Key('sign-out'),
            leading: const Icon(Icons.logout),
            title: const Text('اخرج من الحساب'),
            onTap: () => ref.read(authProvider.notifier).signOut(),
          ),
        ],
      ),
    );
  }
}
