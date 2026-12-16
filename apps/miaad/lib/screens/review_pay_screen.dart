import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/providers.dart';
import '../widgets/cancel_day.dart';
import '../widgets/order_card.dart';
import '../widgets/ui.dart';

/// Opens the gallery for the transfer screenshot, shrunk so uploads stay small. Tests override it.
final pickProofProvider = Provider<Future<Uint8List?> Function()>(
  (ref) =>
      () async =>
          (await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, imageQuality: 70))?.readAsBytes(),
);

/// The week's booking: days, total, payment by transfer, cancelling days.
class ReviewPayScreen extends ConsumerStatefulWidget {
  const ReviewPayScreen({super.key, required this.orderId});
  final String orderId;

  @override
  ConsumerState<ReviewPayScreen> createState() => _ReviewPayScreenState();
}

class _ReviewPayScreenState extends ConsumerState<ReviewPayScreen> {
  Uint8List? _proof;
  var _method = PaymentMethod.instapay;
  var _sending = false;

  String _slotLabel(String id) {
    final slot = ref.read(returnSlotsProvider).value?.where((s) => s.id == id).firstOrNull;
    if (slot == null) return '';
    return slot.requiresFullVehicle ? '${slot.label} (لو العربية كملت)' : slot.label;
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(ordersProvider).value?.where((o) => o.id == widget.orderId).firstOrNull;
    if (order == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    ref.watch(returnSlotsProvider); // rebuild when slot labels load
    final now = ref.watch(clockProvider)();
    final canCancel = canCancelDays(order, now);
    final text = Theme.of(context).textTheme;
    final days = operatingDays(order.weekStart);

    final payable = order.status == OrderStatus.pendingPayment;

    return Scaffold(
      appBar: AppBar(title: const Text('حجز الأسبوع والدفع')),
      bottomNavigationBar: payable
          ? SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: FilledButton.icon(
                      key: const Key('submit-payment'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      onPressed: _sending || _proof == null ? null : () => _submit(order),
                      icon: _sending
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: MiaadColors.ink),
                            )
                          : const Icon(Icons.send),
                      label: Text(_proof == null ? 'ارفع الصورة الأول' : 'ابعت صورة التحويل'),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'أسبوع ${arabicShortDate(days.first)} – ${arabicShortDate(days.last)}',
                          style: text.titleMedium,
                        ),
                        Text('${order.stop.name} · التحرك ${arabicClock(order.stop.departure)}', style: text.bodySmall),
                      ],
                    ),
                  ),
                  StatusChip(order.status),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(),
              for (final d in order.days)
                _DayLine(
                  label: arabicDayMonth(d.date),
                  detail: 'رجوع ${_slotLabel(d.returnSlotId)}',
                  cancelKey: canCancel ? Key('cancel-${d.date.weekday}') : null,
                  onCancel: () => confirmAndCancelDay(context, ref, order, d.date),
                ),
              for (final d in order.cancelledDays) _DayLine(label: arabicDayMonth(d.date), cancelled: true),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Text('${arabicDigits(order.days.length)} × ${egp(order.unitPrice)}', style: text.bodySmall),
                    const Spacer(),
                    Text(egp(order.total), style: miaadDisplay.copyWith(fontSize: 34)),
                  ],
                ),
              ),
              if (order.refundDue > 0) ...[
                const SizedBox(height: 12),
                NoticeBanner(
                  icon: Icons.undo,
                  color: MiaadColors.info,
                  text: 'هيرجعلك ${egp(order.refundDue)} على نفس طريقة الدفع.',
                ),
              ],
              if (!canCancel && order.days.isNotEmpty && order.status != OrderStatus.cancelled) ...[
                const SizedBox(height: 8),
                Text(
                  order.status == OrderStatus.paymentSubmitted
                      ? 'الإلغاء متاح بعد تأكيد الدفع وقبل ${arabicCutoff(weeklyCutoff(order.weekStart))}.'
                      : 'الإلغاء قفل ${arabicCutoff(weeklyCutoff(order.weekStart))}.',
                  style: text.bodySmall,
                ),
              ],
              const SizedBox(height: 16),
              if (payable) ..._paySteps(order, text),
              if (order.status == OrderStatus.paymentSubmitted)
                const NoticeBanner(
                  icon: Icons.hourglass_top,
                  color: MiaadColors.pending,
                  text: 'صورة التحويل وصلتنا. أول ما نراجعها ويتأكد الدفع، هيوصلك إشعار 🔔',
                ),
              if (order.status == OrderStatus.paid)
                const NoticeBanner(icon: Icons.verified, color: MiaadColors.paid, text: 'مدفوع ومؤكد، وكرسيك محجوز.'),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _paySteps(WeekOrder order, TextTheme text) {
    Widget method(PaymentMethod m, IconData icon, String label) {
      final on = _method == m;
      return Expanded(
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: on ? MiaadColors.ink : MiaadColors.line, width: on ? 2 : 1),
          ),
          color: on ? MiaadColors.ticket : Colors.white,
          child: InkWell(
            onTap: _sending ? null : () => setState(() => _method = m),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Icon(icon, color: MiaadColors.ink),
                  const SizedBox(height: 6),
                  Text(label, key: Key('method-${m.name}'), style: text.titleSmall),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return [
      const SizedBox(height: 8),
      RouteStep(
        isFirst: true,
        marker: arabicDigits(1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('اختار طريقة الدفع', style: text.titleMedium),
            const SizedBox(height: 10),
            Row(
              children: [
                method(PaymentMethod.instapay, Icons.account_balance_outlined, 'InstaPay'),
                const SizedBox(width: 8),
                method(PaymentMethod.wallet, Icons.phone_android, 'محفظة'),
              ],
            ),
          ],
        ),
      ),
      RouteStep(
        marker: arabicDigits(2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('حوّل ${egp(order.total)}', style: text.titleMedium),
            const SizedBox(height: 10),
            _CopyRow(label: 'المبلغ', value: '${order.total}', shown: egp(order.total)),
            const SizedBox(height: 8),
            _CopyRow(
              key: const Key('pay-destination'),
              label: _method == PaymentMethod.instapay ? 'على عنوان InstaPay' : 'على رقم المحفظة',
              value: _method == PaymentMethod.instapay ? AppConfig.instapayAddress : AppConfig.walletNumber,
            ),
            const SizedBox(height: 8),
            Text('حوّل قبل ${arabicCutoff(order.payBy)}، قبل ما الأسبوع يبدأ.', style: text.bodySmall),
          ],
        ),
      ),
      RouteStep(
        isLast: true,
        marker: arabicDigits(3),
        active: _proof != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ارفع صورة التحويل', style: text.titleMedium),
            const SizedBox(height: 10),
            _ProofBox(proof: _proof, onTap: _sending ? null : _pick),
          ],
        ),
      ),
    ];
  }

  Future<void> _pick() async {
    final img = await ref.read(pickProofProvider)();
    if (img != null && mounted) setState(() => _proof = img);
  }

  Future<void> _submit(WeekOrder order) async {
    setState(() => _sending = true);
    try {
      await ref.read(ordersProvider.notifier).pay(orderId: order.id, method: _method, proof: _proof!);
      if (mounted) context.go('/done/${order.id}');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

/// One booked day; ✕ cancels it while cancelling is allowed.
class _DayLine extends StatelessWidget {
  const _DayLine({required this.label, this.detail, this.cancelKey, this.onCancel, this.cancelled = false});
  final String label;
  final String? detail;
  final Key? cancelKey;
  final VoidCallback? onCancel;
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MiaadColors.line)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: Text(
                cancelled ? '$label · ملغي' : label,
                style: text.titleSmall?.copyWith(
                  color: cancelled ? MiaadColors.muted : MiaadColors.ink,
                  decoration: cancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (detail != null) Text(detail!, style: text.bodySmall),
            if (cancelKey != null)
              IconButton(
                key: cancelKey,
                tooltip: 'إلغاء اليوم',
                icon: const Icon(Icons.close, color: MiaadColors.cancelled, size: 20),
                onPressed: onCancel,
              ),
          ],
        ),
      ),
    );
  }
}

