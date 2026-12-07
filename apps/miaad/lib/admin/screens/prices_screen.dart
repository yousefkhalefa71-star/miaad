import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/repository.dart' show RepositoryException;
import '../data/admin_data.dart';
import '../widgets/table_card.dart';

class PricesScreen extends ConsumerWidget {
  const PricesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(pricesProvider);
    final now = ref.watch(clockProvider)();
    final current = priceAt(rules, now);
    final upcoming = rules.where((r) => r.effectiveFrom.isAfter(now)).toList()
      ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    final history = [...rules]..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('الأسعار')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        key: const Key('new-price'),
        onPressed: () => showDialog<void>(context: context, builder: (_) => const _NewPriceDialog()),
        icon: const Icon(Icons.add),
        label: const Text('سعر جديد'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (current != null)
            Card(
              child: ListTile(
                title: const Text('السعر الحالي'),
                subtitle: Text(
                  'من ${arabicShortDate(current.effectiveFrom)} · الحجز المتأخر +${egp(current.lateSurcharge)}',
                ),
                trailing: Text('${egp(current.pricePerDay)} / يوم', style: text.headlineSmall),
              ),
            ),
          for (final r in upcoming)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text('هيبدأ ${arabicDayMonth(r.effectiveFrom)}'),
                  subtitle: Text(r.note.isEmpty ? 'الحجوزات اللي اتعملت قبله بتحتفظ بسعرها' : r.note),
                  trailing: Text('${egp(r.pricePerDay)} / يوم', style: text.titleLarge),
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text('سجل الأسعار', style: text.titleMedium),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['يبدأ من', 'اليوم', 'زيادة المتأخر', 'اتسجّل', 'ملاحظة'],
            flex: const [1.4, 0.9, 1, 1.3, 1.6],
            rows: [
              for (final r in history)
                [
                  Text(arabicDayMonth(r.effectiveFrom)),
                  Text(egp(r.pricePerDay)),
                  Text(egp(r.lateSurcharge)),
                  Text('${r.createdBy} · ${arabicShortDate(r.createdAt)}'),
                  Text(r.note),
                ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'السعر الجديد بيتطبق على الحجوزات اللي تتعمل من تاريخ بدايته. أي حجز اتعمل قبل كده بيحتفظ بسعره. '
            'السجل ما بيتعدّلش ولا بيتمسح.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 32),
          Row(
            children: [
              Expanded(child: Text('أجرة العربيات (مكتب السياحة)', style: text.titleMedium)),
              OutlinedButton.icon(
                key: const Key('new-rate'),
                icon: const Icon(Icons.add),
                label: const Text('أجرة جديدة'),
                onPressed: () => showDialog<void>(context: context, builder: (_) => const _NewRateDialog()),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TableCard(
            columns: const ['العربية', 'الأجرة في اليوم', 'من'],
            flex: const [1.2, 1, 1.2],
            rows: [
              for (final r in [
                ...ref.watch(vehicleRatesProvider),
              ]..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom)))
                [Text(r.name), Text(egp(r.dailyRate)), Text(arabicDayMonth(r.effectiveFrom))],
            ],
          ),
          const SizedBox(height: 8),
          Text('خطة العربيات والكشف الأسبوعي بيحسبوا بآخر أجرة بدأت.', style: text.bodySmall),
        ],
      ),
    );
  }
}

class _NewPriceDialog extends ConsumerStatefulWidget {
  const _NewPriceDialog();

  @override
  ConsumerState<_NewPriceDialog> createState() => _NewPriceDialogState();
}

class _NewPriceDialogState extends ConsumerState<_NewPriceDialog> {
  final _price = TextEditingController();
  final _surcharge = TextEditingController(text: '10');
  final _note = TextEditingController();
  DateTime? _from;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _surcharge.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final price = num.tryParse(_price.text);
    final surcharge = num.tryParse(_surcharge.text);
    if (price == null || surcharge == null || _from == null) {
      setState(() => _error = 'اكتب السعر والزيادة واختار تاريخ البداية.');
      return;
    }
    try {
      await ref
          .read(pricesProvider.notifier)
          .add(pricePerDay: price, lateSurcharge: surcharge, effectiveFrom: _from!, note: _note.text.trim());
      if (mounted) Navigator.pop(context);
    } on RepositoryException catch (e) {
      setState(() => _error = messageForRpcError(e.code));
    } on ArgumentError catch (e) {
      setState(
        () => _error = switch ('${e.message}') {
          'effective_date_in_past' => 'تاريخ البداية ما ينفعش يكون فات.',
          'price_must_be_positive' => 'السعر لازم يكون أكبر من صفر.',
          _ => 'راجع الأرقام.',
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];

    return AlertDialog(
      title: const Text('سعر جديد'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('price'),
              controller: _price,
              inputFormatters: digits,
              decoration: const InputDecoration(labelText: 'سعر اليوم (ج)'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('surcharge'),
              controller: _surcharge,
              inputFormatters: digits,
              decoration: const InputDecoration(labelText: 'زيادة الحجز المتأخر (ج)'),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(_from == null ? 'يبدأ من…' : 'يبدأ من ${arabicDayMonth(_from!)}'),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  firstDate: today,
                  lastDate: today.add(const Duration(days: 365)),
                  initialDate: today.add(const Duration(days: 1)),
                );
                if (picked != null) setState(() => _from = picked);
              },
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'السبب (مثلًا: زيادة البنزين)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(key: const Key('save-price'), onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}

class _NewRateDialog extends ConsumerStatefulWidget {
  const _NewRateDialog();

  @override
  ConsumerState<_NewRateDialog> createState() => _NewRateDialogState();
}

class _NewRateDialogState extends ConsumerState<_NewRateDialog> {
  VehicleType? _type;
  String _rate = '';
  DateTime? _from;
  String? _error;

  Future<void> _save() async {
    final rate = num.tryParse(_rate);
    if (_type == null || rate == null || _from == null) {
      setState(() => _error = 'اختار العربية واكتب الأجرة وتاريخ البداية.');
      return;
    }
    try {
      await ref.read(vehicleRatesProvider.notifier).add(type: _type!, dailyRate: rate, effectiveFrom: _from!);
      if (mounted) Navigator.pop(context);
    } on RepositoryException catch (e) {
      setState(() => _error = messageForRpcError(e.code));
    } on ArgumentError catch (e) {
      setState(
        () => _error = '${e.message}' == 'effective_date_in_past'
            ? 'تاريخ البداية ما ينفعش يكون فات.'
            : 'الأجرة لازم تكون أكبر من صفر.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final types = ref.watch(vehicleTypesProvider).value ?? const [];
    return AlertDialog(
      title: const Text('أجرة جديدة'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<VehicleType>(
              key: const Key('rate-type'),
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'العربية'),
              items: [
                for (final v in types)
                  DropdownMenuItem(value: v, child: Text('${v.name} (${arabicDigits(v.seats)} راكب)')),
              ],
              onChanged: (v) => setState(() => _type = v),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('rate'),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: const InputDecoration(labelText: 'الأجرة في اليوم (ج)'),
              onChanged: (v) => _rate = v,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(_from == null ? 'تبدأ من…' : 'تبدأ من ${arabicDayMonth(_from!)}'),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  firstDate: today,
                  lastDate: today.add(const Duration(days: 365)),
                  initialDate: today,
                );
                if (picked != null) setState(() => _from = picked);
              },
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(key: const Key('save-rate'), onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}
