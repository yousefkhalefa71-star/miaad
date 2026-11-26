import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/trips.dart';

/// Rounded status pill: "مؤكد", "في انتظار الدفع", …
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    required this.background,
    this.icon,
    this.large = false,
  });

  factory StatusPill.forTrip(TripStatus s, {bool large = false}) => switch (s) {
    TripStatus.confirmed => StatusPill(
      label: s.label,
      color: MiaadColors.paid,
      background: MiaadColors.paidBg,
      icon: Icons.check_circle,
      large: large,
    ),
    TripStatus.underReview || TripStatus.awaitingPayment => StatusPill(
      label: s.label,
      color: MiaadColors.pending,
      background: MiaadColors.pendingBg,
      icon: Icons.schedule,
      large: large,
    ),
    TripStatus.done => StatusPill(
      label: s.label,
      color: MiaadColors.muted,
      background: const Color(0xFFEDEFF3),
      large: large,
    ),
    TripStatus.cancelled => StatusPill(
      label: s.label,
      color: MiaadColors.cancelled,
      background: MiaadColors.cancelledBg,
      large: large,
    ),
  };

  final String label;
  final Color color;
  final Color background;
  final IconData? icon;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 20 : 12, vertical: large ? 12 : 6),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(24)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null && large) ...[Icon(icon, color: color, size: 22), const SizedBox(width: 8)],
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: large ? 17 : 13),
          ),
        ],
      ),
    );
  }
}

/// Icon + small label + bold value, the building block of the trip cards.
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.value, this.label});
  final IconData icon;
  final String? label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: MiaadColors.navy),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label != null) Text(label!, style: text.bodySmall),
              Text(value, style: text.titleSmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// Soft coloured banner for notices (pink alert / light-yellow hint).
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.text,
    this.icon = Icons.campaign_outlined,
    this.color = MiaadColors.cancelled,
    this.background = MiaadColors.cancelledBg,
    this.onTap,
  });
  final String text;
  final IconData icon;
  final Color color;
  final Color background;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: MiaadColors.navy, fontWeight: FontWeight.w600, height: 1.4),
                ),
              ),
              if (onTap != null) const Icon(Icons.chevron_left, color: MiaadColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// White rounded panel used across screens.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// "٨:٠٠ ص" from "08:00".
String arabicClock(String hhmm) {
  final parts = hhmm.split(':');
  final h = int.parse(parts[0]);
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '${arabicDigits(h12)}:${arabicDigits(parts[1])} ${h < 12 ? 'ص' : 'م'}';
}
