import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/providers.dart';
import '../data/repository.dart';

/// Opens a WhatsApp chat with management, the student's name and number filled in.
Future<void> openSupportWhatsapp(BuildContext context, WidgetRef ref) async {
  final me = ref.read(authProvider).profile;
  final text = me == null
      ? 'أهلًا، محتاج مساعدة في ميعاد'
      : 'أهلًا، أنا ${me.fullName} (${displayEgyptianMobile(me.phone)}) من ميعاد';
  final url = Uri.https('wa.me', '/${AppConfig.supportWhatsapp}', {'text': text});
  final opened = await launchUrl(url, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('واتساب مش متاح — كلّمنا على \u2066+${AppConfig.supportWhatsapp}\u2069')),
    );
  }
}

/// Asks first, then deletes the account and signs out.
Future<void> confirmDeleteAccount(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('تمسح حسابك نهائي؟'),
      content: const Text(
        'اسمك ورقمك هيتشالوا ومش هتقدر تدخل بالحساب ده تاني. '
        'سجلات الدفع القديمة بتفضل من غير اسمك عشان الحسابات. '
        'تقدر تعمل حساب جديد بنفس الرقم بعدين.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لأ، خليه')),
        FilledButton(
          key: const Key('confirm-delete'),
          style: FilledButton.styleFrom(backgroundColor: MiaadColors.cancelled, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('امسح الحساب'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await ref.read(repositoryProvider).deleteAccount();
  } on RepositoryException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
    }
    return;
  }
  await ref.read(authProvider.notifier).signOut();
}

/// A short form that sends one message to management, then goes back.
class _SendScreen extends ConsumerStatefulWidget {
  const _SendScreen({required this.title, required this.intro, required this.fields, required this.send});
  final String title;
  final String intro;
  final List<({String key, String label, int minLength, int maxLines, String? initial})> fields;
  final Future<void> Function(BookingRepository repo, List<String> values) send;

  @override
  ConsumerState<_SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends ConsumerState<_SendScreen> {
  final _form = GlobalKey<FormState>();
  late final _controllers = [for (final f in widget.fields) TextEditingController(text: f.initial)];
  var _busy = false;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.send(ref.read(repositoryProvider), [for (final c in _controllers) c.text.trim()]);
      messenger.showSnackBar(const SnackBar(content: Text('وصلتنا، وهنرد عليك قريب ✅')));
      if (mounted) context.pop();
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.intro, style: const TextStyle(color: MiaadColors.muted)),
          const SizedBox(height: 16),
          for (final (i, f) in widget.fields.indexed) ...[
            TextFormField(
              key: Key(f.key),
              controller: _controllers[i],
              maxLines: f.maxLines,
              maxLength: f.maxLines > 1 ? 1000 : 80,
              decoration: InputDecoration(labelText: f.label, alignLabelWithHint: true),
              validator: (v) => (v ?? '').trim().length < f.minLength ? 'اكتب ${f.minLength} حروف على الأقل' : null,
            ),
            const SizedBox(height: 8),
          ],
          FilledButton(key: const Key('send'), onPressed: _busy ? null : _submit, child: const Text('ابعت')),
        ],
      ),
    ),
  );
}

class ComplaintScreen extends StatelessWidget {
  const ComplaintScreen({super.key});

  @override
  Widget build(BuildContext context) => _SendScreen(
    title: 'قدّم شكوى',
    intro: 'اكتب اللي حصل، ويا ريت اليوم ونقطة الركوب. الإدارة بتقرا كل شكوى وبترد عليك.',
    fields: const [(key: 'complaint-body', label: 'الشكوى', minLength: 10, maxLines: 6, initial: null)],
    send: (repo, v) => repo.submitComplaint(v[0]),
  );
}

class RouteRequestScreen extends StatelessWidget {
  const RouteRequestScreen({super.key});

  @override
  Widget build(BuildContext context) => _SendScreen(
    title: 'عاوز خط لجامعتي',
    intro: 'قولنا جامعتك وساكن فين. لما يتجمع عدد كفاية على نفس الطريق بنفتح خط جديد.',
    fields: const [
      (key: 'route-destination', label: 'الجامعة', minLength: 2, maxLines: 1, initial: null),
      (key: 'route-area', label: 'المنطقة اللي ساكن فيها', minLength: 2, maxLines: 1, initial: null),
    ],
    send: (repo, v) => repo.requestRoute(destination: v[0], area: v[1]),
  );
}

/// Old password, then the new one twice.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    try {
      await ref.read(repositoryProvider).changePassword(current: _current.text, next: _next.text);
      messenger.showSnackBar(const SnackBar(content: Text('الباسورد اتغيّر ✅')));
      if (mounted) context.pop();
    } on RepositoryException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.code == 'invalid_credentials' ? 'الباسورد الحالي غلط.' : messageForRpcError(e.code))),
      );
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('غيّر الباسورد')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            key: const Key('current-password'),
            controller: _current,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'الباسورد الحالي'),
            validator: (v) => (v ?? '').isEmpty ? 'اكتب الباسورد الحالي' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('new-password'),
            controller: _next,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'الباسورد الجديد', helperText: '٨ حروف أو أرقام على الأقل'),
            validator: (v) => (v ?? '').length < 8 ? 'الباسورد لازم يكون ٨ حروف على الأقل' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('repeat-password'),
            obscureText: true,
            decoration: const InputDecoration(labelText: 'اكتب الجديد تاني'),
            validator: (v) => v != _next.text ? 'الباسوردين مش زي بعض' : null,
          ),
          const SizedBox(height: 20),
          FilledButton(key: const Key('save-password'), onPressed: _busy ? null : _submit, child: const Text('احفظ')),
        ],
      ),
    ),
  );
}

/// shortcut: plain-language draft, not reviewed by a lawyer yet (Egypt PDPL 151/2020); review before launch.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static const _sections = [
    ('بناخد منك إيه', 'اسمك ورقمك وجامعتك، ومحطتك، والأيام اللي حجزتها، وصورة التحويل.'),
    ('بنستخدمها في إيه', 'عشان نحجزلك كرسي، ونأكد دفعك، ونبعتلك لو حاجة اتغيّرت. بس كده.'),
    ('مين بيشوفها', 'إدارة ميعاد بس. السواق بيشوف اسمك ومحطتك يوم الرحلة. مش بنبيعها ولا بندّيها لحد.'),
    ('متخزنة فين', 'على Supabase في أوروبا. كل طالب بيشوف بياناته هو بس.'),
    ('صورة التحويل', 'بتتمسح لوحدها بعد ما الأسبوع يخلص.'),
    ('الإشعارات', 'لو فعّلتها، بنحفظ رقم تعريف لجهازك عشان Google Firebase يوصّلك إشعاراتنا. بيتمسح مع حسابك.'),
    ('عاوز تمسح حسابك؟', 'من صفحة "حسابي"، واسمك ورقمك بيتشالوا.'),
    ('كلّمنا', 'واتساب الإدارة: \u2066+${AppConfig.supportWhatsapp}\u2069'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('سياسة الخصوصية')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final (title, body) in _sections) ...[
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(body),
          const SizedBox(height: 16),
        ],
        const Text('آخر تحديث: ديسمبر ٢٠٢٦', style: TextStyle(color: MiaadColors.muted)),
      ],
    ),
  );
}
