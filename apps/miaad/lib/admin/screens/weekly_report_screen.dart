import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/money.dart';
import '../widgets/table_card.dart';

/// Owner's weekly close: what came in, what goes back, what we owe the operator.
class WeeklyReportScreen extends ConsumerWidget {
  const WeeklyReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(weeklyReportProvider);
    final days = operatingDays(report.weekStart);
    final text = Theme.of(context).textTheme;
    final live = ref.watch(isLiveProvider);
    final load = live ? ref.watch(liveWeekProvider) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text('الكشف الأسبوعي — ${arabicShortDate(days.first)} إلى ${arabicShortDate(days.last)}'),
        actions: [
          if (live)
            IconButton(
              key: const Key('reload-report'),
              tooltip: 'حدّث',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(liveWeekProvider),
            ),
          TextButton.icon(
            key: const Key('copy-csv'),
            icon: const Icon(Icons.table_view),
            label: const Text('انسخ CSV'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: report.toCsv()));
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('اتنسخ — الصقه في Excel أو Google Sheets')));
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (load?.isLoading ?? false) const LinearProgressIndicator(),
          if (load?.error case final e?)
            Text(messageForRpcError('$e'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Wrap(
            spacing: 24,
            runSpacing: 16,
            children: [
              _Stat('صافي المحصّل', egp(report.netCollected)),
              _Stat('مستحق المكتب', egp(report.operatorCost)),
              _Stat('استردادات لسه هترجع', egp(report.refundsOutstanding)),
              _Stat('الهامش قبل المصاريف الثابتة', egp(report.margin), highlight: true),
            ],
          ),
          const SizedBox(height: 24),
          Text('التحصيل حسب طريقة الدفع', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['الطريقة', 'المبلغ', 'النسبة'],
            flex: const [1.4, 1, 1],
            rows: [
              for (final m in [PaymentMethod.instapay, PaymentMethod.wallet, PaymentMethod.cash])
                [
                  Text(m.label),
                  Text(egp(report.collectedByMethod[m] ?? 0)),
                  Text(
                    report.collected == 0
                        ? '—'
                        : '${arabicDigits(((report.collectedByMethod[m] ?? 0) * 100 / report.collected).round())}٪',
                  ),
                ],
            ],
          ),
          const SizedBox(height: 24),
          Text('تسوية مكتب السياحة (أجرة اليوم × العربيات)', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['اليوم', 'الطلاب', 'العربيات', 'مستحق المكتب', 'الإيراد'],
            flex: const [1.5, 0.8, 2, 1.1, 1.1],
            rows: [
              for (final d in report.days)
                [
                  Text(arabicDayMonth(d.day)),
                  Text(arabicDigits(d.students)),
                  Text(d.plan.entries.map((e) => '${arabicDigits(e.value)} ${e.key.name}').join(' + ')),
                  Text(egp(d.operatorCost)),
                  Text(egp(d.revenue)),
                ],
              [
                Text('الإجمالي', style: text.titleSmall),
                Text(arabicDigits(report.studentDays), style: text.titleSmall),
                Text(
                  report.vehiclesByType.entries.map((e) => '${arabicDigits(e.value)} ${e.key.name}').join(' + '),
                  style: text.titleSmall,
                ),
                Text(egp(report.operatorCost), style: text.titleSmall),
                Text(egp(report.revenue), style: text.titleSmall),
              ],
            ],
          ),
          const SizedBox(height: 24),
          Text('الاستردادات', style: text.titleMedium),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(title: const Text('اترجّعت'), trailing: Text(egp(report.refundsPaidOut))),
                ListTile(
                  title: const Text('لسه مطلوب ترجيعها (أو مستنية موافقة)'),
                  trailing: Text(egp(report.refundsOutstanding)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'العربيات هنا من "خطة العربيات" اللي الإدارة حددتها لكل يوم. الهامش قبل المصاريف الثابتة '
            '(السيرفر، الرسايل، الإدارة) وقبل عمولة بوابة الدفع.',
            style: text.bodySmall,
          ),
          if (live)
            Text(
              'صافي المحصّل = التحويلات والكاش المؤكدين لحجوزات الأسبوع ده، ناقص اللي اترجّع. '
              'الإيراد = الحجوزات اللي لسه قايمة. الأجرة من صفحة الأسعار.',
              style: text.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// A label over a big amount; the margin gets an amber line under it.
class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.highlight = false});
  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 180),
      padding: const EdgeInsetsDirectional.only(end: 24),
      decoration: const BoxDecoration(
        border: BorderDirectional(end: BorderSide(color: MiaadColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: miaadDisplay.copyWith(fontSize: 32, height: 1.25)),
          if (highlight) Container(width: 48, height: 3, color: MiaadColors.amber),
        ],
      ),
    );
  }
}
