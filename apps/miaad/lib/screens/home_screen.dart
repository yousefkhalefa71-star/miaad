import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/providers.dart';
import '../data/trips.dart';
import '../data/captain.dart';
import 'captain_screen.dart';
import '../widgets/push_banner.dart';
import '../widgets/trip_ticket.dart';
import '../widgets/ui.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(bookableWeekProvider);
    final profile = ref.watch(authProvider).profile;
    final upcoming = ref.watch(upcomingTripsProvider);
    final next = upcoming.firstOrNull;
    final lastOrder = ref.watch(lastOrderProvider);
    final weekOrders = ref.watch(weekOrdersProvider);
    // The order that needs the student first: one still waiting for money.
    final weekOrder =
        weekOrders.where((o) => o.status == OrderStatus.pendingPayment).firstOrNull ?? weekOrders.firstOrNull;
    final canAddDays = ref.watch(bookedDaysProvider).length < operatingDays(week).length;
    final firstName = profile?.fullName.split(' ').first ?? '';
    final text = Theme.of(context).textTheme;

    final todayTrips = ref.watch(todayTripsProvider).value ?? const <TodayTrip>[];
    final captainTrips = [
      for (final t in todayTrips)
        if (t.isCaptain) t.id,
    ];
    final riding = todayTrips.where((t) => !t.isCaptain && t.phase != TripPhase.arrived).firstOrNull;
    final hour = ref.watch(clockProvider)().hour;
    final greeting = hour < 12 ? 'صباح الخير' : 'مساء الخير';

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _Header(greeting: firstName.isEmpty ? greeting : '$greeting يا $firstName'),
          Transform.translate(
            offset: const Offset(0, -56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (next == null)
                    const EmptyTicket()
                  else
                    TripTicket(
                      trip: next,
                      onTap: () =>
                          context.go('/trips/${next.order.id}/${next.date.toIso8601String().substring(0, 10)}'),
                    ),
                  const SizedBox(height: 20),
                  if (riding != null) ...[
                    NoticeBanner(
                      key: const Key('where-van'),
                      icon: Icons.airport_shuttle_outlined,
                      color: riding.phase == TripPhase.departed ? MiaadColors.paid : MiaadColors.ink,
                      text: whereIsTheVan(riding),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final id in captainTrips) ...[
                    NoticeBanner(
                      key: Key('captain-$id'),
                      icon: Icons.airport_shuttle_outlined,
                      color: MiaadColors.ink,
                      text: 'انت كابتن رحلة النهارده. دوس هنا وافتح كشف الركاب.',
                      onTap: () => context.push('/captain/$id'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (ref.watch(newAndroidVersionProvider).value ?? false) ...[
                    NoticeBanner(
                      key: const Key('update-app'),
                      icon: Icons.system_update,
                      color: MiaadColors.info,
                      text: 'فيه نسخة جديدة من ميعاد. دوس هنا ونزّلها، وثبّتها فوق القديمة.',
                      onTap: () => launchUrl(Uri.parse(AppConfig.apkUrl), mode: LaunchMode.externalApplication),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const PushBanner(),
                  if (ref.watch(pushStateProvider).value == 'default') const SizedBox(height: 12),
                  if (weekOrder == null && lastOrder != null) ...[
                    // Most students ride the same days every week: one tap books them again.
                    FilledButton.icon(
                      key: const Key('repeat-last-week'),
                      onPressed: () => context.go('/book?repeat=1'),
                      icon: const Icon(Icons.replay),
                      label: const Text('احجز نفس أيامك'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${lastOrder.days.map((d) => arabicWeekday(d.date)).join(' · ')} · من ${lastOrder.stop.name}',
                      key: const Key('repeat-summary'),
                      textAlign: TextAlign.center,
                      style: text.bodySmall,
                    ),
                    TextButton.icon(
                      key: const Key('book-week'),
                      onPressed: () => context.go('/book'),
                      icon: const Icon(Icons.calendar_month),
                      label: const Text('اختار أيام تانية'),
                    ),
                  ] else if (weekOrder == null) ...[
                    FilledButton.icon(
                      key: const Key('book-week'),
                      onPressed: () => context.go('/book'),
                      icon: const Icon(Icons.calendar_month),
                      label: const Text('احجز أيام الأسبوع'),
                    ),
                  ] else ...[
                    FilledButton.icon(
                      key: const Key('open-week'),
                      onPressed: () => context.go('/pay/${weekOrder.id}'),
                      icon: const Icon(Icons.receipt_long),
                      label: Text(
                        weekOrder.status == OrderStatus.pendingPayment ? 'ادفع حجز الأسبوع' : 'تفاصيل حجز الأسبوع',
                      ),
                    ),
                    if (canAddDays)
                      TextButton.icon(
                        key: const Key('add-days'),
                        onPressed: () => context.go('/book'),
                        icon: const Icon(Icons.add),
                        label: const Text('احجز أيام زيادة'),
                      ),
                  ],
                  const SizedBox(height: 16),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('حجز أسبوع ${arabicShortDate(week)}', style: text.bodySmall),
                              const SizedBox(height: 2),
                              weekOrder == null
                                  ? Text('لسه ماحجزتش', style: text.titleSmall)
                                  : StatusText(
                                      label: weekOrder.status.label,
                                      color: switch (weekOrder.status) {
                                        OrderStatus.paid => MiaadColors.paid,
                                        OrderStatus.cancelled => MiaadColors.cancelled,
                                        _ => MiaadColors.pending,
                                      },
                                    ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              arabicDigits(upcoming.length),
                              style: miaadDisplay.copyWith(fontSize: 26, height: 1.1),
                            ),
                            Text('رحلات جاية', style: text.bodySmall),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  const SizedBox(height: 14),
                  if (weekOrder?.status == OrderStatus.pendingPayment)
                    NoticeBanner(
                      text: 'ادفع قبل ${arabicCutoff(weekOrder!.payBy)} عشان حجزك ما يتلغيش.',
                      onTap: () => context.go('/pay/${weekOrder.id}'),
                    )
                  else
                    NoticeBanner(
                      icon: Icons.schedule,
                      color: MiaadColors.pending,
                      text: 'آخر موعد لحجز أسبوع ${arabicShortDate(week)}: ${arabicCutoff(weeklyCutoff(week))}',
                    ),
                  const SizedBox(height: 20),
                  Text('ميعادك ثابت، وكرسيك محجوز.', textAlign: TextAlign.center, style: text.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.greeting});
  final String greeting;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: MiaadColors.ink,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 76),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Wordmark(size: 30),
                  const Spacer(),
                  Consumer(
                    builder: (context, ref, _) {
                      final unread = ref.watch(unreadNotificationsProvider);
                      return IconButton(
                        key: const Key('notifications'),
                        onPressed: () => context.push('/notifications'),
                        icon: Badge(
                          isLabelVisible: unread > 0,
                          backgroundColor: MiaadColors.amber,
                          textColor: MiaadColors.ink,
                          label: Text(arabicDigits(unread)),
                          child: const Icon(Icons.notifications_none, color: Colors.white),
                        ),
                        tooltip: 'الإشعارات',
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                greeting,
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «العربية فين؟» in one line, from what the captain pressed.
/// shortcut: timetable estimate, not GPS; add live location if riders need more.
String whereIsTheVan(TodayTrip t) {
  String clock(DateTime d) =>
      arabicClock('${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}');
  final van = t.toCampus ? 'العربية' : 'عربية الرجوع';
  final left = t.departedAt;
  if (t.phase == TripPhase.planned || left == null) return '$van لسه ماتحركتش · ميعادها ${arabicClock(t.departs)}';
  if (!t.toCampus) return '$van اتحركت من الأكاديمية ${clock(left)}';
  final eta = t.eta;
  return eta == null
      ? '$van اتحركت ${clock(left)} وجاية في السكة'
      : '$van اتحركت ${clock(left)} · هتوصلك حوالي ${clock(eta)}';
}
