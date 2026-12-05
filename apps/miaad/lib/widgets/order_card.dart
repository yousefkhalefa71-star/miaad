import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/models.dart';

Color statusColor(OrderStatus s) => switch (s) {
  OrderStatus.paid => MiaadColors.paid,
  OrderStatus.pendingPayment || OrderStatus.paymentSubmitted => MiaadColors.pending,
  OrderStatus.cancelled => MiaadColors.cancelled,
};

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(
        status.label,
        style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );
  }
}

class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order, this.onTap});
  final WeekOrder order;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('أسبوع ${arabicShortDate(order.weekStart)}', style: text.titleMedium)),
                  StatusChip(order.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(order.days.map((d) => arabicWeekday(d.date)).join(' · ')),
              const SizedBox(height: 4),
              Text(
                '${order.stop.name} — ${order.stop.zoneName} · تحرك ${arabicDigits(order.stop.departure)}',
                style: text.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(egp(order.total), style: text.titleMedium),
                  const Spacer(),
                  Text(order.referenceCode, style: text.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
