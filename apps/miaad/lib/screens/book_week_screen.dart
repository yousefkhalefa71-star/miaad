import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../widgets/ui.dart';

class BookWeekScreen extends ConsumerStatefulWidget {
  const BookWeekScreen({super.key, this.prefillFromLastWeek = false});
  final bool prefillFromLastWeek;

  @override
  ConsumerState<BookWeekScreen> createState() => _BookWeekScreenState();
}

class _BookWeekScreenState extends ConsumerState<BookWeekScreen> {
  /// weekday → return slot id, for the selected days.
  final _selected = <int, String>{};
  Stop? _stop;
  bool _prefilled = false;
  bool _saving = false;

  void _prefill() {
    if (_prefilled) return;
    _prefilled = true;
    final last = ref.read(lastOrderProvider);
    if (last == null) return;
    _stop = last.stop;
    if (widget.prefillFromLastWeek) {
      final booked = {for (final d in ref.read(bookedDaysProvider)) d.weekday};
      for (final d in last.days) {
        if (!booked.contains(d.date.weekday)) _selected[d.date.weekday] = d.returnSlotId;
      }
    }
  }

  Future<void> _pickStop(List<Stop> stops) async {
    final picked = await showModalBottomSheet<Stop>(
      context: context,
      useRootNavigator: true, // above the bottom navigation bar
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in stops)
              ListTile(
                leading: const Icon(Icons.location_on_outlined, color: MiaadColors.navy),
                title: Text(s.name),
                subtitle: Text('${s.zoneName} · تحرك ${arabicClock(s.departure)}'),
                trailing: s == _stop ? const Icon(Icons.check_circle, color: MiaadColors.paid) : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (picked != null) setState(() => _stop = picked);
  }

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(bookableWeekProvider);
    final stops = ref.watch(stopsProvider);
    final slots = ref.watch(returnSlotsProvider);
    final price = ref.watch(priceProvider).value ?? 0;
    final booked = ref.watch(bookedDaysProvider);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('حجز الأسبوع')),
      body: switch ((stops, slots)) {
        (AsyncData(value: final stopList), AsyncData(value: final slotList)) => () {
          _prefill();
          final mainSlot = slotList.firstWhere((s) => s.isMain);
          final days = operatingDays(week);
          final chosen = days.where((d) => _selected.containsKey(d.weekday)).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الأسبوع: ${arabicShortDate(days.first)} – ${arabicShortDate(days.last)}',
                        textAlign: TextAlign.center,
                        style: text.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
                child: Row(
                  children: [
                    for (final day in days)
                      Expanded(
                        child: _DayColumn(
                          day: day,
                          selected: _selected.containsKey(day.weekday),
                          booked: booked.contains(day),
                          onTap: () => setState(
                            () => _selected.containsKey(day.weekday)
                                ? _selected.remove(day.weekday)
                                : _selected[day.weekday] = mainSlot.id,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('تفاصيل الحجز', style: text.titleMedium),
              const SizedBox(height: 10),
              Panel(
                key: const Key('stop-picker'),
                onTap: () => _pickStop(stopList),
                child: Row(
                  children: [
                    Expanded(
                      child: InfoRow(
                        icon: Icons.location_on,
                        label: 'نقطة الركوب:',
                        value: _stop == null ? 'اختار نقطتك' : '${_stop!.name} — تحرك ${arabicClock(_stop!.departure)}',
                      ),
                    ),
                    const Icon(Icons.chevron_left, color: MiaadColors.muted),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Panel(
                child: InfoRow(
                  icon: Icons.event_available,
                  label: 'الأيام المحددة:',
                  value: chosen.isEmpty ? 'اختار يوم أو أكتر' : chosen.map(arabicWeekday).join(' - '),
                ),
              ),
              if (chosen.isNotEmpty) ...[
                const SizedBox(height: 10),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.schedule, size: 20, color: MiaadColors.navy),
                          const SizedBox(width: 10),
                          Expanded(child: Text('ميعاد الرجوع من الأكاديمية', style: text.titleSmall)),
                        ],
                      ),
                      for (final day in chosen)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              SizedBox(width: 64, child: Text(arabicWeekday(day), style: text.titleSmall)),
                              Expanded(
                                child: SegmentedButton<String>(
                                  key: Key('slot-${day.weekday}'),
                                  segments: [
                                    for (final s in slotList)
                                      ButtonSegment(
                                        value: s.id,
                                        label: Text(s.requiresFullVehicle ? '${s.label} (لو كملت)' : s.label),
                                      ),
                                  ],
                                  selected: {_selected[day.weekday]!},
                                  onSelectionChanged: (v) => setState(() => _selected[day.weekday] = v.first),
                                  showSelectedIcon: false,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(arabicDayCount(_selected.length), style: text.bodyMedium),
                  const Spacer(),
                  Text(egp(price * _selected.length), style: text.titleLarge),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('continue'),
                onPressed: _saving || _selected.isEmpty || _stop == null ? null : () => _submit(week),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      )
                    : const Icon(Icons.check),
                label: const Text('تأكيد الحجز'),
              ),
              const SizedBox(height: 12),
              NoticeBanner(
                icon: Icons.info_outline,
                color: MiaadColors.pending,
                background: const Color(0xFFFFF7E0),
                text: 'آخر موعد للحجز والدفع: ${arabicCutoff(weeklyCutoff(week))}',
              ),
            ],
          );
        }(),
        (AsyncError(:final error), _) ||
        (_, AsyncError(:final error)) => Center(child: Text(messageForRpcError('$error'))),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _submit(DateTime week) async {
    setState(() => _saving = true);
    try {
      final days = [
        for (final day in operatingDays(week))
          if (_selected[day.weekday] case final slot?) DayChoice(date: day, returnSlotId: slot),
      ];
      final order = await ref.read(ordersProvider.notifier).create(weekStart: week, stop: _stop!, days: days);
      if (mounted) context.go('/pay/${order.id}');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({required this.day, required this.selected, required this.booked, required this.onTap});
  final DateTime day;
  final bool selected;

  /// Already in another order this week: shown, but can't be picked again.
  final bool booked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key('day-${day.weekday}'),
      borderRadius: BorderRadius.circular(12),
      onTap: booked ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Text(
              arabicWeekday(day),
              style: const TextStyle(fontSize: 12, color: MiaadColors.muted, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              arabicDigits(day.day),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: MiaadColors.navy),
            ),
            const SizedBox(height: 8),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? MiaadColors.info
                    : booked
                    ? MiaadColors.paidBg
                    : Colors.transparent,
                border: Border.all(
                  color: selected
                      ? MiaadColors.info
                      : booked
                      ? MiaadColors.paid
                      : MiaadColors.border,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : booked
                  ? const Icon(Icons.check, size: 16, color: MiaadColors.paid)
                  : null,
            ),
            if (booked)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'محجوز',
                  style: TextStyle(fontSize: 11, color: MiaadColors.paid, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
