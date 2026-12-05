import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../admin/data/staff_session.dart';
import '../config.dart';

/// Shared layout: big title, short line, one field, one button.
class _SignInLayout extends StatelessWidget {
  const _SignInLayout({required this.title, required this.subtitle, required this.children});
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            Text(title, style: text.headlineMedium),
            const SizedBox(height: 8),
            Text(subtitle, style: text.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 32),
            ...children,
          ],
        ),
      ),
    );
  }
}

mixin _Busy<T extends StatefulWidget> on State<T> {
  var busy = false;

  Future<void> run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class PhoneScreen extends ConsumerStatefulWidget {
  const PhoneScreen({super.key});

  @override
  ConsumerState<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends ConsumerState<PhoneScreen> with _Busy {
  final _phone = TextEditingController();

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _submit() => run(() async {
    final normalized = normalizeLogin(_phone.text);
    if (normalized == null) throw const FormatException('invalid_login');
    await ref.read(authProvider.notifier).sendCode(normalized);
    if (mounted) context.go(Uri(path: '/code', queryParameters: {'login': normalized}).toString());
  });

  @override
  Widget build(BuildContext context) {
    return _SignInLayout(
      title: 'أهلًا بيك في ميعاد',
      subtitle: 'اكتب إيميلك أو رقم موبايلك وهنبعتلك كود.',
      children: [
        TextField(
          key: const Key('phone'),
          controller: _phone,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            labelText: 'الإيميل أو رقم الموبايل',
            hintText: 'name@gmail.com',
            hintTextDirection: TextDirection.ltr,
          ),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 24),
        FilledButton(key: const Key('send-code'), onPressed: busy ? null : _submit, child: const Text('ابعت الكود')),
        if (!AppConfig.hasSupabase) ...[const SizedBox(height: 24), const _DemoNumbers()],
      ],
    );
  }
}

class CodeScreen extends ConsumerStatefulWidget {
  const CodeScreen({super.key, required this.login});
  final String login;

  @override
  ConsumerState<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends ConsumerState<CodeScreen> with _Busy {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() => run(() => ref.read(authProvider.notifier).verifyCode(widget.login, _code.text));

  @override
  Widget build(BuildContext context) {
    return _SignInLayout(
      title: 'اكتب الكود',
      subtitle: 'بعتناه على ${displayLogin(widget.login)}',
      children: [
        TextField(
          key: const Key('code'),
          controller: _code,
          autofocus: true,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          maxLength: 6,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(letterSpacing: 12),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            counterText: '',
            helperText: ref.watch(repositoryProvider) is DemoBookingRepository
                ? 'في النسخة التجريبية: أي ٦ أرقام'
                : null,
          ),
          onChanged: (v) {
            if (v.length == 6) _submit();
          },
        ),
        const SizedBox(height: 24),
        FilledButton(key: const Key('verify'), onPressed: busy ? null : _submit, child: const Text('تأكيد')),
        TextButton(onPressed: () => context.go('/welcome'), child: const Text('غيّرهم')),
      ],
    );
  }
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> with _Busy {
  final _name = TextEditingController();
  final _university = TextEditingController(text: 'أكاديمية الشروق');
  final _phone = TextEditingController();
  var _consent = false;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _university.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SignInLayout(
      title: 'عرّفنا بيك',
      subtitle: 'الاسم ده هيظهر في كشف الركاب.',
      children: [
        TextField(
          key: const Key('full-name'),
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'الاسم بالكامل'),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('university'),
          controller: _university,
          decoration: const InputDecoration(labelText: 'الجامعة'),
        ),
        // Signed in by email: we still need a number to reach the student on trip day.
        if (ref.watch(repositoryProvider).currentPhone == null) ...[
          const SizedBox(height: 16),
          TextField(
            key: const Key('register-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩+ ]'))],
            decoration: const InputDecoration(
              labelText: 'رقم الموبايل',
              hintText: '010 1234 5678',
              hintTextDirection: TextDirection.ltr,
            ),
          ),
        ],
        const SizedBox(height: 16),
        CheckboxListTile(
          key: const Key('consent'),
          value: _consent,
          onChanged: (v) => setState(() => _consent = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('موافق إن ميعاد يستخدم اسمي ورقمي ونقطة ركوبي لتنظيم الرحلات، حسب سياسة الخصوصية.'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('register'),
          onPressed: busy || !_consent
              ? null
              : () => run(() async {
                  final email = ref.read(repositoryProvider).currentPhone == null;
                  if (email && normalizeEgyptianMobile(_phone.text) == null) {
                    throw const FormatException('invalid_phone');
                  }
                  await ref
                      .read(authProvider.notifier)
                      .register(_name.text, _university.text, phone: email ? _phone.text : null);
                }),
          child: const Text('يلا نبدأ'),
        ),
      ],
    );
  }
}

/// Demo builds only: any number signs in as a student; these open the staff
/// screens. With Supabase, the role comes from the staff table.
class _DemoNumbers extends StatelessWidget {
  const _DemoNumbers();

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: MiaadColors.infoBg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('نسخة تجريبية — أي رقم = طالب، وأي ٦ أرقام كود. أرقام الموظفين:', style: small),
          const SizedBox(height: 4),
          for (final m in demoStaff)
            Text('${m.role.label}: ${displayEgyptianMobile(m.phone)}', style: small, textDirection: TextDirection.rtl),
        ],
      ),
    );
  }
}
