import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/repository.dart' show RepositoryException;
import '../data/admin_data.dart';
import '../data/money.dart';
import '../../widgets/ui.dart' show arabicClock;
import '../data/staff_session.dart';
import '../widgets/day_picker.dart';

/// Management sets the day's vehicles: how many leave from each start point
/// in the morning, and how many take students back at 2:30 and at 4:00.
/// Those vehicles are what "full" means on the bookings page and for late booking.
class FleetPlanScreen extends ConsumerStatefulWidget {
  const FleetPlanScreen({super.key});

  @override
  ConsumerState<FleetPlanScreen> createState() => _FleetPlanScreenState();
}

class _FleetPlanScreenState extends ConsumerState<FleetPlanScreen> {
  /// Edits not saved yet, for [_day]: "start zone id or return time" + kind → vehicles.
  Map<(String, String), int>? _draft;
  DateTime? _day;
  var _busy = false;

  static String _keyOf(FleetRow r) => r.startZoneId ?? r.returnTime!.name;

  Map<(String, String), int> _fromRows(List<FleetRow> rows) => {for (final r in rows) (_keyOf(r), r.kind): r.vehicles};

  List<FleetRow> _toRows(Map<(String, String), int> m) => [
    for (final e in m.entries)
      if (e.value > 0)
        (
          startZoneId: ReturnTime.values.any((t) => t.name == e.key.$1) ? null : e.key.$1,
          returnTime: ReturnTime.values.where((t) => t.name == e.key.$1).firstOrNull,
          kind: e.key.$2,
          vehicles: e.value,
        ),
  ];

