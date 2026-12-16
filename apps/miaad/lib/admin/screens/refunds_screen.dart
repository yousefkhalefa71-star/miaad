import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/money.dart';
import '../data/staff_session.dart';

class RefundsScreen extends ConsumerWidget {
  const RefundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final refunds = ref.watch(refundsProvider);
    final role = ref.watch(currentStaffProvider)!.role;
    final live = ref.watch(isLiveProvider);
    final load = live ? ref.watch(liveRefundsProvider) : null;
    final open = refunds
        .where((r) => r.status == RefundStatus.pending || r.status == RefundStatus.awaitingOwner)
        .toList();
    final done = refunds.where((r) => !open.contains(r)).toList();
    final due = open.where((r) => r.status == RefundStatus.pending).fold<num>(0, (s, r) => s + r.amount);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('الاستردادات — مطلوب ترجيع ${egp(due)}'),
        actions: [
          if (live)
            IconButton(
              key: const Key('reload-refunds'),
              tooltip: 'حدّث',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(liveRefundsProvider),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        key: const Key('new-exception'),
        onPressed: () => showDialog<void>(context: context, builder: (_) => const _ExceptionDialog()),
        icon: const Icon(Icons.add),
        label: const Text('استرداد استثنائي'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
        children: [
          if (load?.isLoading ?? false) const LinearProgressIndicator(),
          if (load?.error case final e?)
            Text(messageForRpcError('$e'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Text(
            'رجّع المبلغ بنفس طريقة الدفع (InstaPay / المحفظة / كاش)، وبعدها دوس "رجّعته". '
            'الاسترداد حسب السياسة يقدر أي حد يصرفه؛ الاستثناء محتاج موافقة المالك.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 16),
          if (open.isEmpty) const Card(child: ListTile(title: Text('مفيش استردادات مفتوحة.'))),
          for (final r in open) _RefundCard(refund: r, role: role),
          if (done.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('اتقفلت', style: text.titleMedium),
            const SizedBox(height: 8),
            for (final r in done) _RefundCard(refund: r, role: role),
          ],
        ],
      ),
    );
  }
}

class _RefundCard extends ConsumerWidget {
  const _RefundCard({required this.refund, required this.role});
  final Refund refund;
  final StaffRole role;

  Future<void> _act(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } on RefundRuleError catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = refund;
    final text = Theme.of(context).textTheme;
    final notifier = ref.read(refundsProvider.notifier);
    final statusColor = switch (r.status) {
      RefundStatus.pending => MiaadColors.pending,
      RefundStatus.awaitingOwner => MiaadColors.pending,
      RefundStatus.paidOut => MiaadColors.paid,
      RefundStatus.rejected => MiaadColors.cancelled,
    };

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${egp(r.amount)} — ${r.studentName} · ${r.referenceCode}', style: text.titleMedium),
        Text(
          '${r.reason.label} · يرجع على ${r.method.label} · ${displayEgyptianMobile(r.phone)}',
          style: text.bodySmall,
        ),
        if (r.note.isNotEmpty) Text(r.note, style: text.bodySmall),
        const SizedBox(height: 4),
        Text(
          r.paidOutBy != null ? '${r.status.label} (${r.paidOutBy!.label})' : r.status.label,
          style: text.labelMedium?.copyWith(color: statusColor),
        ),
      ],
    );
    final actions = <Widget>[
      IconButton(
        tooltip: 'انسخ الرقم',
        icon: const Icon(Icons.copy, size: 18),
        onPressed: () => Clipboard.setData(ClipboardData(text: displayEgyptianMobile(r.phone))),
      ),
      if (r.status == RefundStatus.awaitingOwner && can(role, Permission.approveExceptionRefund)) ...[
        OutlinedButton(onPressed: () => _act(context, () => notifier.reject(r.id)), child: const Text('ارفض')),
        const SizedBox(width: 8),
        FilledButton(
          key: Key('approve-${r.id}'),
          onPressed: () => _act(context, () => notifier.approve(r.id)),
          child: const Text('وافق'),
        ),
      ],
      if (r.status == RefundStatus.pending)
        FilledButton(
          key: Key('paid-${r.id}'),
          onPressed: () => _act(context, () => notifier.markPaidOut(r.id)),
          child: const Text('رجّعته'),
        ),
    ];

    // Phones: details on top, actions underneath.
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, c) => c.maxWidth < 480
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    details,
                    const SizedBox(height: 8),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: details),
                    ...actions,
                  ],
                ),
        ),
      ),
    );
  }
}

class _ExceptionDialog extends ConsumerStatefulWidget {
  const _ExceptionDialog();

  @override
  ConsumerState<_ExceptionDialog> createState() => _ExceptionDialogState();
}

class _ExceptionDialogState extends ConsumerState<_ExceptionDialog> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  var _method = PaymentMethod.instapay;
  String? _error;
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _code, _amount, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  /// With Supabase the code finds the order, which already has the student,
  /// phone and payment method; the demo asks for them.
  Future<void> _save(bool live) async {
    final phone = normalizeEgyptianMobile(_phone.text);
    final amount = num.tryParse(_amount.text);
    if (live
        ? _code.text.trim().isEmpty || amount == null
        : _name.text.trim().isEmpty || phone == null || amount == null) {
      setState(() => _error = live ? 'اكتب كود الحجز والمبلغ.' : 'اكتب الاسم ورقم موبايل صحيح والمبلغ.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(refundsProvider.notifier)
          .requestException(
            studentName: _name.text.trim(),
            phone: phone ?? '',
            referenceCode: _code.text.trim(),
            amount: amount,
            method: _method,
            note: _note.text,
          );
      if (mounted) Navigator.pop(context);
    } on RefundRuleError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(canProvider(Permission.approveExceptionRefund));
    final live = ref.watch(isLiveProvider);
    return AlertDialog(
      title: const Text('استرداد استثنائي'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(owner ? 'هيتسجل موافَق عليه باسمك.' : 'هيتبعت للمالك يوافق الأول.'),
              const SizedBox(height: 12),
              if (!live) ...[
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'اسم الطالب'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'الموبايل'),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                key: const Key('exception-code'),
                controller: _code,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'كود الحجز (MI-…)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _amount,
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'المبلغ (ج)'),
              ),
              // Live: the refund goes back the way the order was paid.
              if (!live) ...[
                const SizedBox(height: 8),
                SegmentedButton<PaymentMethod>(
                  segments: const [
                    ButtonSegment(value: PaymentMethod.instapay, label: Text('InstaPay')),
                    ButtonSegment(value: PaymentMethod.wallet, label: Text('محفظة')),
                    ButtonSegment(value: PaymentMethod.cash, label: Text('كاش')),
                  ],
                  selected: {_method},
                  onSelectionChanged: (v) => setState(() => _method = v.first),
                  showSelectedIcon: false,
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'السبب'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
        FilledButton(
          key: const Key('save-exception'),
          onPressed: _saving ? null : () => _save(live),
          child: Text(owner ? 'سجّل' : 'ابعت للمالك'),
        ),
      ],
    );
  }
}
