import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/money.dart';
import '../data/staff_session.dart';
import 'payments_review_screen.dart' show transfersToReviewProvider;

/// "لوحة التحكم": today at a glance + the week's bookings + latest alerts.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showMoney = ref.watch(canProvider(Permission.viewMoneyOnDashboard));
    final report = ref.watch(weeklyReportProvider);
    final refunds = ref.watch(refundsProvider);
    final openRefunds = refunds.where(
      (r) => r.status == RefundStatus.pending || r.status == RefundStatus.awaitingOwner,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('لوحة التحكم')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Wrap(
            runSpacing: 16,
            children: [
              _Stat(value: arabicDigits(report.studentDays), label: 'يوم محجوز ومدفوع الأسبوع ده'),
              _Stat(value: arabicDigits(openRefunds.length), label: 'استردادات مفتوحة'),
              if (ref.watch(transfersToReviewProvider).value case final p?) ...[
                _Stat(value: arabicDigits(p.transfers), label: 'تحويل مستني مراجعة'),
                _Stat(value: arabicDigits(p.unpaidOrders), label: 'حجز لسه مادفعش (${arabicDigits(p.unpaidDays)} يوم)'),
              ],
            ],
          ),
          const SizedBox(height: 24),
          _Panel(
            title: 'الأسبوع يوم بيوم',
            child: Wrap(
              runSpacing: 12,
              children: [
                for (final d in report.days)
                  _DayTile(label: arabicDayMonth(d.day), students: d.students, vehicles: d.vehicles, extra: d.extra),
              ],
            ),
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, c) {
              final chart = _Panel(
                title: 'عدد الطلاب كل يوم',
                child: SizedBox(
                  height: 220,
                  child: _LineChart(
                    labels: [for (final d in report.days) arabicWeekday(d.day)],
                    values: [for (final d in report.days) d.students],
                  ),
                ),
              );
              final alerts = _Panel(
                title: 'آخر التنبيهات',
                child: Column(
                  children: [
                    for (final r in openRefunds.take(3))
                      _Alert(
                        color: MiaadColors.cancelled,
                        text: 'استرداد ${egp(r.amount)} — ${r.studentName} (${r.reason.label})',
                      ),
                    if (ref.watch(transfersToReviewProvider).value case final p? when p.transfers > 0)
                      _Alert(
                        color: MiaadColors.info,
                        text: '${arabicDigits(p.transfers)} تحويل مستني مراجعة في صفحة الدفع',
                      ),
                    for (final d in report.days.where((d) => d.extra > 0).take(2))
                      _Alert(
                        color: MiaadColors.cancelled,
                        text: '${arabicDayMonth(d.day)}: خطة العربيات ناقصة ${arabicDigits(d.extra)} عربية',
                      ),
                    if (showMoney)
                      _Alert(color: MiaadColors.paid, text: 'هامش الأسبوع قبل المصاريف الثابتة: ${egp(report.margin)}'),
                  ],
                ),
              );
              if (c.maxWidth < 760) return Column(children: [chart, const SizedBox(height: 16), alerts]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: chart),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: alerts),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A big number and what it counts, with a line after it.
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 150),
      padding: const EdgeInsetsDirectional.only(end: 24),
      margin: const EdgeInsetsDirectional.only(end: 24),
      decoration: const BoxDecoration(
        border: BorderDirectional(end: BorderSide(color: MiaadColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: miaadDisplay.copyWith(fontSize: 48, height: 1.15)),
          Text(label, style: const TextStyle(color: MiaadColors.muted)),
        ],
      ),
    );
  }
}

/// One day of the week: students and vehicles booked.
class _DayTile extends StatelessWidget {
  const _DayTile({required this.label, required this.students, required this.vehicles, this.extra = 0});
  final String label;
  final int students;
  final int vehicles;

  /// Vans the seats need beyond the fleet plan.
  final int extra;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 130,
      padding: const EdgeInsetsDirectional.only(end: 12),
      margin: const EdgeInsetsDirectional.only(end: 12),
      decoration: const BoxDecoration(
        border: BorderDirectional(end: BorderSide(color: MiaadColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: MiaadColors.muted)),
          Text('${arabicDigits(students)} طالب', style: miaadDisplay.copyWith(fontSize: 24)),
          Text('${arabicDigits(vehicles)} عربية', style: const TextStyle(fontSize: 13)),
          if (extra > 0)
            Text(
              'الخطة ناقصة ${arabicDigits(extra)}',
              style: const TextStyle(fontSize: 12, color: MiaadColors.cancelled),
            ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Icon(Icons.circle, size: 10, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// Minimal line chart (no chart package): students per day.
class _LineChart extends StatelessWidget {
  const _LineChart({required this.labels, required this.values});
  final List<String> labels;
  final List<int> values;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: CustomPaint(size: Size.infinite, painter: _LinePainter(values)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final l in labels)
              Expanded(
                child: Text(
                  l,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: MiaadColors.muted),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values);
  final List<int> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final max = values.reduce((a, b) => a > b ? a : b).toDouble();
    final min = values.reduce((a, b) => a < b ? a : b).toDouble() * 0.9;
    final range = (max - min).abs() < 1 ? 1.0 : max - min;
    final step = size.width / values.length;
    // Right-to-left: the first day sits on the right like the labels row.
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(size.width - step * (i + 0.5), size.height - ((values[i] - min) / range) * (size.height - 16) - 8),
    ];

    final grid = Paint()
      ..color = MiaadColors.line
      ..strokeWidth = 1;
    for (var g = 0; g <= 3; g++) {
      final y = size.height * g / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    final area = Path.from(path)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = MiaadColors.ticket);
    canvas.drawPath(
      path,
      Paint()
        ..color = MiaadColors.ink
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    for (final p in points) {
      canvas.drawCircle(p, 5, Paint()..color = MiaadColors.amber);
      canvas.drawCircle(
        p,
        5,
        Paint()
          ..color = MiaadColors.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.values != values;
}
