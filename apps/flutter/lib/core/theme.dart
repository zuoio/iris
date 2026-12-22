import 'package:material_ui/material_ui.dart';

/// Paper and ink are the functional surfaces; persimmon is reserved for emphasis.
ThemeData irisTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final paper = Color(dark ? 0xff201e1a : 0xfff3efe7),
      ink = Color(dark ? 0xfff4efe6 : 0xff1a1814);
  final face = Color(dark ? 0xff2c2924 : 0xfffffdf9),
      line = Color(dark ? 0xff474239 : 0xffdfd9ce);
  final cs =
      ColorScheme.fromSeed(
        seedColor: const Color(0xffe4542b),
        brightness: brightness,
      ).copyWith(
        primary: ink,
        onPrimary: paper,
        primaryContainer: ink,
        onPrimaryContainer: paper,
        secondary: ink,
        secondaryContainer: Color(dark ? 0xff484137 : 0xffeae3d7),
        onSecondaryContainer: ink,
        tertiary: Color(dark ? 0xffff986f : 0xffbf401b),
        tertiaryContainer: Color(dark ? 0xff3d2c22 : 0xfffbeee5),
        onTertiaryContainer: ink,
        surface: paper,
        onSurface: ink,
        onSurfaceVariant: Color(dark ? 0xffbeb5a7 : 0xff695f51),
        surfaceContainer: face,
        surfaceContainerLow: Color(dark ? 0xff282520 : 0xfff8f5ef),
        surfaceContainerHigh: Color(dark ? 0xff332f29 : 0xffede7dd),
        surfaceContainerHighest: Color(dark ? 0xff3b372f : 0xffe6dfd3),
        surfaceContainerLowest: face,
        surfaceTint: Colors.transparent,
        outlineVariant: line,
        outline: Color(dark ? 0xff847b70 : 0xff9f9586),
      );
  final radius = BorderRadius.circular(14);
  return ThemeData(
    colorScheme: cs,
    scaffoldBackgroundColor: paper,
    fontFamily: 'Manrope',
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 18,
      titleTextStyle: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: face,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.tertiary, width: 1.5),
      ),
    ),
    cardTheme: CardThemeData(
      color: face,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: line),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: cs.surfaceContainerLow,
      selectedColor: ink,
      secondarySelectedColor: ink,
      checkmarkColor: paper,
      // RawChip resolves the label color after merging its text styles.
      labelStyle: TextStyle(
        fontSize: 13,
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected) ? paper : ink,
        ),
      ),
      secondaryLabelStyle: TextStyle(color: paper, fontSize: 13),
      side: BorderSide(color: line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cs.surfaceContainerLowest,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: face,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}
