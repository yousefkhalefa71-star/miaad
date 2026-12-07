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
  var _method = PaymentMethod.cash;
  var _sending = false;

  String _slotLabel(String id) {
    final slot = ref.read(returnSlotsProvider).value?.where((s) => s.id == id).firstOrNull;
    if (slot == null) return '';
    return slot.requiresFullVehicle ? '${slot.label} (لو كملت)' : slot.label;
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

    return Scaffold(
      appBar: AppBar(title: const Text('حجز الأسبوع والدفع')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الأسبوع: ${arabicShortDate(days.first)} – ${arabicShortDate(days.last)}',
                        style: text.titleSmall,
                      ),
                    ),
                    StatusChip(order.status),
                  ],
                ),
                const SizedBox(height: 12),
                InfoRow(
                  icon: Icons.location_on,
                  label: 'نقطة الركوب:',
                  value: '${order.stop.name} — ${order.stop.zoneName}',
                ),
                const SizedBox(height: 10),
                InfoRow(icon: Icons.schedule, label: 'ميعاد التحرك:', value: arabicClock(order.stop.departure)),
                const SizedBox(height: 10),
                InfoRow(icon: Icons.tag, label: 'كود الحجز:', value: order.referenceCode),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                for (final d in order.days)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const Icon(Icons.event_available, color: MiaadColors.paid, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(arabicDayMonth(d.date), style: text.titleSmall),
                              Text('رجوع ${_slotLabel(d.returnSlotId)}', style: text.bodySmall),
                            ],
                          ),
                        ),
                        Text(egp(order.unitPrice), style: text.titleSmall),
                        if (canCancel)
                          IconButton(
                            key: Key('cancel-${d.date.weekday}'),
                            tooltip: 'إلغاء اليوم',
                            icon: const Icon(Icons.close, color: MiaadColors.cancelled),
                            onPressed: () => confirmAndCancelDay(context, ref, order, d.date),
                          ),
                      ],
                    ),
                  ),
                for (final d in order.cancelledDays)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        const Icon(Icons.event_busy, color: MiaadColors.muted, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            arabicDayMonth(d.date),
                            style: text.bodyMedium?.copyWith(
                              decoration: TextDecoration.lineThrough,
                              color: MiaadColors.muted,
                            ),
                          ),
                        ),
                        const Text('ملغي', style: TextStyle(color: MiaadColors.muted)),
                      ],
                    ),
                  ),
                const Divider(height: 20),
                Row(
                  children: [
                    Text('الإجمالي', style: text.titleSmall),
                    const Spacer(),
                    Text(egp(order.total), style: text.titleLarge),
                  ],
                ),
              ],
            ),
          ),
          if (order.refundDue > 0) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              icon: Icons.undo,
              color: MiaadColors.info,
              background: MiaadColors.infoBg,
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
          if (order.status == OrderStatus.pendingPayment) _payForm(order, text),
          if (order.status == OrderStatus.paymentSubmitted)
            const NoticeBanner(
              icon: Icons.hourglass_top,
              color: MiaadColors.pending,
              background: MiaadColors.pendingBg,
              text: 'وصلتنا صورة التحويل. هنراجعها ونأكد الدفع ونبعتلك رسالة واتساب.',
            ),
          if (order.status == OrderStatus.paid)
            const NoticeBanner(
              icon: Icons.verified,
              color: MiaadColors.paid,
              background: MiaadColors.paidBg,
              text: 'مدفوع ومؤكد — كرسيك محجوز.',
            ),
        ],
      ),
    );
  }

  Widget _payForm(WeekOrder order, TextTheme text) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('ادفع ${egp(order.total)} قبل ${arabicCutoff(order.payBy)}', style: text.titleMedium),
        const SizedBox(height: 12),
        SegmentedButton<PaymentMethod>(
          segments: const [
            ButtonSegment(
              value: PaymentMethod.cash,
              label: Text('كاش', key: Key('method-cash')),
            ),
            ButtonSegment(
              value: PaymentMethod.instapay,
              label: Text('InstaPay', key: Key('method-instapay')),
            ),
            ButtonSegment(
              value: PaymentMethod.wallet,
              label: Text('محفظة', key: Key('method-wallet')),
            ),
          ],
          selected: {_method},
          onSelectionChanged: (v) => setState(() => _method = v.first),
          showSelectedIcon: false,
        ),
        const SizedBox(height: 12),
        if (_method == PaymentMethod.cash)
          Text(
            'ادفع ${egp(order.total)} كاش لـ${AppConfig.cashCollector} قبل ${arabicCutoff(order.payBy)}، '
            'وقوله كود الحجز ده. الحجز هيتأكد أول ما يسجّل الفلوس، وهيوصلك إشعار.',
            key: const Key('cash-instructions'),
            style: text.bodyMedium,
          )
        else
          _CopyRow(
            key: const Key('pay-destination'),
            label: _method == PaymentMethod.instapay ? 'حوّل على عنوان InstaPay' : 'حوّل على رقم المحفظة',
            value: _method == PaymentMethod.instapay ? AppConfig.instapayAddress : AppConfig.walletNumber,
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: MiaadColors.infoBg, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _method == PaymentMethod.cash ? 'كود الحجز' : 'اكتب الكود ده في ملاحظة التحويل',
                      style: text.bodySmall,
                    ),
                    Text(order.referenceCode, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'نسخ',
                icon: const Icon(Icons.copy, color: MiaadColors.navy),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: order.referenceCode));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتنسخ')));
                },
              ),
            ],
          ),
        ),
        if (_method != PaymentMethod.cash) ...[
          const SizedBox(height: 12),
          if (_proof case final img?)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                img,
                key: const Key('proof-preview'),
                height: 220,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, size: 48),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('pick-proof'),
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_proof == null ? 'ارفع صورة التحويل (سكرين شوت)' : 'غيّر الصورة'),
            onPressed: _sending ? null : _pick,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('submit-payment'),
            onPressed: _sending || _proof == null ? null : () => _submit(order),
            child: const Text('حوّلت — ابعت الصورة'),
          ),
        ],
      ],
    ),
  );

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

/// A value the student copies into their bank or wallet app.
class _CopyRow extends StatelessWidget {
  const _CopyRow({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: MiaadColors.navy.withValues(alpha: 0.15)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.bodySmall),
                Text(
                  value,
                  textDirection: TextDirection.ltr,
                  style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'نسخ',
            icon: const Icon(Icons.copy, color: MiaadColors.navy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتنسخ')));
            },
          ),
        ],
      ),
    );
  }
}
