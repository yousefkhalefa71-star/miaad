import 'package:material_ui/material_ui.dart';
import 'package:miaad_core/miaad_core.dart';

/// Waits for [restore] (the saved session's profile) before showing [child].
/// Without a connection the student gets "try again" instead of a blank screen.
class Startup extends StatefulWidget {
  const Startup({super.key, required this.restore, required this.child});
  final Future<void> Function() restore;
  final Widget child;

  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  late Future<void> _ready = widget.restore();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _ready,
    builder: (context, snap) {
      if (snap.connectionState == ConnectionState.done && !snap.hasError) return widget.child;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: miaadTheme(),
        locale: miaadLocale,
        supportedLocales: const [miaadLocale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          backgroundColor: MiaadColors.navy,
          body: snap.hasError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi_off, color: Colors.white, size: 48),
                        const SizedBox(height: 16),
                        const Text(
                          'مفيش اتصال بالنت. اتأكد من النت وجرّب تاني.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 16),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          key: const Key('retry-start'),
                          style: FilledButton.styleFrom(
                            backgroundColor: MiaadColors.yellow,
                            foregroundColor: MiaadColors.navy,
                          ),
                          onPressed: () => setState(() {
                            _ready = widget.restore();
                          }),
                          child: const Text('حاول تاني'),
                        ),
                      ],
                    ),
                  ),
                )
              : null,
        ),
      );
    },
  );
}
