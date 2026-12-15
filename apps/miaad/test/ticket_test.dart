import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';
import 'package:miaad_app/data/models.dart';
import 'package:miaad_app/data/providers.dart';
import 'package:miaad_app/data/repository.dart';
import 'package:miaad_app/data/trips.dart';
import 'package:miaad_app/widgets/trip_ticket.dart';
import 'package:miaad_app/widgets/ui.dart';

void main() {
  Widget wrap(Widget child, {List overrides = const []}) => ProviderScope(
    overrides: [...overrides],
    child: MaterialApp(
      theme: miaadTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  );

  testWidgets('the ticket marks the student\'s stop on the route', (tester) async {
    final repo = DemoBookingRepository(clock: () => DateTime(2027, 2, 3, 12));
    final stops = await repo.stops();
    final week = DateTime(2027, 2, 6);
    final order = WeekOrder(
      id: 'o1',
      referenceCode: 'MI-000001',
      weekStart: week,
      stop: stops[1],
      days: [DayChoice(date: week, returnSlotId: 'r1600')],
      unitPrice: 120,
      status: OrderStatus.paid,
      payBy: week,
    );
    final trip = TripDay(order: order, day: order.days.first, status: TripStatus.confirmed);
    await tester.pumpWidget(wrap(TripTicket(trip: trip), overrides: [repositoryProvider.overrideWithValue(repo)]));
    await tester.pumpAndSettle();

    final dots = tester.widget<RouteDots>(find.byType(RouteDots));
    expect(dots.count, stops.length);
    expect(dots.mine, 1);
    expect(find.text('من ${stops[1].name}'), findsOneWidget);
    expect(find.text('مؤكد'), findsOneWidget);
  });

  testWidgets('tapping a day punches it and tells screen readers it is chosen', (tester) async {
    final handle = tester.ensureSemantics();
    var on = false;
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) => SizedBox(
            width: 60,
            child: PunchDay(weekday: 'السبت', day: '٦', selected: on, onTap: () => setState(() => on = !on)),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(PunchDay)),
      matchesSemantics(
        label: 'السبت ٦',
        isButton: true,
        hasSelectedState: true,
        isSelected: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.byType(PunchDay));
    await tester.pumpAndSettle();
    expect(on, isTrue);
    expect(
      tester.getSemantics(find.byType(PunchDay)),
      matchesSemantics(
        label: 'السبت ٦',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
