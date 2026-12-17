import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import '../data/staff_session.dart';

/// Dashboard: transfers no one has checked yet, and orders booked but not paid at all.
/// Orders still waiting for money; the dashboard counts and this page's list share one fetch.
final awaitingOrdersProvider = FutureProvider((ref) => ref.watch(repositoryProvider).staffOrdersAwaitingPayment());

final transfersToReviewProvider = FutureProvider<({int transfers, int unpaidOrders, int unpaidDays})>((ref) async {
  final orders = await ref.watch(awaitingOrdersProvider.future);
  final unpaid = orders.where((o) => o.status == OrderStatus.pendingPayment);
  return (
    transfers: orders.where((o) => o.status == OrderStatus.paymentSubmitted).length,
    unpaidOrders: unpaid.length,
    unpaidDays: unpaid.fold(0, (s, o) => s + o.days),
  );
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

/// The assistant's main screen: match each transfer against the bank/wallet
/// app before confirming it. Students pay by transfer only, before the week starts.
/// With Supabase: confirm_payment and reject_payment,
/// which also log who did it. The demo adds a few sample rows.
class PaymentsReviewScreen extends ConsumerStatefulWidget {
  const PaymentsReviewScreen({super.key});

  @override
  ConsumerState<PaymentsReviewScreen> createState() => _PaymentsReviewScreenState();
}

class _PaymentsReviewScreenState extends ConsumerState<PaymentsReviewScreen> {
  final _transfers = <_Transfer>[];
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
    }
    _load();
    // Screenshots of finished weeks aren't needed any more; free the space.
    _repo.staffPurgeOldProofs().ignore();
  }

  Future<void> _load() async {
    try {
      final orders = await ref.read(awaitingOrdersProvider.future);
      if (!mounted) return;
      setState(() {
        // A reload replaces the real rows nobody has acted on yet; decided ones stay as a log.
        _transfers.removeWhere((t) => t.orderId != null && t.decision == null);
        // Real orders first, newest on top.
        for (final o in orders.reversed) {
          if (o.transfer case final t?) {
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
      ref.invalidate(awaitingOrdersProvider);
      return true;
    } on RepositoryException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
      }
      return false;
    }
  }

  String get _me => ref.read(currentStaffProvider)?.name ?? '';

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
        Text(egp(r.amount), style: miaadDisplay.copyWith(fontSize: 30, height: 1.2)),
        Text(r.student, style: text.titleMedium),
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
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع'))],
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
              TextButton(
                style: TextButton.styleFrom(foregroundColor: MiaadColors.cancelled),
                onPressed: () => _reject(r),
                child: const Text('ارفض'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () async {
                  if (r.orderId case final id? when !await _run(() => _repo.staffConfirmTransfer(id))) return;
                  if (!mounted) return;
                  setState(() => r.decision = 'مؤكد — $_me');
                },
                child: const Text('أكّد الدفع'),
              ),
            ],
          );
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MiaadColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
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
    // The shell refetches on live changes; show the new list when it lands.
    ref.listen(awaitingOrdersProvider, (_, next) {
      if (next is AsyncData) _load();
    });
    final text = Theme.of(context).textTheme;
    final pending = _transfers.where((r) => r.decision == null).length;

    return Scaffold(
      appBar: AppBar(title: Text('الدفع — ${arabicDigits(pending)} تحويل محتاج مراجعة')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_loadError case final e?) Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: MiaadColors.cancelled, foregroundColor: Colors.white),
          onPressed: _reason == null ? null : () => Navigator.pop(context, _reason),
          child: const Text('ارفض التحويل'),
        ),
      ],
    );
  }
}
