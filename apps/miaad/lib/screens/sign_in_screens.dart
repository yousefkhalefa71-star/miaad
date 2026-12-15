import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../admin/data/staff_session.dart';
import '../config.dart';
import '../data/providers.dart';

/// Navy header with the logo, then a white card holding the form.
class _AuthLayout extends StatelessWidget {
  const _AuthLayout({required this.title, required this.fields, this.footer = const []});
  final String title;
  final List<Widget> fields;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: MiaadColors.background,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            color: MiaadColors.navy,
            padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 40, 24, 72),
            child: Column(
              children: [
                const Icon(Icons.directions_bus_rounded, color: MiaadColors.yellow, size: 52),
                const SizedBox(height: 8),
                Text(
                  'ميعاد',
                  style: text.headlineLarge?.copyWith(color: MiaadColors.yellow, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'مواصلتك للجامعة… في ميعادها',
                  style: text.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: 0.8)),
                ),
              ],
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Transform.translate(
                offset: const Offset(0, -44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        margin: EdgeInsets.zero,
                        elevation: 2,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 20),
                              ...fields,
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...footer,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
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

class _PhoneField extends StatelessWidget {
  const _PhoneField({required this.controller, this.errorText, this.onChanged});
  final TextEditingController controller;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('phone'),
    controller: controller,
    keyboardType: TextInputType.phone,
    textDirection: TextDirection.ltr,
    autofillHints: const [AutofillHints.telephoneNumber],
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩+ ]'))],
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: 'رقم الموبايل',
      hintText: '010 1234 5678',
      hintTextDirection: TextDirection.ltr,
      prefixIcon: const Icon(Icons.phone_iphone),
      errorText: errorText,
    ),
  );
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({required this.controller, this.newPassword = false, this.errorText, this.onSubmitted});
  final TextEditingController controller;
  final bool newPassword;
  final String? errorText;
  final VoidCallback? onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  var _hidden = true;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('password'),
    controller: widget.controller,
    obscureText: _hidden,
    textDirection: TextDirection.ltr,
    autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
    onSubmitted: (_) => widget.onSubmitted?.call(),
    decoration: InputDecoration(
      labelText: 'الباسورد',
      helperText: widget.newPassword ? '٨ حروف أو أرقام على الأقل' : null,
      prefixIcon: const Icon(Icons.lock_outline),
      errorText: widget.errorText,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'إظهار الباسورد' : 'إخفاء الباسورد',
        icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> with _Busy {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  String? _phoneError;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (normalizeEgyptianMobile(_phone.text) == null) {
      setState(() => _phoneError = messageForRpcError('invalid_phone'));
      return;
    }
    run(() => ref.read(authProvider.notifier).signIn(_phone.text, _password.text));
  }

  void _forgot() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('نسيت الباسورد؟'),
      content: Text('كلّم ${AppConfig.cashCollector} وهو يعملّك باسورد جديد تدخل بيه وتغيّره بعدين.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('تمام'))],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: _AuthLayout(
        title: 'أهلًا بيك تاني 👋',
        fields: [
          _PhoneField(controller: _phone, errorText: _phoneError, onChanged: (_) => setState(() => _phoneError = null)),
          const SizedBox(height: 14),
          _PasswordField(controller: _password, onSubmitted: _submit),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(onPressed: _forgot, child: const Text('نسيت الباسورد؟')),
          ),
          const SizedBox(height: 4),
          FilledButton(key: const Key('sign-in'), onPressed: busy ? null : _submit, child: const Text('دخول')),
        ],
        footer: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('أول مرة؟'),
              TextButton(
                key: const Key('go-signup'),
                onPressed: () => context.go('/signup'),
                child: const Text('اعمل حساب', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          if (!AppConfig.hasSupabase) const _DemoNumbers(),
        ],
      ),
    );
  }
}

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> with _Busy {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _university = TextEditingController(text: 'أكاديمية الشروق');
  var _consent = false;
  String? _nameError, _phoneError, _passwordError;

  @override
  void dispose() {
    for (final c in [_name, _phone, _password, _university]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    setState(() {
      _nameError = _name.text.trim().length < 3 ? messageForRpcError('name_required') : null;
      _phoneError = normalizeEgyptianMobile(_phone.text) == null ? messageForRpcError('invalid_phone') : null;
      _passwordError = _password.text.length < 8 ? messageForRpcError('weak_password') : null;
    });
    if (_nameError != null || _phoneError != null || _passwordError != null) return;
    run(
      () => ref
          .read(authProvider.notifier)
          .signUp(fullName: _name.text, phone: _phone.text, password: _password.text, university: _university.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: _AuthLayout(
        title: 'اعمل حسابك',
        fields: [
          TextField(
            key: const Key('full-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            autofillHints: const [AutofillHints.name],
            decoration: InputDecoration(
              labelText: 'الاسم بالكامل',
              helperText: 'هيظهر في كشف الركاب',
              prefixIcon: const Icon(Icons.person_outline),
              errorText: _nameError,
            ),
          ),
          const SizedBox(height: 14),
          _PhoneField(controller: _phone, errorText: _phoneError),
          const SizedBox(height: 14),
          _PasswordField(controller: _password, newPassword: true, errorText: _passwordError),
          const SizedBox(height: 14),
          TextField(
            key: const Key('university'),
            controller: _university,
            decoration: const InputDecoration(labelText: 'الجامعة', prefixIcon: Icon(Icons.school_outlined)),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('consent'),
            value: _consent,
            onChanged: (v) => setState(() => _consent = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('موافق إن ميعاد يستخدم اسمي ورقمي ونقطة ركوبي لتنظيم الرحلات، وإنها تتخزن على سيرفرات في أوروبا، حسب سياسة الخصوصية.'),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: () => context.push('/privacy'), child: const Text('اقرا سياسة الخصوصية')),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('sign-up'),
            onPressed: busy || !_consent ? null : _submit,
            child: const Text('إنشاء الحساب'),
          ),
        ],
        footer: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('عندك حساب؟'),
              TextButton(
                key: const Key('go-signin'),
                onPressed: () => context.go('/welcome'),
                child: const Text('ادخل', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rare: signed in, but the profile was never saved (e.g. the network dropped mid sign-up).
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> with _Busy {
  final _name = TextEditingController();
  final _university = TextEditingController(text: 'أكاديمية الشروق');
  var _consent = false;

  @override
  void dispose() {
    _name.dispose();
    _university.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      title: 'كمّل بياناتك',
      fields: [
        TextField(
          key: const Key('full-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'الاسم بالكامل', prefixIcon: Icon(Icons.person_outline)),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('university'),
          controller: _university,
          decoration: const InputDecoration(labelText: 'الجامعة', prefixIcon: Icon(Icons.school_outlined)),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          key: const Key('consent'),
          value: _consent,
          onChanged: (v) => setState(() => _consent = v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('موافق إن ميعاد يستخدم اسمي ورقمي ونقطة ركوبي لتنظيم الرحلات، وإنها تتخزن على سيرفرات في أوروبا، حسب سياسة الخصوصية.'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('register'),
          onPressed: busy || !_consent
              ? null
              : () => run(() => ref.read(authProvider.notifier).register(_name.text, _university.text)),
          child: const Text('يلا نبدأ'),
        ),
      ],
      footer: [TextButton(onPressed: () => ref.read(authProvider.notifier).signOut(), child: const Text('خروج'))],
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
          Text('نسخة تجريبية — أي رقم وأي باسورد. أرقام الموظفين:', style: small),
          const SizedBox(height: 4),
          for (final m in demoStaff)
            Text('${m.role.label}: ${displayEgyptianMobile(m.phone)}', style: small, textDirection: TextDirection.rtl),
        ],
      ),
    );
  }
}
