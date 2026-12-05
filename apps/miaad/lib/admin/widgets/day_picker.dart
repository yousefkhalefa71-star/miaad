import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../data/admin_data.dart';

/// Chips for the six operating days of the coming week.
class DayPicker extends ConsumerWidget {
  const DayPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = bookableWeek(ref.watch(clockProvider)());
    final selected = ref.watch(selectedDayProvider);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final day in operatingDays(week))
          ChoiceChip(
            label: Text(arabicDayMonth(day)),
            selected: day == selected,
            onSelected: (_) => ref.read(selectedDayProvider.notifier).select(day),
          ),
      ],
    );
  }
}
