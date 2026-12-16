import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/models.dart';
import '../data/providers.dart';

/// Before the Thursday cutoff, and not while a transfer is under review.
bool canCancelDays(WeekOrder order, DateTime now) =>
    now.isBefore(weeklyCutoff(order.weekStart)) &&
    order.status != OrderStatus.paymentSubmitted &&
    order.status != OrderStatus.cancelled;

/// Asks, then cancels one day. Returns true if it was cancelled.
Future<bool> confirmAndCancelDay(BuildContext context, WidgetRef ref, WeekOrder order, DateTime date) async {
  final paid = order.status == OrderStatus.paid;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('تلغي يوم ${arabicDayMonth(date)}؟'),
      content: Text(paid ? 'هيرجعلك ${egp(order.unitPrice)} على نفس طريقة الدفع.' : 'اليوم هيتشال من حجزك.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لأ، سيبه')),
        FilledButton(
          key: const Key('confirm-cancel'),
          style: FilledButton.styleFrom(backgroundColor: MiaadColors.cancelled, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('الغي اليوم'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  try {
    await ref.read(ordersProvider.notifier).cancelDay(orderId: order.id, date: date);
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    }
    return false;
  }
}
