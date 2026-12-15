import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import 'ui.dart';

Color statusColor(OrderStatus s) => switch (s) {
  OrderStatus.paid => MiaadColors.paid,
  OrderStatus.pendingPayment || OrderStatus.paymentSubmitted => MiaadColors.pending,
  OrderStatus.cancelled => MiaadColors.cancelled,
};

/// The week's status as a dot and a word.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) => StatusText(label: status.label, color: statusColor(status));
}