/// Big tappable area for the transfer screenshot; shows it once picked.
class _ProofBox extends StatelessWidget {
  const _ProofBox({required this.proof, required this.onTap});
  final Uint8List? proof;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final img = proof;
    return Material(
      key: const Key('pick-proof'),
      color: img == null ? MiaadColors.ticket : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: img == null ? MiaadColors.ink : MiaadColors.paid, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: img == null
              ? const Column(
                  children: [
                    Icon(Icons.add_a_photo_outlined, size: 32, color: MiaadColors.ink),
                    SizedBox(height: 8),
                    Text(
                      'دوس هنا وارفع صورة التحويل',
                      style: TextStyle(color: MiaadColors.ink, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 2),
                    Text('من الاستوديو', style: TextStyle(color: MiaadColors.muted, fontSize: 12)),
                  ],
                )
              : Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        img,
                        key: const Key('proof-preview'),
                        height: 240,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, size: 48),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, color: MiaadColors.paid, size: 18),
                        SizedBox(width: 6),
                        Flexible(child: Text('الصورة جاهزة. دوس عليها لو عاوز تغيّرها.')),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton(this.value);
  final String value;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'نسخ',
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.copy, size: 18, color: MiaadColors.ink),
    onPressed: () {
      Clipboard.setData(ClipboardData(text: value));
      HapticFeedback.selectionClick();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('اتنسخ: $value')));
    },
  );
}

/// A value the student copies into their bank or wallet app.
class _CopyRow extends StatelessWidget {
  const _CopyRow({super.key, required this.label, required this.value, this.shown});
  final String label;
  final String value;
  final String? shown;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      padding: const EdgeInsetsDirectional.only(
        start: 16,
        end: 4,
        top: 10,
        bottom: 10,
      ).resolve(Directionality.of(context)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.bodySmall),
                Text(
                  shown ?? value,
                  textDirection: shown == null ? TextDirection.ltr : null,
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          _CopyButton(value),
        ],
      ),
    );
  }
}
