import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import '../data/money.dart' show liveChangesProvider;
import '../data/staff_session.dart';

/// Transfers students reported that no one has checked yet (dashboard alert).
final transfersToReviewProvider = FutureProvider<int>((ref) async {
  final orders = await ref.watch(repositoryProvider).staffOrdersAwaitingPayment();
  return orders.where((o) => o.status == OrderStatus.paymentSubmitted).length;
});

class _Transfer {
  _Transfer(this.student, this.code, this.method, this.ref, this.amount, {this.orderId, this.proofPath, this.days = 0});

  /// Set for orders students made in this app (the rest are sample rows).
  final String? orderId;
  final String student;
  final String code;
  final PaymentMethod method;
  final String ref;

  /// The transfer screenshot in storage; null for payments sent before screenshots.
  final String? proofPath;
  final num amount;

  /// Days booked; 0 on sample rows.
  final int days;
  String? decision;
}

/// An order still waiting for money, looked up by its booking code.
class _UnpaidOrder {
  _UnpaidOrder(this.code, this.student, this.amount, {this.orderId, this.days = 0});
  final String? orderId;
  final String code;
  final String student;
  final num amount;
  final int days;
  String? recordedBy;
  DateTime? recordedAt;
}

/// The assistant's main screen: record cash handed over in person, and match
/// each transfer against the bank/wallet app before confirming it.
/// With Supabase: record_cash_payment, confirm_payment and reject_payment,
/// which also log who did it. The demo adds a few sample rows.
class PaymentsReviewScreen extends ConsumerStatefulWidget {
  const PaymentsReviewScreen({super.key});

  @override
  ConsumerState<PaymentsReviewScreen> createState() => _PaymentsReviewScreenState();
}

class _PaymentsReviewScreenState extends ConsumerState<PaymentsReviewScreen> {
  final _transfers = <_Transfer>[];
  final _unpaid = <_UnpaidOrder>[];
  final _code = TextEditingController();
  String? _codeError;
  bool _loading = true;
  String? _loadError;

  BookingRepository get _repo => ref.read(repositoryProvider);

  @override
  void initState() {
    super.initState();
    if (_repo is DemoBookingRepository) {
      // Sample rows so the demo has something to look at.
      _transfers.addAll([
        _Transfer('أحمد محمود', 'MI-482113', PaymentMethod.instapay, '7731920045', 600),
        _Transfer('مريم علي', 'MI-093551', PaymentMethod.wallet, '010288811', 480),
        _Transfer('يوسف حسن', 'MI-771204', PaymentMethod.instapay, '7731920102', 720),
      ]);
      _unpaid.addAll([
        _UnpaidOrder('MI-120045', 'سارة السيد', 360),
        _UnpaidOrder('MI-300871', 'كريم منصور', 720),
        _UnpaidOrder('MI-554019', 'هبة فؤاد', 240),
      ]);
    }
    _load();
    // Screenshots of finished weeks aren't needed any more; free the space.
    _repo.staffPurgeOldProofs().ignore();
  }

