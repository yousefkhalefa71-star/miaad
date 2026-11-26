import 'package:material_ui/material_ui.dart';

/// A simple table in a card: columns share the width by [flex], text wraps
/// when space is tight. Predictable in RTL and on narrow windows.
class TableCard extends StatelessWidget {
  const TableCard({super.key, required this.columns, required this.rows, this.flex});

  final List<String> columns;
  final List<List<Widget>> rows;

  /// Relative column widths; defaults to equal.
  final List<double>? flex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget cell(Widget child) =>
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: child);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: {for (var i = 0; i < columns.length; i++) i: FlexColumnWidth(flex?[i] ?? 1)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh),
            children: [for (final c in columns) cell(Text(c, style: header))],
          ),
          for (final (i, r) in rows.indexed)
            TableRow(
              decoration: BoxDecoration(
                border: i == 0 ? null : Border(top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4))),
              ),
              children: [for (final w in r) cell(w)],
            ),
        ],
      ),
    );
  }
}
