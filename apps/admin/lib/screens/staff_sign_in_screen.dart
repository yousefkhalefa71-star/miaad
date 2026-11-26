import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/staff_session.dart';

/// Staff only. A phone that is not in the staff list never gets a code,
/// so there is no way to "choose" a role here.
class StaffSignInScreen extends ConsumerStatefulWidget {
  const StaffSignInScreen({super.key});

  @override
  ConsumerState<StaffSignInScreen> createState() => _StaffSignInScreenState();
}

class _StaffSignInScreenState extends ConsumerState<StaffSignInScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  var _codeSent = false;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on StaffRuleError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = ref.read(staffSessionProvider.notifier);

    return Scaffold(
      backgroundColor: MiaadColors.navy,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.directions_bus_rounded, color: MiaadColors.yellow, size: 56),
                const SizedBox(height: 8),
                const Text(
                  'ميعاد — دخول الموظفين',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 24),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_codeSent ? 'اكتب الكود' : 'رقم موبايلك المسجّل', style: text.titleMedium),
                        const SizedBox(height: 12),
                        if (!_codeSent)
                          TextField(
                            key: const Key('staff-phone'),
                            controller: _phone,
                            autofocus: true,
                            keyboardType: TextInputType.phone,
                            textDirection: TextDirection.ltr,
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩+ ]'))],
                            decoration: const InputDecoration(labelText: 'الموبايل'),
                          )
                        else
                          TextField(
                            key: const Key('staff-code'),
                            controller: _code,
                            autofocus: true,
                            maxLength: 6,
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(counterText: '', hintText: '••••••'),
                          ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          Text(_error!, style: const TextStyle(color: MiaadColors.cancelled)),
                        ],
                        const SizedBox(height: 16),
                        FilledButton(
                          key: const Key('staff-continue'),
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                                  if (!_codeSent) {
                                    await session.sendCode(_phone.text);
                                    setState(() => _codeSent = true);
                                  } else {
                                    await session.verify(_phone.text, _code.text);
                                  }
                                }),
                          child: Text(_codeSent ? 'دخول' : 'ابعت الكود'),
                        ),
                        if (_codeSent)
                          TextButton(
                            onPressed: () => setState(() {
                              _codeSent = false;
                              _code.clear();
                            }),
                            child: const Text('غيّر الرقم'),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const _DemoAccounts(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Demo only: the test numbers to try each role. Real roles come from the
/// staff table, set by an owner.
class _DemoAccounts extends StatelessWidget {
  const _DemoAccounts();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'نسخة تجريبية — أرقام الموظفين التجريبية (أي ٦ أرقام كود):',
            style: TextStyle(color: MiaadColors.yellow, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final m in demoStaff)
            Text(
              '${m.role.label}: ${displayEgyptianMobile(m.phone)} — ${m.name}',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
            ),
        ],
      ),
    );
  }
}
