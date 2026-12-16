import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../widgets/ui.dart';

/// Managers set the pickup points, their order and departure times.
/// Edits stay on screen until "احفظ", then go to the database in one step.
class PickupPointsScreen extends ConsumerStatefulWidget {
  const PickupPointsScreen({super.key});

  @override
  ConsumerState<PickupPointsScreen> createState() => _PickupPointsScreenState();
}

class _PickupPointsScreenState extends ConsumerState<PickupPointsScreen> {
  List<PickupPoint>? _points;
  var _dirty = false;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stops = await ref.read(repositoryProvider).stops();
    if (!mounted) return;
    setState(() {
      _points = [for (final s in stops) (id: s.id, name: s.name, departure: s.departure, isStart: s.isStart)];
      _dirty = false;
    });
  }

  void _change(void Function(List<PickupPoint> list) edit) => setState(() {
    edit(_points!);
    _dirty = true;
  });

  Future<void> _edit({int? index}) async {
    final old = index == null ? null : _points![index];
    final result = await showDialog<PickupPoint>(
      context: context,
      builder: (_) => _PointDialog(point: old),
    );
    if (result == null) return;
    _change((l) => index == null ? l.add(result) : l[index] = result);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(repositoryProvider).staffSavePickupPoints(_points!);
      ref.invalidate(stopsProvider);
      await _load();
      messenger.showSnackBar(const SnackBar(content: Text('اتحفظت — الطلاب هيشوفوا المواعيد الجديدة ✅')));
    } on RepositoryException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError(e.code))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    return Scaffold(
      appBar: AppBar(title: const Text('المحطات ومواعيدها')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        key: const Key('add-point'),
        onPressed: points == null ? null : () => _edit(),
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('نقطة جديدة'),
      ),
      body: points == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                const Text(
                  'الترتيب هنا هو ترتيب الركوب. التعديلات ما بتتطبقش غير لما تدوس "احفظ"، '
                  'والطلاب الحاجزين على نقطة بيشوفوا ميعادها الجديد على طول. '
                  '"نقطة بداية" يعني العربيات بتطلع منها، والنقط اللي بعدها بتركب في الكراسي الفاضية.',
                  style: TextStyle(color: MiaadColors.muted),
                ),
                const SizedBox(height: 12),
                for (final (i, p) in points.indexed)
                  Card(
                    child: ListTile(
                      key: Key('point-$i'),
                      leading: CircleAvatar(child: Text(arabicDigits(i + 1))),
                      title: Text(p.name),
                      subtitle: Text(
                        'التحرك ${arabicClock(p.departure)}${p.isStart ? ' · نقطة بداية 🚐' : ''}'
                        '${p.id == null ? ' · جديدة' : ''}',
                      ),
                      onTap: () => _edit(index: i),
                      trailing: PopupMenuButton<void Function(List<PickupPoint>)>(
                        key: Key('point-menu-$i'),
                        tooltip: 'ترتيب أو شيل',
                        onSelected: _change,
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: (l) => l[i] = (id: p.id, name: p.name, departure: p.departure, isStart: !p.isStart),
                            child: Text(p.isStart ? 'مش نقطة بداية' : 'نقطة بداية (عربيات بتطلع منها)'),
                          ),
                          if (i > 0)
                            PopupMenuItem(value: (l) => l.insert(i - 1, l.removeAt(i)), child: const Text('لفوق ↑')),
                          if (i < points.length - 1)
                            PopupMenuItem(value: (l) => l.insert(i + 1, l.removeAt(i)), child: const Text('لتحت ↓')),
                          if (points.length > 1)
                            PopupMenuItem(
                              value: (l) => l.removeAt(i),
                              child: const Text('شيل النقطة', style: TextStyle(color: MiaadColors.cancelled)),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('save-points'),
                  onPressed: _dirty && !_busy ? _save : null,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('احفظ'),
                ),
                if (_dirty) TextButton(onPressed: _busy ? null : _load, child: const Text('ارجع للمحفوظ')),
              ],
            ),
    );
  }
}

class _PointDialog extends StatefulWidget {
  const _PointDialog({this.point});
  final PickupPoint? point;

  @override
  State<_PointDialog> createState() => _PointDialogState();
}

class _PointDialogState extends State<_PointDialog> {
  late final _name = TextEditingController(text: widget.point?.name);
  late var _time = widget.point?.departure ?? '08:00';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final [h, m] = _time.split(':').map(int.parse).toList();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: h, minute: m),
    );
    if (t == null) return;
    setState(() => _time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.point == null ? 'نقطة جديدة' : 'تعديل النقطة'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('point-name'),
          controller: _name,
          autofocus: widget.point == null,
          decoration: const InputDecoration(labelText: 'اسم النقطة', hintText: 'مثلًا: الطبالين'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('point-time'),
          onPressed: _pickTime,
          icon: const Icon(Icons.schedule),
          label: Text('ميعاد التحرك: ${arabicClock(_time)}'),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
      FilledButton(
        key: const Key('point-ok'),
        onPressed: _name.text.trim().length < 2
            ? null
            : () => Navigator.pop(context, (
                id: widget.point?.id,
                name: _name.text.trim(),
                departure: _time,
                isStart: widget.point?.isStart ?? false,
              )),
        child: const Text('تمام'),
      ),
    ],
  );
}
