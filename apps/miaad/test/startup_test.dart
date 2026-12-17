import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miaad_app/widgets/startup.dart';

void main() {
  testWidgets('no connection at start: "try again" instead of a blank screen', (tester) async {
    var calls = 0;
    Future<void> restore() async {
      calls++;
      if (calls == 1) throw Exception('offline');
    }

    await tester.pumpWidget(
      Startup(
        restore: restore,
        child: const Text('home', textDirection: TextDirection.rtl),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('retry-start')), findsOneWidget);
    expect(find.text('home'), findsNothing);

    await tester.tap(find.byKey(const Key('retry-start')));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('a server that never answers: loader, then "try again" after 15s', (tester) async {
    await tester.pumpWidget(
      Startup(
        restore: () => Completer<void>().future,
        child: const Text('home', textDirection: TextDirection.rtl),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
    expect(find.byKey(const Key('retry-start')), findsOneWidget);
  });
}
