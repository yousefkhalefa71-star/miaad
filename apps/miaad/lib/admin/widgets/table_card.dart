import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

/// A flat table on white: columns share the width by [flex]. On a narrow
/// screen (a phone) the table keeps a readable width and scrolls sideways
/// instead of squeezing text into one letter per line.
class TableCard extends StatelessWidget {
  const TableCard({super.key, required this.columns, required this.rows, this.flex});

  final List<String> columns;
  final List<List<Widget>> rows;

  /// Relative column widths; defaults to equal.
  final List<double>? flex;

  /// Narrowest readable width per flex unit.
  static const _minPerFlex = 110.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = theme.textTheme.labelLarge?.copyWith(color: MiaadColors.ink, fontWeight: FontWeight.w600);
    Widget cell(Widget child) =>
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: child);

    final minWidth =
        [for (var i = 0; i < columns.length; i++) flex?[i] ?? 1].fold<double>(0, (a, b) => a + b) * _minPerFlex;

    final table = Table(
      columnWidths: {for (var i = 0; i < columns.length; i++) i: FlexColumnWidth(flex?[i] ?? 1)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: const BoxDecoration(color: MiaadColors.ticket),
          children: [for (final c in columns) cell(Text(c, style: header))],
        ),
        for (final (i, r) in rows.indexed)
          TableRow(
            decoration: BoxDecoration(
              border: i == 0 ? null : const Border(top: BorderSide(color: MiaadColors.line)),
            ),
            children: [for (final w in r) cell(w)],
          ),
      ],
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= minWidth
            ? table
            : Scrollbar(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(width: minWidth, child: table),
                ),
              ),
      ),
    );
  }
}
