import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/providers.dart';
import '../data/trips.dart';
import '../widgets/push_banner.dart';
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

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          _Header(firstName: firstName),
          Transform.translate(
            offset: const Offset(0, -44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _NextTripCard(trip: next),
                  const SizedBox(height: 16),
                  if (ref.watch(newAndroidVersionProvider).value ?? false) ...[
                    NoticeBanner(
                      key: const Key('update-app'),
                      icon: Icons.system_update,
                      color: MiaadColors.info,
                      background: MiaadColors.infoBg,
                      text: 'فيه نسخة جديدة من ميعاد. دوس هنا ونزّلها وثبّتها فوق القديمة.',
                      onTap: () => launchUrl(Uri.parse(AppConfig.apkUrl), mode: LaunchMode.externalApplication),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const PushBanner(),
                  if (ref.watch(pushStateProvider).value == 'default') const SizedBox(height: 16),
                  if (weekOrder == null) ...[
                    _YellowButton(
                      key: const Key('book-week'),
                      label: 'احجز أيام الأسبوع',
                      onPressed: () => context.go('/book'),
                    ),
                    if (lastOrder != null) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('repeat-last-week'),
                        onPressed: () => context.go('/book?repeat=1'),
                        icon: const Icon(Icons.replay),
                        label: const Text('نفس أيام الأسبوع اللي فات'),
                      ),
                    ],
                  ] else ...[
                    _YellowButton(
                      key: const Key('open-week'),
                      label: weekOrder.status == OrderStatus.pendingPayment ? 'ادفع حجز الأسبوع' : 'تفاصيل حجز الأسبوع',
                      icon: Icons.receipt_long,
                      onPressed: () => context.go('/pay/${weekOrder.id}'),
                    ),
                    if (canAddDays) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('add-days'),
                        onPressed: () => context.go('/book'),
                        icon: const Icon(Icons.add),
                        label: const Text('احجز أيام زيادة'),
                      ),
                    ],
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _Tile(
                          icon: Icons.verified_outlined,
                          title: weekOrder?.status.label ?? 'لسه ماحجزتش',
                          subtitle: 'حجز أسبوع ${arabicShortDate(week)}',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Tile(
                          icon: Icons.confirmation_number_outlined,
                          title: arabicDigits(upcoming.length),
                          subtitle: 'رحلات جاية',
                          big: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (weekOrder?.status == OrderStatus.pendingPayment)
                    NoticeBanner(
                      text: 'تنبيه: ادفع قبل ${arabicCutoff(weekOrder!.payBy)} عشان حجزك ما يتلغيش.',
                      onTap: () => context.go('/pay/${weekOrder.id}'),
                    )
                  else
                    NoticeBanner(
                      icon: Icons.schedule,
                      color: MiaadColors.pending,
                      background: const Color(0xFFFFF7E0),
                      text: 'آخر موعد لحجز أسبوع ${arabicShortDate(week)}: ${arabicCutoff(weeklyCutoff(week))}',
                    ),
                  const SizedBox(height: 8),
                  Text('ميعادك ثابت — كرسيك محجوز.', textAlign: TextAlign.center, style: text.bodySmall),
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
  const _Header({required this.firstName});
  final String firstName;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 250,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [MiaadColors.navy, MiaadColors.navySoft],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Stack(
        children: [
          // Big faint bus as the header picture.
          PositionedDirectional(
            end: -30,
            bottom: 30,
            child: Icon(Icons.directions_bus_filled, size: 190, color: Colors.white.withValues(alpha: 0.07)),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.directions_bus_rounded, color: MiaadColors.yellow, size: 30),
                      const SizedBox(width: 6),
                      const Text(
                        'ميعاد',
                        style: TextStyle(color: MiaadColors.yellow, fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      Consumer(
                        builder: (context, ref, _) {
                          final unread = ref.watch(unreadNotificationsProvider);
                          return IconButton(
                            key: const Key('notifications'),
                            onPressed: () => context.push('/notifications'),
                            icon: Badge(
                              isLabelVisible: unread > 0,
                              label: Text(arabicDigits(unread)),
                              child: const Icon(Icons.notifications_none, color: Colors.white),
                            ),
                            tooltip: 'الإشعارات',
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    firstName.isEmpty ? 'أهلًا بيك 👋' : 'مرحباً $firstName 👋',
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text('رحلتك الجاية:', style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NextTripCard extends StatelessWidget {
  const _NextTripCard({required this.trip});
  final TripDay? trip;

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final text = Theme.of(context).textTheme;
    return Card(
      elevation: 6,
      shadowColor: MiaadColors.navy.withValues(alpha: 0.18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: t == null ? null : () => context.go('/trips/${t.order.id}/${t.date.toIso8601String().substring(0, 10)}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: t == null
              ? Row(
                  children: [
                    const Icon(Icons.event_busy, color: MiaadColors.muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text('مفيش رحلات محجوزة لسه', style: text.titleSmall)),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(arabicDayMonth(t.date), style: text.titleSmall),
                          const SizedBox(height: 4),
                          Text(
                            arabicClock(t.stop.departure),
                            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: MiaadColors.navy),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.location_on, size: 16, color: MiaadColors.info),
                              const SizedBox(width: 4),
                              Expanded(child: Text('نقطة الركوب: ${t.stop.name}', style: text.bodySmall)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          StatusPill.forTrip(t.status),
                        ],
                      ),
                    ),
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(color: MiaadColors.info, borderRadius: BorderRadius.circular(16)),
                      child: const Icon(Icons.directions_bus_rounded, color: Colors.white, size: 32),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _YellowButton extends StatelessWidget {
  const _YellowButton({super.key, required this.label, required this.onPressed, this.icon = Icons.calendar_month});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: MiaadColors.yellow,
        foregroundColor: MiaadColors.navy,
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.subtitle, this.big = false});
  final IconData icon;
  final String title;
  final String subtitle;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        children: [
          Icon(icon, color: MiaadColors.info, size: 28),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: big ? text.headlineSmall?.copyWith(fontWeight: FontWeight.w800) : text.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(subtitle, textAlign: TextAlign.center, style: text.bodySmall),
        ],
      ),
    );
  }
}
