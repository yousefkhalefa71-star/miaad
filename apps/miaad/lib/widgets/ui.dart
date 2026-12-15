import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/trips.dart';

/// Status as a coloured dot and a word: "● مؤكد".
class StatusText extends StatelessWidget {
  const StatusText({super.key, required this.label, required this.color, this.large = false, this.stacked = false});

  factory StatusText.forTrip(TripStatus s, {bool large = false, bool stacked = false}) => StatusText(
    label: s.label,
    color: switch (s) {
      TripStatus.confirmed => MiaadColors.paid,
      TripStatus.underReview || TripStatus.awaitingPayment => MiaadColors.pending,
      TripStatus.done => MiaadColors.muted,
      TripStatus.cancelled => MiaadColors.cancelled,
    },
    large: large,
    stacked: stacked,
  );

  final String label;
  final Color color;
  final bool large;

  /// Dot above the word, centred: for narrow places like the ticket stub.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final dot = large ? 10.0 : 8.0;
    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dot,
            height: dot,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12, height: 1.3),
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: dot,
          height: dot,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: large ? 8 : 6),
        Flexible(
          child: Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: large ? 16 : 13),
          ),
        ),
      ],
    );
  }
}

/// "ميعاد" in the display face.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 26, this.color = MiaadColors.amber});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    'ميعاد',
    style: miaadDisplay.copyWith(fontSize: size, color: color, height: 1.1),
  );
}

/// A paper ticket: the main part, a dashed tear line with two notches, and a stub.
/// [outlined] draws an empty ticket (no trip yet).
class Ticket extends StatelessWidget {
  const Ticket({
    super.key,
    required this.body,
    required this.stub,
    this.outlined = false,
    this.onTap,
    this.stubWidth = 92,
  });
  final Widget body;
  final Widget stub;
  final bool outlined;
  final VoidCallback? onTap;
  final double stubWidth;

  @override
  Widget build(BuildContext context) {
    final shape = TicketBorder(stubWidth: stubWidth, outlined: outlined);
    return Material(
      color: outlined ? MiaadColors.page : MiaadColors.ticket,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        customBorder: shape,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 16, 18), child: body),
              ),
              const SizedBox(width: 1, child: CustomPaint(painter: _DashPainter(vertical: true))),
              SizedBox(
                width: stubWidth - 1,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18), child: stub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rounded rectangle with two half-circle notches where the stub tears off.
class TicketBorder extends ShapeBorder {
  const TicketBorder({required this.stubWidth, this.outlined = false});
  final double stubWidth;
  final bool outlined;
  static const _radius = 16.0;
  static const _notch = 10.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    // The stub sits at the end side: on the left in Arabic.
    final x = textDirection == TextDirection.rtl ? rect.left + stubWidth : rect.right - stubWidth;
    final body = Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(_radius)));
    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(x, rect.top), radius: _notch))
      ..addOval(Rect.fromCircle(center: Offset(x, rect.bottom), radius: _notch));
    return Path.combine(PathOperation.difference, body, notches);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (!outlined) return;
    canvas.drawPath(
      getOuterPath(rect.deflate(0.75), textDirection: textDirection),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = MiaadColors.line,
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter({this.vertical = false});
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = MiaadColors.ink.withValues(alpha: 0.25)
      ..strokeWidth = 1.2;
    final length = vertical ? size.height : size.width;
    for (var d = 14.0; d < length - 14; d += 9) {
      final a = vertical ? Offset(size.width / 2, d) : Offset(d, size.height / 2);
      final b = vertical ? Offset(size.width / 2, d + 5) : Offset(d + 5, size.height / 2);
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// The route as dots on a line, start to academy, with the student's stop in amber.
/// Arabic reads it right to left, like the road.
class RouteDots extends StatelessWidget {
  const RouteDots({super.key, required this.count, required this.mine});

  /// Stops on the route (the academy is added as the last dot).
  final int count;

  /// Index of the student's stop.
  final int mine;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 18,
      child: CustomPaint(
        size: Size.infinite,
        painter: _RouteDotsPainter(count: count, mine: mine, rtl: Directionality.of(context) == TextDirection.rtl),
      ),
    );
  }
}

class _RouteDotsPainter extends CustomPainter {
  _RouteDotsPainter({required this.count, required this.mine, required this.rtl});
  final int count;
  final int mine;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final n = count + 1;
    final y = size.height / 2;
    const pad = 9.0;
    double xAt(int i) {
      final t = n == 1 ? 0.0 : i / (n - 1);
      final x = pad + t * (size.width - 2 * pad);
      return rtl ? size.width - x : x;
    }

