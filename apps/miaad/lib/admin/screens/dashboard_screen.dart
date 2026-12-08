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
            spacing: 16,
            runSpacing: 16,
            children: [
              _StatCard(
                icon: Icons.check_circle_rounded,
                color: MiaadColors.pending,
                background: MiaadColors.pendingBg,
                value: arabicDigits(report.studentDays),
                label: 'يوم محجوز ومدفوع الأسبوع ده',
              ),
              _StatCard(
                icon: Icons.hourglass_top_rounded,
                color: const Color(0xFF7A4FD0),
                background: const Color(0xFFF0EAFB),
                value: arabicDigits(openRefunds.length),
                label: 'استردادات مفتوحة',
              ),
            ],
          ),
          const SizedBox(height: 24),
          _Panel(
            title: 'الأسبوع يوم بيوم',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final d in report.days)
                  _DayTile(
                    label: arabicDayMonth(d.day),
                    students: d.students,
                    vehicles: d.vehicles,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, c) {
              final chart = _Panel(
                title: 'تقرير الحجوزات الأسبوعي',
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
                    if (ref.watch(transfersToReviewProvider).value case final n? when n > 0)
                      _Alert(color: MiaadColors.info, text: '${arabicDigits(n)} تحويل مستني مراجعة في صفحة الدفع'),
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

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.background,
    required this.value,
    required this.label,
  });
  final IconData icon;
  final Color color;
  final Color background;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 200,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          Icon(icon, color: color, size: 34),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: MiaadColors.navy),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: MiaadColors.muted),
          ),
        ],
      ),
    );
  }
}

/// One day of the week: students and vehicles booked.
class _DayTile extends StatelessWidget {
  const _DayTile({required this.label, required this.students, required this.vehicles});
  final String label;
  final int students;
  final int vehicles;

  @override
  Widget build(BuildContext context) {
    return Container(
        width: 150,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: MiaadColors.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: MiaadColors.navy)),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.groups_rounded, size: 18, color: MiaadColors.paid),
                const SizedBox(width: 6),
                Flexible(child: Text('${arabicDigits(students)} طالب')),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.directions_bus_rounded, size: 18, color: MiaadColors.info),
                const SizedBox(width: 6),
                Flexible(child: Text('${arabicDigits(vehicles)} عربية')),
              ],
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
      ..color = MiaadColors.border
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
    canvas.drawPath(area, Paint()..color = MiaadColors.info.withValues(alpha: 0.12));
    canvas.drawPath(
      path,
      Paint()
        ..color = MiaadColors.info
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );
    for (final p in points) {
      canvas.drawCircle(p, 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        p,
        4.5,
        Paint()
          ..color = MiaadColors.info
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.values != values;
}
