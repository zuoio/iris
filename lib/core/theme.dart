import 'package:material_ui/material_ui.dart';

ThemeData irisTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xffad4826),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xffffa780) : const Color(0xff9c3b18),
        onPrimary: dark ? const Color(0xff3a1608) : Colors.white,
        surface: dark ? const Color(0xff201d1a) : const Color(0xfffaf7f1),
        onSurface: dark ? const Color(0xfff5ece2) : const Color(0xff261e19),
      );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      centerTitle: false,
      elevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.secondaryContainer,
    ),
  );
}