  Future<void> _save(List<DateTime> days) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dayFleetProvider.notifier).save(days, _toRows(_draft!));
      messenger.showSnackBar(
        SnackBar(content: Text(days.length == 1 ? 'اتحفظت ✅' : 'اتحفظت لـ ${arabicDigits(days.length)} أيام ✅')),
      );
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Sets every day of the week to just enough vans for its paid bookings, and saves.
  Future<void> _fitWeek() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('العربيات على قد الطلاب'),
        content: const Text(
          'هنحسب عربيات كل يوم في الأسبوع على قد الحجوزات المدفوعة دلوقتي، ونحفظها مكان الخطة الحالية.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لأ')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('احسب واحفظ')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final options = ref.read(vehicleOptionsProvider);
    if (options.isEmpty) return;
    // The cheapest seat; with one vehicle type it's that type.
    final o = options.reduce((a, b) => a.dailyRate / a.seats <= b.dailyRate / b.seats ? a : b);
    final zones = ref.read(zonesProvider);
    final week = ref.read(weekBookingsProvider);
    final day = ref.read(selectedDayProvider);
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final days = operatingDays(bookableWeek(ref.read(clockProvider)()));
      for (final d in days) {
        final rows = fleetForRiders(
          zones: zones,
          riders: week.where((b) => b.date == d).toList(),
          kind: o.id,
          seats: o.seats,
        );
        await ref.read(dayFleetProvider.notifier).save([d], rows);
        if (d == day && mounted) setState(() => _draft = _fromRows(rows));
      }
      messenger.showSnackBar(SnackBar(content: Text('اتحفظت لـ ${arabicDigits(days.length)} أيام ✅')));
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(selectedDayProvider);
    final saved = ref.watch(dayFleetProvider)[day] ?? const <FleetRow>[];
    if (_day != day) {
      _day = day;
      _draft = _fromRows(saved);
    }
    final draft = _draft!;
    final dirty = !_sameMap(draft, _fromRows(saved));
    final options = ref.watch(vehicleOptionsProvider);
    final seatsByKind = ref.watch(seatsByKindProvider);
    final zones = ref.watch(zonesProvider);
    final starts = zones.where((z) => z.isStart).toList();
    final bookings = ref.watch(dayBookingsProvider);
    final text = Theme.of(context).textTheme;
    final showCosts = ref.watch(canProvider(Permission.viewFleetCosts));
    final rows = _toRows(draft);
    final morning = morningCheck(rows: rows, zones: zones, riders: bookings, seatsByKind: seatsByKind);
    final cost = vehiclesHired(rows).entries
        .fold<num>(0, (s, e) => s + e.value * (options.where((o) => o.id == e.key).firstOrNull?.dailyRate ?? 0));

    // One plain verdict per vehicle line: no vehicle, short, or seats to spare.
    String seatsLine(int riders, int seats) => seats == 0
        ? (riders == 0 ? 'مفيش طلبة ولا عربية' : 'مفيش عربية لسه · محتاجين ${arabicDigits(riders)} كرسي')
        : riders > seats
        ? '${arabicDigits(seats)} كرسي · ناقص ${arabicDigits(riders - seats)}'
        : '${arabicDigits(seats)} كرسي · فاضي ${arabicDigits(seats - riders)}';
    final way = morningPickups(rows: rows, zones: zones, riders: bookings, seatsByKind: seatsByKind);
    String stopsOf(Zone z) => z.stops.join('، ');

    Widget counter(String key, VehicleOption o) {
      final n = draft[(key, o.id)] ?? 0;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('less-$key-${o.id}'),
            tooltip: 'أقل',
            onPressed: n == 0 ? null : () => setState(() => draft[(key, o.id)] = n - 1),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Text('${arabicDigits(n)} ${o.name}', key: Key('count-$key-${o.id}')),
          IconButton(
            key: Key('more-$key-${o.id}'),
            tooltip: 'أكتر',
            onPressed: () => setState(() => draft[(key, o.id)] = n + 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      );
    }

    Widget line({
      required String title,
      required String subtitle,
      required String key,
      bool warn = false,
      String? extra,
    }) => Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                Text(subtitle, style: TextStyle(color: warn ? MiaadColors.cancelled : MiaadColors.muted)),
                if (extra != null) Text(extra, key: Key('pickups-$key'), style: text.bodySmall),
              ],
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [for (final o in options) counter(key, o)]),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('خطة العربيات')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const DayPicker(),
          const SizedBox(height: 16),
          if (options.isEmpty)
            const Text('مفيش أجرة عربيات متسجلة لسه. المالك يضيفها من صفحة الأسعار الأول.')
          else ...[
            Text(
              'الصبح · ${arabicDigits(bookings.length)} طالب',
              key: const Key('morning-total'),
              style: text.titleMedium,
            ),
            const SizedBox(height: 8),
            if (starts.isEmpty) const Text('حدد نقط البداية الأول من صفحة المحطات.'),
            for (final z in starts)
              () {
                final own = bookings.where((b) => b.zone.name == z.name).length;
                final seats = seatsOf(rows.where((r) => r.startZoneId == z.id), seatsByKind);
                final picks = way.pickups[z.id] ?? const {};
                final onWay = picks.values.fold(0, (a, b) => a + b);
                return line(
                  key: z.id,
                  title: '🚐 ${stopsOf(z)} (${arabicClock(z.departure)})',
                  subtitle: '${arabicDigits(own)} طالب بيركبوا من هنا · ${seatsLine(own, seats)}',
                  warn: own > seats,
                  extra: onWay == 0
                      ? null
                      : 'وفي الطريق بتاخد ${arabicDigits(onWay)}: '
                            '${picks.entries.map((e) => '${arabicDigits(e.value)} من ${e.key}').join(' · ')}'
                            ' · العربيات كده فيها ${arabicDigits(own + onWay)} طالب',
                );
              }(),
            for (final z in zones.where((z) => !z.isStart))
              for (final stop in {...z.stops, ...bookings.where((b) => b.zone.name == z.name).map((b) => b.stop)})
                () {
                  final n = bookings.where((b) => b.zone.name == z.name && b.stop == stop).length;
                  final from = [
                    for (final s in starts)
                      if ((way.pickups[s.id]?[stop] ?? 0) > 0)
                        '${arabicDigits(way.pickups[s.id]![stop]!)} في عربيات ${stopsOf(s)}',
                  ];
                  final left = way.unseated[stop] ?? 0;
                  return ListTile(
                    key: Key('stop-$stop'),
                    dense: true,
                    leading: const Icon(Icons.place_outlined),
                    title: Text('$stop (${arabicClock(z.departure)}) · ${arabicDigits(n)} طالب'),
                    subtitle: Text(
                      n == 0
                          ? 'مفيش حد من هنا'
                          : [...from, if (left > 0) '${arabicDigits(left)} مالهمش كرسي'].join(' · '),
                      style: TextStyle(color: left > 0 ? MiaadColors.cancelled : MiaadColors.muted),
                    ),
                  );
                }(),
            Card(
              key: const Key('morning-summary'),
              color: morning.short > 0 ? MiaadColors.cancelledBg : MiaadColors.paidBg,
              child: ListTile(
                title: Text(
                  morning.short > 0
                      ? 'الصبح ناقص ${arabicDigits(morning.short)} كرسي، زوّد عربية.'
                      : 'الصبح مكفّي: ${arabicDigits(morning.students)} طالب على ${arabicDigits(morning.seats)} كرسي.',
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('الرجوع · ${arabicDigits(bookings.length)} طالب', style: text.titleMedium),
            const SizedBox(height: 8),
            for (final t in ReturnTime.values.reversed)
              () {
                final riders = bookings.where((b) => b.returnTime == t).length;
                final seats = seatsOf(rows.where((r) => r.returnTime == t), seatsByKind);
                return line(
                  key: t.name,
                  title: 'رجوع ${t.label}',
                  subtitle: '${arabicDigits(riders)} طالب · ${seatsLine(riders, seats)}',
                  warn: riders > seats,
                );
              }(),
            if (showCosts) ...[
              const SizedBox(height: 8),
              Text('أجرة اليوم لمكتب السياحة: ${egp(cost)}', key: const Key('fleet-cost'), style: text.titleSmall),
              Text('عربية الصبح هي اللي بترجّع، فالعدد = الأكبر بين عربيات الصبح والرجوع.', style: text.bodySmall),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('save-fleet'),
                  onPressed: dirty && !_busy ? () => _save([day]) : null,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('احفظ اليوم'),
                ),
                OutlinedButton.icon(
                  key: const Key('fit-fleet-week'),
                  onPressed: _busy ? null : _fitWeek,
                  icon: const Icon(Icons.auto_fix_high_outlined),
                  label: const Text('العربيات على قد الطلاب لكل الأسبوع'),
                ),
                OutlinedButton.icon(
                  key: const Key('copy-fleet-week'),
                  onPressed: _busy ? null : () => _save(operatingDays(bookableWeek(ref.read(clockProvider)()))),
                  icon: const Icon(Icons.copy_all_outlined),
                  label: const Text('نفس العربيات لكل أيام الأسبوع'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static bool _sameMap(Map<(String, String), int> a, Map<(String, String), int> b) {
    bool sub(Map<(String, String), int> x, Map<(String, String), int> y) =>
        x.entries.every((e) => e.value == 0 || y[e.key] == e.value);
    return sub(a, b) && sub(b, a);
  }
}
