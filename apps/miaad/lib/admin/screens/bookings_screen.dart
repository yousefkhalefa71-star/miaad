import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/admin_data.dart';
import '../data/money.dart';
import '../widgets/table_card.dart';
import '../widgets/day_picker.dart';

/// Paid bookings per day: by zone (morning) and by return time, with the
/// driver manifest for each zone.
class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final bookings = ref.watch(dayBookingsProvider);
    final text = Theme.of(context).textTheme;
    final early = bookings.where((b) => b.returnTime == ReturnTime.early).length;
    final earlyPlan = earlyReturnPlan(early);

    final report = ref.watch(weeklyReportProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الحجوزات')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('الأسبوع', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['اليوم', 'الطلاب', 'الحالة', 'الكراسي', ''],
            flex: const [1.5, 0.8, 1.4, 0.9, 1.1],
            rows: [
              for (final d in report.days)
                () {
                  final seats = d.plan.entries.fold(0, (s, e) => s + e.key.seats * e.value);
                  final free = seats - d.students;
                  return <Widget>[
                    Text(arabicDayMonth(d.day), style: d.day == day ? text.titleSmall : null),
                    Text(arabicDigits(d.students)),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: free <= 0
                          ? const _Pill('ممتلئة', MiaadColors.cancelled, MiaadColors.cancelledBg)
                          : _Pill(
                              'متبقي ${switch (free) {
                                1 => 'مكان واحد',
                                2 => 'مكانين',
                                <= 10 => '${arabicDigits(free)} أماكن',
                                _ => '${arabicDigits(free)} مكان',
                              }}',
                              MiaadColors.paid,
                              MiaadColors.paidBg,
                            ),
                    ),
                    Text('${arabicDigits(d.students)} / ${arabicDigits(seats)}'),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton(
                        onPressed: () => ref.read(selectedDayProvider.notifier).select(d.day),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 36)),
                        child: const Text('عرض اليوم'),
                      ),
                    ),
                  ];
                }(),
            ],
          ),
          const SizedBox(height: 24),
          const DayPicker(),
          const SizedBox(height: 24),
          Text('الذهاب — ${arabicDigits(bookings.length)} طالب', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['المنطقة', 'التحرك', 'الطلاب', 'رجوع ٢:٣٠', 'رجوع ٤:٠٠', 'الكشف'],
            flex: const [1.4, 1, 1, 1, 1, 1.2],
            rows: [
              for (final zone in ref.watch(zonesProvider))
                () {
                  final riders = bookings.where((b) => b.zone.name == zone.name).toList();
                  final e = riders.where((b) => b.returnTime == ReturnTime.early).length;
                  return <Widget>[
                    Text(zone.name),
                    Text(arabicDigits(zone.departure)),
                    Text(arabicDigits(riders.length)),
                    Text(arabicDigits(e)),
                    Text(arabicDigits(riders.length - e)),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: Key('manifest-${zone.name}'),
                        icon: const Icon(Icons.list_alt),
                        label: const Text('عرض'),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => _ManifestDialog(zone: zone, day: day, riders: riders),
                        ),
                      ),
                    ),
                  ];
                }(),
            ],
          ),
          const SizedBox(height: 24),
          Text('العودة', style: text.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text('٢:٣٠ — ${arabicDigits(early)} طالب'),
              subtitle: Text(
                earlyPlan.vehicles == 0
                    ? 'مش مكملين عربية — كلهم يرجعوا ٤:٠٠.'
                    : '${arabicDigits(earlyPlan.vehicles)} عربية كاملة تتحرك (${arabicDigits(earlyPlan.leaving)} طالب)، '
                          'و${arabicDigits(earlyPlan.waiting)} يستنوا ٤:٠٠.',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text('٤:٠٠ — ${arabicDigits(bookings.length - earlyPlan.leaving)} طالب'),
              subtitle: const Text('الميعاد الأساسي — كل اللي فاضل.'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.color, this.background);
  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
    ),
  );
}

class _ManifestDialog extends StatelessWidget {
  const _ManifestDialog({required this.zone, required this.day, required this.riders});
  final Zone zone;
  final DateTime day;
  final List<AdminBooking> riders;

  @override
  Widget build(BuildContext context) {
    final manifest = manifestText(zone: zone, day: day, riders: riders);
    return AlertDialog(
      title: Text('كشف ${zone.name} — ${arabicDayMonth(day)}'),
      content: SizedBox(width: 520, height: 480, child: SingleChildScrollView(child: SelectableText(manifest))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('قفل')),
        FilledButton.icon(
          key: const Key('copy-manifest'),
          icon: const Icon(Icons.copy),
          label: const Text('نسخ للواتساب'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: manifest));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتنسخ — الصقه في واتساب السواق')));
          },
        ),
      ],
    );
  }
}
