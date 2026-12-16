import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/captain.dart';
import '../data/providers.dart';
import '../widgets/ui.dart';

/// Trips the signed-in student rides today: captain banners and «العربية فين؟».
final todayTripsProvider = FutureProvider<List<TodayTrip>>((ref) {
  ref.watch(authProvider);
  // Naming a captain and a vehicle leaving both send a notification.
  ref.watch(notificationTickProvider);
  return ref.watch(repositoryProvider).myTripsToday();
});

/// The captain's checklist: who got on, "we left", "we arrived", and "there's a problem".
class CaptainScreen extends ConsumerStatefulWidget {
  const CaptainScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<CaptainScreen> createState() => _CaptainScreenState();
}

class _CaptainScreenState extends ConsumerState<CaptainScreen> {
  Trip? _trip;
  Object? _error;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = await ref.read(repositoryProvider).captainTrip(widget.tripId);
      if (mounted) {
        setState(() {
          _trip = t;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Runs [action], shows its error, and keeps the screen in step with the server.
  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(messageForRpcError('$e'))));
    } finally {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mark(Rider r, Attendance a) {
    HapticFeedback.selectionClick();
    final next = r.attendance == a ? Attendance.unknown : a;
    // Show it at once; _run reloads from the server either way.
    setState(
      () => _trip = _trip!.copyWith(
        riders: [for (final x in _trip!.riders) x.bookingId == r.bookingId ? r.mark(next) : x],
      ),
    );
    return _run(() => ref.read(repositoryProvider).markAttendance(widget.tripId, r.bookingId, next));
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('كابتن الرحلة')),
      body: switch ((trip, _error)) {
        (null, final Object e) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(messageForRpcError('$e'), textAlign: TextAlign.center),
          ),
        ),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final Trip t, _) => Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    Text(t.toCampus ? 'رايحين الأكاديمية' : 'راجعين من الأكاديمية', style: text.bodySmall),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: Text(t.label, style: text.titleMedium)),
                        Text(arabicClock(t.departs), style: miaadDisplay.copyWith(fontSize: 34)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'ركب ${arabicDigits(t.count(Attendance.present))} من ${arabicDigits(t.riders.length)}'
                      '${t.count(Attendance.absent) > 0 ? ' · ماجاش ${arabicDigits(t.count(Attendance.absent))}' : ''}',
                      key: const Key('captain-count'),
                      style: text.titleSmall,
                    ),
                    const Divider(height: 24),
                    for (final (i, r) in t.riders.indexed) ...[
                      if (i == 0 || t.riders[i - 1].stop != r.stop)
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 2),
                          child: Text(r.stop, style: text.labelLarge?.copyWith(color: MiaadColors.muted)),
                        ),
                      _RiderRow(rider: r, onMark: _busy ? null : (a) => _mark(r, a)),
                    ],
                    if (t.riders.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('مفيش ركاب على الرحلة دي.')),
                      ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      key: const Key('trip-issue'),
                      onPressed: _busy ? null : () => _reportIssue(t),
                      icon: const Icon(Icons.report_problem_outlined),
                      label: const Text('فيه مشكلة'),
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('trip-event'),
                    onPressed: _busy || t.phase == TripPhase.arrived
                        ? null
                        : () => _run(
                            () => ref
                                .read(repositoryProvider)
                                .tripEvent(widget.tripId, departed: t.phase == TripPhase.planned),
                            done: t.phase == TripPhase.planned
                                ? 'الركاب عرفوا إن العربية اتحركت ✅'
                                : 'حمد الله على السلامة ✅',
                          ),
                    child: Text(switch (t.phase) {
                      TripPhase.planned => 'اتحركنا',
                      TripPhase.departed => 'وصلنا',
                      TripPhase.arrived => 'الرحلة خلصت ✅',
                    }),
                  ),
                ),
              ),
            ),
          ],
        ),
      },
    );
  }

  Future<void> _reportIssue(Trip t) async {
    final note = TextEditingController();
    final kind = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('إيه اللي حصل؟', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'تفاصيل (اختياري)'),
            ),
            const SizedBox(height: 8),
            for (final k in tripIssueKinds)
              ListTile(title: Text(k), trailing: const Icon(Icons.send), onTap: () => Navigator.pop(context, k)),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    await _run(
      () => ref.read(repositoryProvider).reportTripIssue(t.id, kind, note.text.trim()),
      done: 'وصلت للإدارة ✅',
    );
  }
}

class _RiderRow extends StatelessWidget {
  const _RiderRow({required this.rider, required this.onMark});
  final Rider rider;
  final void Function(Attendance)? onMark;

  @override
  Widget build(BuildContext context) {
    Widget choice(Attendance a, String label, Color color) {
      final on = rider.attendance == a;
      return Semantics(
        button: true,
        selected: on,
        label: '$label: ${rider.name}',
        excludeSemantics: true,
        onTap: onMark == null ? null : () => onMark!(a),
        child: ChoiceChip(
          key: Key('${a.name}-${rider.bookingId}'),
          label: Text(label),
          selected: on,
          showCheckmark: false,
          selectedColor: color,
          labelStyle: TextStyle(color: on ? Colors.white : MiaadColors.ink, fontWeight: FontWeight.w700),
          onSelected: onMark == null ? null : (_) => onMark!(a),
        ),
      );
    }

    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MiaadColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(rider.name, style: Theme.of(context).textTheme.titleSmall)),
            IconButton(
              tooltip: 'كلّم ${rider.name}',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => launchUrl(Uri.parse('tel:+${rider.phone}')),
            ),
            choice(Attendance.present, 'ركب', MiaadColors.paid),
            const SizedBox(width: 6),
            choice(Attendance.absent, 'ماجاش', MiaadColors.cancelled),
          ],
        ),
      ),
    );
  }
}