  Future<void> _load() async {
    try {
      final orders = await _repo.staffOrdersAwaitingPayment();
      if (!mounted) return;
      setState(() {
        // A reload replaces the real rows nobody has acted on yet; decided ones stay as a log.
        _transfers.removeWhere((t) => t.orderId != null && t.decision == null);
        _unpaid.removeWhere((o) => o.orderId != null && o.recordedBy == null);
        // Real orders first, newest on top.
        for (final o in orders.reversed) {
          if (o.status == OrderStatus.pendingPayment) {
            _unpaid.insert(0, _UnpaidOrder(o.referenceCode, o.studentName, o.total, orderId: o.orderId, days: o.days));
          } else if (o.transfer case final t?) {
            _transfers.insert(
              0,
              _Transfer(
                o.studentName,
                o.referenceCode,
                t.method,
                t.ref,
                o.total,
                orderId: o.orderId,
                proofPath: t.proofPath,
                days: o.days,
              ),
            );
          }
        }
        _loading = false;
      });
    } on RepositoryException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = messageForRpcError(e.code);
      });
    }
  }

  /// Runs [action] against the database; shows the error and returns false if it fails.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      ref.invalidate(transfersToReviewProvider);
      return true;
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
      }
      return false;
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String get _me => ref.read(currentStaffProvider)?.name ?? '';

  _UnpaidOrder? get _match {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty) return null;
    final full = code.startsWith('MI-') ? code : 'MI-$code';
    return _unpaid.where((o) => o.code == full && o.recordedBy == null).firstOrNull;
  }

  Future<void> _recordCash(_UnpaidOrder order) async {
    if (order.orderId case final id? when !await _run(() => _repo.staffRecordCash(id, order.amount))) return;
    if (!mounted) return;
    setState(() {
      order
        ..recordedBy = _me
        ..recordedAt = ref.read(clockProvider)();
      _code.clear();
      _codeError = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('اتسجّل ${egp(order.amount)} كاش — ${order.student}')));
  }

  Future<void> _reject(_Transfer t) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _RejectDialog());
    if (reason == null) return;
    if (t.orderId case final id? when !await _run(() => _repo.staffRejectTransfer(id, reason))) return;
    if (!mounted) return;
    setState(() => t.decision = 'مرفوض ($reason) — $_me');
  }

  /// Stacks vertically on phones: details on top, actions underneath.
  Widget _transferCard(_Transfer r, TextTheme text) {
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${egp(r.amount)} — ${r.student}', style: text.titleMedium),
        if (r.days > 0) _DaysLine(days: r.days, amount: r.amount),
        Text('${r.code} · ${r.method.label}${r.ref.isEmpty ? '' : ' · رقم العملية ${r.ref}'}', style: text.bodySmall),
        if (r.proofPath case final path?)
          TextButton.icon(
            key: Key('proof-${r.code}'),
            icon: const Icon(Icons.image_outlined),
            label: const Text('صورة التحويل'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                title: Text('${r.student} — ${egp(r.amount)}'),
                content: FutureBuilder(
                  future: _repo.staffProof(path),
                  builder: (_, s) => s.hasError
                      ? Text(messageForRpcError('${s.error}'))
                      : s.hasData
                      ? InteractiveViewer(child: Image.memory(s.data!))
                      : const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('قفل'))],
              ),
            ),
          ),
      ],
    );
    final actions = r.decision != null
        ? Text(r.decision!)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(onPressed: () => _reject(r), child: const Text('رفض')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () async {
                  if (r.orderId case final id? when !await _run(() => _repo.staffConfirmTransfer(id))) return;
                  if (!mounted) return;
                  setState(() => r.decision = 'مؤكد — $_me');
                },
                child: const Text('تأكيد'),
              ),
            ],
          );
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
                    const SizedBox(height: 12),
                    Align(alignment: AlignmentDirectional.centerEnd, child: actions),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: details),
                    const SizedBox(width: 12),
                    Flexible(child: actions),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveChangesProvider, (_, _) => _load());
    final text = Theme.of(context).textTheme;
    final pending = _transfers.where((r) => r.decision == null).length;
    final match = _match;
    final recorded = _unpaid.where((o) => o.recordedBy != null).toList();

    return Scaffold(
      appBar: AppBar(title: Text('الدفع — ${arabicDigits(pending)} تحويل محتاج مراجعة')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_loadError case final e?) Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Text('تسجيل كاش', style: text.titleLarge),
          const SizedBox(height: 4),
          const Text('الطالب يقولك كود الحجز. سجّل المبلغ بعد ما تستلمه بس — الحجز بيتأكد فورًا.'),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('cash-code'),
                    controller: _code,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z-]'))],
                    decoration: InputDecoration(
                      labelText: 'كود الحجز',
                      hintText: 'الكود اللي مع الطالب',
                      errorText: _codeError,
                    ),
                    onChanged: (_) => setState(() => _codeError = null),
                    onSubmitted: (_) =>
                        setState(() => _codeError = _match == null ? 'مفيش حجز مستني دفع بالكود ده.' : null),
                  ),
                  if (match != null) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${match.student} · ${match.code}', style: text.titleMedium),
                            if (match.days > 0) _DaysLine(days: match.days, amount: match.amount),
                          ],
                        ),
                        FilledButton.icon(
                          key: const Key('record-cash'),
                          icon: const Icon(Icons.payments_outlined),
                          onPressed: () => _recordCash(match),
                          label: Text('استلمت ${egp(match.amount)}'),
                        ),
                      ],
                    ),
                  ],
                  if (recorded.isNotEmpty) ...[
                    const Divider(height: 28),
                    for (final o in recorded)
                      Text(
                        '✓ ${egp(o.amount)} — ${o.student} (${o.code}) · سجّله ${o.recordedBy}',
                        style: text.bodySmall,
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text('تحويلات InstaPay والمحافظ', style: text.titleLarge),
          const SizedBox(height: 4),
          const Text(
            'افتح صورة التحويل، ودوّر على نفس المبلغ والوقت في تطبيق البنك أو المحفظة قبل التأكيد. '
            'الصورة لوحدها ممكن تتزوّر. الصور بتتمسح لوحدها بعد ما الأسبوع يخلص.',
          ),
          const SizedBox(height: 12),
          for (final r in _transfers) _transferCard(r, text),
        ],
      ),
    );
  }
}

/// "٦ أيام × ١١٠ ج" — red when the amount isn't a whole number of days.
class _DaysLine extends StatelessWidget {
  const _DaysLine({required this.days, required this.amount});
  final int days;
  final num amount;

  @override
  Widget build(BuildContext context) {
    final perDay = amount / days;
    final even = perDay == perDay.roundToDouble();
    return Text(
      '${arabicDayCount(days)} × ${even ? egp(perDay) : '${egp(amount)} (مش مقسوم على الأيام)'}',
      style: TextStyle(color: even ? MiaadColors.muted : MiaadColors.cancelled, fontWeight: FontWeight.w600),
    );
  }
}

/// The student sees this reason, so it must say what to fix.
class _RejectDialog extends StatefulWidget {
  const _RejectDialog();

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  static const _reasons = ['التحويل مش موجود في الحساب', 'المبلغ ناقص', 'الصورة مش واضحة'];
  String? _reason;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('سبب الرفض'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الطالب هيشوف السبب ده.'),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v),
            child: Column(
              children: [for (final r in _reasons) RadioListTile<String>(value: r, title: Text(r))],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _reason == null ? null : () => Navigator.pop(context, _reason),
          child: const Text('ارفض'),
        ),
      ],
    );
  }
}
