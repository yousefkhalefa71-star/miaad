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

  /// Last order's stop and days, skipping a stop or return time that was closed since.
  void _prefill(List<Stop> stops, List<ReturnSlot> slots) {
    if (_prefilled) return;
    _prefilled = true;
    final last = ref.read(lastOrderProvider);
    if (last == null) return;
    if (stops.contains(last.stop)) _stop = last.stop;
    if (widget.prefillFromLastWeek) {
      final booked = {for (final d in ref.read(bookedDaysProvider)) d.weekday};
      for (final d in last.days) {
        if (!booked.contains(d.date.weekday) && slots.any((s) => s.id == d.returnSlotId)) {
          _selected[d.date.weekday] = d.returnSlotId;
        }
      }
    }
  }

  Future<void> _pickStop(List<Stop> stops) async {
    final picked = await showModalBottomSheet<Stop>(
      context: context,
      useRootNavigator: true, // above the bottom navigation bar
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Text('اختار نقطة الركوب', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              // One road: the stops in order, ending at the academy.
              for (final (i, s) in stops.indexed)
                RouteStep(
                  isFirst: i == 0,
                  active: s == _stop,
                  selected: s == _stop,
                  onTap: () => Navigator.pop(context, s),
                  child: _StopLabel(stop: s),
                ),
              const RouteStep(
                isLast: true,
                child: Text('أكاديمية الشروق', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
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
          _prefill(stopList, slotList);
          final mainSlot = slotList.firstWhere((s) => s.isMain);
          final days = operatingDays(week);
          final chosen = days.where((d) => _selected.containsKey(d.weekday)).toList();
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    Text(
                      'أسبوع ${arabicShortDate(days.first)} – ${arabicShortDate(days.last)}',
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text('دوس على الأيام اللي هتروح فيها.', style: text.bodySmall),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, day) in days.indexed) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            child: PunchDay(
                              key: Key('day-${day.weekday}'),
                              weekday: arabicWeekday(day),
                              day: arabicDigits(day.day),
                              selected: _selected.containsKey(day.weekday),
                              note: booked.contains(day) ? 'محجوز' : null,
                              onTap: booked.contains(day)
                                  ? null
                                  : () => setState(
                                      () => _selected.containsKey(day.weekday)
                                          ? _selected.remove(day.weekday)
                                          : _selected[day.weekday] = mainSlot.id,
                                    ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'آخر موعد للحجز والدفع: ${arabicCutoff(weeklyCutoff(week))}',
                      style: text.bodySmall?.copyWith(color: MiaadColors.pending),
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    InkWell(
                      key: const Key('stop-picker'),
                      onTap: () => _pickStop(stopList),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Row(
                          children: [
                            const Icon(Icons.place_outlined, color: MiaadColors.ink),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('نقطة الركوب', style: text.bodySmall),
                                  Text(
                                    _stop == null
                                        ? 'اختار نقطة الركوب'
                                        : '${_stop!.name} · التحرك ${arabicClock(_stop!.departure)}',
                                    style: text.titleSmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _stop == null ? 'اختار' : 'غيّر',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: MiaadColors.info),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    if (chosen.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('ميعاد الرجوع من الأكاديمية', style: text.titleSmall),
                      for (final day in chosen)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(
                            children: [
                              SizedBox(width: 64, child: Text(arabicWeekday(day), style: text.bodyMedium)),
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
                  ],
                ),
              ),
              _TotalBar(
                count: arabicDayCount(_selected.length),
                total: egp(price * _selected.length),
                button: FilledButton(
                  key: const Key('continue'),
                  onPressed: _saving || _selected.isEmpty || _stop == null ? null : () => _submit(week),
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: MiaadColors.ink),
                        )
                      : Text(_stop == null && _selected.isNotEmpty ? 'اختار نقطة الركوب الأول' : 'كمّل للدفع'),
                ),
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

class _StopLabel extends StatelessWidget {
  const _StopLabel({required this.stop});
  final Stop stop;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(stop.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text('التحرك ${arabicClock(stop.departure)}', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Fixed at the bottom: how many days, the total, and the one button.
class _TotalBar extends StatelessWidget {
  const _TotalBar({required this.count, required this.total, required this.button});
  final String count;
  final String total;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: MiaadColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(count, style: Theme.of(context).textTheme.bodyMedium),
                const Spacer(),
                // Rolls the new total in, like an odometer.
                AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260),
                  transitionBuilder: (child, a) => ClipRect(
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, .6), end: Offset.zero).animate(a),
                      child: FadeTransition(opacity: a, child: child),
                    ),
                  ),
                  child: Text(total, key: ValueKey(total), style: miaadDisplay.copyWith(fontSize: 26)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            button,
          ],
        ),
      ),
    );
  }
}
