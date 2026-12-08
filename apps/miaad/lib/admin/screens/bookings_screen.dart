import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/repository.dart' show RepositoryException;
import '../data/admin_data.dart';
import '../data/money.dart';
import '../data/staff_session.dart';
import '../widgets/table_card.dart';
import '../widgets/day_picker.dart';

/// Paid bookings per day against the vehicles management set ("خطة العربيات"):
/// by pickup point in the morning and by return time, with the driver manifests.
class BookingsScreen extends ConsumerWidget {
  const BookingsScreen({super.key});

  /// The day details below the week table; "عرض اليوم" scrolls to them.
  static final _dayDetails = GlobalKey();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final bookings = ref.watch(dayBookingsProvider);
    final week = ref.watch(weekBookingsProvider);
    final fleet = ref.watch(dayFleetProvider);
    final seatsByKind = ref.watch(seatsByKindProvider);
    final zones = ref.watch(zonesProvider);
    final text = Theme.of(context).textTheme;
    final dayRows = fleet[day] ?? const <FleetRow>[];

    return Scaffold(
      appBar: AppBar(title: const Text('إدارة الحجوزات')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('الأسبوع', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['اليوم', 'الطلاب', 'الحالة', ''],
            flex: const [1.5, 0.8, 1.8, 1.1],
            rows: [
              for (final d in operatingDays(bookableWeek(ref.watch(clockProvider)())))
                () {
                  final riders = week.where((b) => b.date == d).toList();
                  final rows = fleet[d] ?? const <FleetRow>[];
                  return <Widget>[
                    Text(arabicDayMonth(d), style: d == day ? text.titleSmall : null),
                    Text(arabicDigits(riders.length)),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _dayStatus(
                        rows.isEmpty
                            ? null
                            : morningCheck(rows: rows, zones: zones, riders: riders, seatsByKind: seatsByKind),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton(
                        onPressed: () {
                          ref.read(selectedDayProvider.notifier).select(d);
                          if (_dayDetails.currentContext case final c?) {
                            Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300));
                          }
                        },
                        style: d == day
                            ? OutlinedButton.styleFrom(
                                minimumSize: const Size(64, 36),
                                backgroundColor: MiaadColors.infoBg,
                              )
                            : OutlinedButton.styleFrom(minimumSize: const Size(64, 36)),
                        child: Text(d == day ? 'معروض تحت' : 'عرض اليوم'),
                      ),
                    ),
                  ];
                }(),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'الكراسي جاية من عدد العربيات اللي الإدارة حددته في "خطة العربيات". '
            'الحجز قبل قفل الخميس مفتوح؛ بعد القفل بيتقبل بس لو فيه كرسي فاضي.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 24),
          DayPicker(key: _dayDetails),
          const SizedBox(height: 24),
          Text('الذهاب — ${arabicDigits(bookings.length)} طالب', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['المحطة', 'التحرك', 'الطلاب', 'الكشف'],
            flex: const [2, 1, 1, 1.2],
            rows: [
              for (final zone in zones)
                () {
                  final riders = bookings.where((b) => b.zone.name == zone.name).toList();
                  return <Widget>[
                    Text('${zone.stops.join('، ')}${zone.isStart ? ' 🚐' : ''}'),
                    Text(arabicDigits(zone.departure)),
                    Text(arabicDigits(riders.length)),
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
          const SizedBox(height: 4),
          Text('🚐 نقطة بداية: العربيات بتطلع منها، والباقي بيركب في الكراسي الفاضية.', style: text.bodySmall),
          const SizedBox(height: 24),
          Text('الرجوع', style: text.titleMedium),
          const SizedBox(height: 8),
          for (final t in ReturnTime.values.reversed)
            _ReturnCard(
              time: t,
              riders: bookings.where((b) => b.returnTime == t).toList(),
              seats: dayRows.any((r) => r.returnTime == t)
                  ? seatsOf(dayRows.where((r) => r.returnTime == t), seatsByKind)
                  : null,
            ),
        ],
      ),
    );
  }

  /// Null check = management hasn't set the day's vehicles yet.
  static Widget _dayStatus(({int seats, int students, int freeForOthers, int others, int short})? c) {
    if (c == null) return const _Pill('العربيات لسه متحددتش', MiaadColors.pending, MiaadColors.pendingBg);
    if (c.short > 0) {
      return _Pill('ناقص ${arabicDigits(c.short)} كرسي', MiaadColors.cancelled, MiaadColors.cancelledBg);
    }
    final free = c.seats - c.students;
    return _Pill(
      free == 0 ? 'كاملة (${arabicDigits(c.seats)} كرسي)' : 'فاضي ${arabicDigits(free)} من ${arabicDigits(c.seats)}',
      MiaadColors.paid,
      MiaadColors.paidBg,
    );
  }
}

/// Students going back at one time, against that time's seats. Managers move
/// a student to the other time from here.
class _ReturnCard extends ConsumerWidget {
  const _ReturnCard({required this.time, required this.riders, required this.seats});
  final ReturnTime time;
  final List<AdminBooking> riders;
  final int? seats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final other = time == ReturnTime.main ? ReturnTime.early : ReturnTime.main;
    final canMove = ref.watch(canProvider(Permission.assignVehiclesAndCaptains));
    final short = seats == null ? 0 : riders.length - seats!;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        key: Key('return-${time.name}'),
        leading: const Icon(Icons.schedule),
        title: Text('${time.label} — ${arabicDigits(riders.length)} طالب'),
        subtitle: Text(
          seats == null
              ? 'العربيات لسه متحددتش'
              : short > 0
              ? 'ناقص ${arabicDigits(short)} كرسي (${arabicDigits(seats!)} كرسي)'
              : '${arabicDigits(seats!)} كرسي · فاضي ${arabicDigits(-short)}',
          style: TextStyle(color: short > 0 ? MiaadColors.cancelled : null),
        ),
        children: [
          for (final b in riders)
            ListTile(
              dense: true,
              title: Text(b.studentName),
              subtitle: Text('${b.stop} · ${displayEgyptianMobile(b.phone)}'),
              trailing: canMove
                  ? TextButton(
                      key: Key('move-${b.id}'),
                      onPressed: () => _move(context, ref, b, other),
                      child: Text('انقله لـ ${other.label}'),
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  Future<void> _move(BuildContext context, WidgetRef ref, AdminBooking b, ReturnTime to) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(returnMovesProvider.notifier).move(b, to);
      messenger.showSnackBar(SnackBar(content: Text('${b.studentName} بقى راجع ${to.label}')));
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
    }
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