    final line = Paint()
      ..color = MiaadColors.ink.withValues(alpha: 0.3)
      ..strokeWidth = 2;
    final ridden = Paint()
      ..color = MiaadColors.ink
      ..strokeWidth = 2.5;
    canvas.drawLine(Offset(xAt(0), y), Offset(xAt(n - 1), y), line);
    canvas.drawLine(Offset(xAt(mine), y), Offset(xAt(n - 1), y), ridden);
    for (var i = 0; i < n; i++) {
      final c = Offset(xAt(i), y);
      if (i == mine) {
        canvas.drawCircle(c, 8, Paint()..color = MiaadColors.amber);
        canvas.drawCircle(
          c,
          8,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = MiaadColors.ink,
        );
      } else if (i == n - 1) {
        canvas.drawCircle(c, 6, Paint()..color = MiaadColors.ink);
      } else {
        canvas.drawCircle(c, 4, Paint()..color = i < mine ? MiaadColors.line : MiaadColors.ink);
      }
    }
  }

  @override
  bool shouldRepaint(_RouteDotsPainter old) => old.count != count || old.mine != mine || old.rtl != rtl;
}

/// One stop on a vertical route: a dot (or number) on a line, then [child].
/// Used for the pickup-point picker and for the three payment steps.
class RouteStep extends StatelessWidget {
  const RouteStep({
    super.key,
    required this.child,
    this.isFirst = false,
    this.isLast = false,
    this.active = false,
    this.marker,
    this.onTap,
    this.selected,
  });
  final Widget child;
  final bool isFirst;
  final bool isLast;

  /// Amber dot: the student's stop, or the current step.
  final bool active;

  /// Text inside the dot (a step number); null for a plain stop dot.
  final String? marker;
  final VoidCallback? onTap;

  /// For pickers: announced to screen readers as selected / not selected.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final size = marker != null ? 26.0 : (active ? 18.0 : 12.0);
    final rail = SizedBox(
      width: 30,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            top: isFirst ? 22 : 0,
            bottom: isLast ? null : 0,
            child: Align(
              alignment: Alignment.topCenter,
              child: Container(width: 2, height: isLast ? 22 : double.infinity, color: MiaadColors.line),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 22 - size / 2),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? MiaadColors.amber : (marker != null ? MiaadColors.ink : Colors.white),
                border: Border.all(color: MiaadColors.ink, width: active || marker != null ? 2 : 1.6),
              ),
              child: marker == null
                  ? null
                  : Text(
                      marker!,
                      style: TextStyle(
                        color: active ? MiaadColors.ink : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
    final row = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          rail,
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 10, bottom: isLast ? 6 : 18),
              child: child,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10), child: row),
    );
  }
}

/// A day on the booking strip. Choosing it punches a hole in it, like a conductor's punch.
class PunchDay extends StatelessWidget {
  const PunchDay({
    super.key,
    required this.weekday,
    required this.day,
    required this.selected,
    required this.onTap,
    this.note,
  });
  final String weekday;
  final String day;
  final bool selected;

  /// Null when the day can't be booked (past, full or already booked).
  final VoidCallback? onTap;

  /// Small text under the number: "محجوز", "زحمة".
  final String? note;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final fg = selected ? Colors.white : (enabled ? MiaadColors.ink : MiaadColors.muted);
    void tap() {
      HapticFeedback.selectionClick();
      onTap!();
    }

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: '$weekday $day${note == null ? '' : '، $note'}',
      onTap: enabled ? tap : null,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: still ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (context, t, _) {
          final shape = _PunchBorder(hole: 6 * t.clamp(0, 1.2));
          return Material(
            color: Color.lerp(enabled ? Colors.white : MiaadColors.page, MiaadColors.ink, t.clamp(0, 1)),
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: enabled ? tap : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // "الخميس" must fit a 50px tile on small phones.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        weekday,
                        maxLines: 1,
                        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ),
                    Text(day, style: miaadDisplay.copyWith(fontSize: 26, color: fg, height: 1.25)),
                    Text(
                      note ?? '',
                      maxLines: 1,
                      style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 10, height: 1.2),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Rounded tile with a round hole near the top once punched; unpunched it shows a faint ring.
class _PunchBorder extends ShapeBorder {
  const _PunchBorder({required this.hole});
  final double hole;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => this;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final tile = Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    if (hole <= 0.5) return tile;
    final c = Offset(rect.center.dx, rect.top + 9);
    return Path.combine(PathOperation.difference, tile, Path()..addOval(Rect.fromCircle(center: c, radius: hole)));
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = MiaadColors.line;
    canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(0.5), const Radius.circular(12)), edge);
    if (hole <= 0.5) canvas.drawCircle(Offset(rect.center.dx, rect.top + 9), 5, edge);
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
        Icon(icon, size: 20, color: MiaadColors.ink),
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

/// A notice line: a coloured bar on the start side, an icon and the text.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.text,
    this.icon = Icons.campaign_outlined,
    this.color = MiaadColors.cancelled,
    this.background = Colors.white,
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
      shape: BorderDirectional(start: BorderSide(color: color, width: 3)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 10, 12),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(color: MiaadColors.ink, fontWeight: FontWeight.w500, height: 1.5),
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
