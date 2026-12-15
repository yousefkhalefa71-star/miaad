import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// "Road at night" palette: indigo ink, streetlight amber, lavender ticket paper.
abstract final class MiaadColors {
  static const ink = Color(0xFF262361);
  static const amber = Color(0xFFFFB000);
  static const ticket = Color(0xFFECEBFA);
  static const line = Color(0xFFDCDBEA);
  static const page = Color(0xFFF6F6FA);
  static const card = Colors.white;
  static const muted = Color(0xFF64637E);

  static const paid = Color(0xFF1A7550);
  static const paidBg = Color(0xFFE4F2EA);
  static const pending = Color(0xFF8A5A00);
  static const pendingBg = Color(0xFFFFF1D1);
  static const cancelled = Color(0xFFB3261E);
  static const cancelledBg = Color(0xFFFBE9E7);
  static const info = Color(0xFF3F3B9C);
  static const infoBg = ticket;
}

/// Body text face (variable, bundled in the app).
const miaadFont = 'Alexandria';

/// Display face for the few big things: the ticket time, the wordmark, totals.
const miaadDisplay = TextStyle(fontFamily: 'Lalezar', fontWeight: FontWeight.w400, height: 1.2, color: MiaadColors.ink);

/// Shared Arabic-first theme for the student app and the admin panel.
/// Flat: no shadows, no gradients; lines separate things, the ticket is the one special surface.
ThemeData miaadTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: MiaadColors.ink).copyWith(
    primary: MiaadColors.ink,
    onPrimary: Colors.white,
    secondary: MiaadColors.amber,
    onSecondary: MiaadColors.ink,
    surface: MiaadColors.page,
    onSurface: MiaadColors.ink,
    outline: MiaadColors.line,
    outlineVariant: MiaadColors.line,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: miaadFont);
  final text = base.textTheme.apply(bodyColor: MiaadColors.ink, displayColor: MiaadColors.ink);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

  return base.copyWith(
    scaffoldBackgroundColor: MiaadColors.page,
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: text.bodyMedium?.copyWith(height: 1.5),
      bodySmall: text.bodySmall?.copyWith(color: MiaadColors.muted, height: 1.45),
    ),
    // Short, light transitions keep navigation feeling instant.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: MiaadColors.page,
      foregroundColor: MiaadColors.ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: miaadFont,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: MiaadColors.ink,
      ),
    ),
    // The one main action per screen: amber with ink text.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: MiaadColors.amber,
        foregroundColor: MiaadColors.ink,
        disabledBackgroundColor: MiaadColors.line,
        disabledForegroundColor: MiaadColors.muted,
        // Tall touch target; width comes from the parent (lists stretch it).
        minimumSize: const Size(64, 54),
        shape: shape,
        textStyle: const TextStyle(fontFamily: miaadFont, fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: MiaadColors.ink,
        minimumSize: const Size(64, 48),
        side: const BorderSide(color: MiaadColors.ink, width: 1.2),
        shape: shape,
        textStyle: const TextStyle(fontFamily: miaadFont, fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: MiaadColors.ink,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontFamily: miaadFont, fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: MiaadColors.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: EdgeInsets.zero,
    ),
    listTileTheme: const ListTileThemeData(iconColor: MiaadColors.ink, contentPadding: EdgeInsets.zero),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: MiaadColors.page,
      indicatorColor: MiaadColors.amber,
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: miaadFont,
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? MiaadColors.ink : MiaadColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? MiaadColors.ink : MiaadColors.muted),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: MiaadColors.ink,
      indicatorColor: MiaadColors.amber,
      selectedIconTheme: IconThemeData(color: MiaadColors.ink),
      unselectedIconTheme: IconThemeData(color: Color(0xFFB9B8D6)),
      selectedLabelTextStyle: TextStyle(fontFamily: miaadFont, color: Colors.white, fontWeight: FontWeight.w700),
      unselectedLabelTextStyle: TextStyle(fontFamily: miaadFont, color: Color(0xFFB9B8D6)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MiaadColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MiaadColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: MiaadColors.ink, width: 1.6),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: MiaadColors.ink,
        selectedForegroundColor: Colors.white,
        foregroundColor: MiaadColors.ink,
        side: const BorderSide(color: MiaadColors.line),
        textStyle: const TextStyle(fontFamily: miaadFont, fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      side: BorderSide(color: MiaadColors.line),
      labelStyle: TextStyle(fontFamily: miaadFont, color: MiaadColors.ink),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: MiaadColors.ink,
      contentTextStyle: TextStyle(fontFamily: miaadFont, color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(color: MiaadColors.line, space: 1, thickness: 1),
  );
}

/// Arabic, right-to-left.
const miaadLocale = Locale('ar', 'EG');
