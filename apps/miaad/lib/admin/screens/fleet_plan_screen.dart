import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/admin_data.dart';
import '../data/money.dart';
import '../data/staff_session.dart';
import '../widgets/table_card.dart';
import '../widgets/day_picker.dart';

/// Friday screen (owner): paid students per zone → cheapest vehicles to order.
class FleetPlanScreen extends ConsumerWidget {
  const FleetPlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(dayBookingsProvider);
    final day = ref.watch(selectedDayProvider);
    final price = priceAt(ref.watch(pricesProvider), day)?.pricePerDay ?? 0;
    final planner = ref.watch(fleetPlannerProvider);
    if (planner == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('خطة العربيات')),
        body: const Center(child: Text('مفيش أجرة عربيات متسجلة لسه — المالك يضيفها الأول.')),
      );
    }
    final rows = [
      for (final zone in ref.watch(zonesProvider))
        () {
          final n = bookings.where((b) => b.zone.name == zone.name).length;
          return (zone, n, planner.cheapestFor(n));
        }(),
    ];
    final students = rows.fold(0, (s, r) => s + r.$2);
    final cost = rows.fold<num>(0, (s, r) => s + r.$3.cost);
    final revenue = students * price;
    final text = Theme.of(context).textTheme;
    // The operations manager plans vehicles; costs and profit stay with owners.
    final showCosts = ref.watch(canProvider(Permission.viewFleetCosts));
    final vehicles = rows.fold(0, (s, r) => s + r.$3.vehicleCount);

    return Scaffold(
      appBar: AppBar(title: const Text('خطة العربيات')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const DayPicker(),
          const SizedBox(height: 24),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _Stat('طلاب مدفوعين', arabicDigits(students)),
              _Stat('عربيات مطلوبة', arabicDigits(vehicles)),
              if (showCosts) ...[
                _Stat('تكلفة العربيات', egp(cost)),
                _Stat('الإيراد', egp(revenue)),
                _Stat('الربح قبل المصاريف الثابتة', egp(revenue - cost)),
              ],
            ],
          ),
          const SizedBox(height: 24),
          TableCard(
            columns: ['المنطقة', 'الطلاب', 'العربيات المقترحة', 'الكراسي', if (showCosts) 'التكلفة', 'تنبيه'],
            flex: [1.2, 0.8, 2, 0.8, if (showCosts) 1, 1.6],
            rows: [
              for (final (zone, n, plan) in rows)
                [
                  Text(zone.name),
                  Text(arabicDigits(n)),
                  Text(plan.vehicles.entries.map((e) => '${arabicDigits(e.value)} ${e.key.name}').join(' + ')),
                  Text(arabicDigits(plan.seats)),
                  if (showCosts) Text(egp(plan.cost)),
                  n > 0 && n * price < plan.cost
                      ? Text(
                          showCosts ? 'تحت نقطة التعادل — قرار التشغيل' : 'عدد قليل — راجع الدمج',
                          style: text.bodySmall?.copyWith(color: MiaadColors.cancelled),
                        )
                      : const SizedBox.shrink(),
                ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'الاقتراح بيختار أرخص خليط عربيات يكفي طلاب كل منطقة. مدير التشغيل يقدر يغيّره '
            '(مثلًا لو الأتوبيس مش بيدخل شوارع المنطقة).',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
          ],
        ),
      ),
    ),
  );
}
