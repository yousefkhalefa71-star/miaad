import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// Brand colours from the approved mock-up: deep navy, sunny yellow,
/// soft grey-blue background, clear status colours.
abstract final class MiaadColors {
  static const navy = Color(0xFF15294B);
  static const navySoft = Color(0xFF233D69);
  static const yellow = Color(0xFFF7C948);
  static const background = Color(0xFFF2F4F8);
  static const card = Colors.white;
  static const border = Color(0xFFE3E7EF);
  static const muted = Color(0xFF6B7385);

  static const paid = Color(0xFF1F9D57);
  static const paidBg = Color(0xFFE5F5EC);
  static const pending = Color(0xFFB26A00);
  static const pendingBg = Color(0xFFFFF3E0);
  static const cancelled = Color(0xFFC62828);
  static const cancelledBg = Color(0xFFFDECEC);
  static const info = Color(0xFF3563C9);
  static const infoBg = Color(0xFFE8EEFB);

  /// Kept for older call sites.
  static const brand = navy;
  static const accent = yellow;
}

/// Shared Arabic-first theme for the student app and the admin panel.
ThemeData miaadTheme({Brightness brightness = Brightness.light}) {
  final scheme = ColorScheme.fromSeed(seedColor: MiaadColors.navy, brightness: brightness).copyWith(
    primary: MiaadColors.navy,
    onPrimary: Colors.white,
    secondary: MiaadColors.yellow,
    onSecondary: MiaadColors.navy,
    surface: MiaadColors.background,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, visualDensity: VisualDensity.standard);
  final text = base.textTheme.apply(bodyColor: MiaadColors.navy, displayColor: MiaadColors.navy);

  // Platform fonts for now (SF Arabic on iOS, Noto on Android/web). A bundled
  // rounded Arabic font (e.g. Cairo) would match the mock-up more closely.
  return base.copyWith(
    scaffoldBackgroundColor: MiaadColors.background,
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: text.bodySmall?.copyWith(color: MiaadColors.muted),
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
      backgroundColor: MiaadColors.navy,
      foregroundColor: Colors.white,
      centerTitle: true,
      elevation: 0,
      titleTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: MiaadColors.navy,
        foregroundColor: Colors.white,
        // Tall touch target; width comes from the parent (lists stretch it).
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: MiaadColors.navy,
        minimumSize: const Size(64, 48),
        side: const BorderSide(color: MiaadColors.navy, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: MiaadColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: MiaadColors.border),
      ),
      margin: EdgeInsets.zero,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: MiaadColors.navy.withValues(alpha: 0.1),
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? MiaadColors.navy : MiaadColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? MiaadColors.navy : MiaadColors.muted),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: MiaadColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: MiaadColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: MiaadColors.border),
  );
}

/// Arabic, right-to-left.
const miaadLocale = Locale('ar', 'EG');
