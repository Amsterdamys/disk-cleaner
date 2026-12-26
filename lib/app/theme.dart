import 'package:flutter/material.dart';

import '../engine/items/item.dart';
import '../engine/plan/shelf.dart';

/// The look of docs/design/reference.html (design §7.0).
const fontFamily = '.AppleSystemUIFont';

const windowColors = [Color(0xFF1A1538), Color(0xFF2B1F63), Color(0xFF3A2580)];
const textColor = Color(0xFFFFFFFF);
const mutedColor = Color(0xFFB6AEDD);
const accentColor = Color(0xFF8B6CFF);

/// For buttons without a gradient and links.
const accentTextColor = Color(0xFFD3C7FF);

/// Only for something that failed.
const failColor = Color(0xFFFF9B9B);
const panelColor = Color(0x12FFFFFF);
const lineColor = Color(0x1FFFFFFF);
const buttonColors = [Color(0xFF7A55F5), Color(0xFFB044D8)];

/// Green, amber and blue mean these, or the shelf of the same ease, and nothing else.
Color tierColor(Tier tier) => switch (tier) {
  Tier.t0 => const Color(0xFF34D399),
  Tier.t1 => const Color(0xFFFBBF24),
  Tier.t2 => const Color(0xFF60A5FA),
  Tier.notOffered => mutedColor,
};

/// The easiest is green, what a person has to judge is blue; what stays has no colour.
Color shelfColor(Shelf shelf) => tierColor(switch (shelf) {
  Shelf.temporary => Tier.t0,
  Shelf.forgotten => Tier.t1,
  Shelf.look => Tier.t2,
  Shelf.busy || Shelf.stays => Tier.notOffered,
});

String tierWord(Tier tier) => switch (tier) {
  Tier.t0 => 'Safe to remove',
  Tier.t1 => 'Probably safe',
  Tier.t2 => 'Check first',
  Tier.notOffered => 'Leave alone',
};

const smallRadius = 10.0, mediumRadius = 14.0, largeRadius = 20.0;

const titleStyle = TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -.26);
const headingStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
const mutedStyle = TextStyle(color: mutedColor);
const smallStyle = TextStyle(color: mutedColor, fontSize: 13);

const _hand = ButtonStyle(mouseCursor: WidgetStateMouseCursor.clickable);

ThemeData appTheme() {
  const scheme = ColorScheme.dark(
    primary: accentColor,
    onPrimary: textColor,
    surface: Color(0xFF2A2058),
    onSurface: textColor,
    onSurfaceVariant: mutedColor,
    outline: lineColor,
    error: failColor,
  );
  const body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    height: 1.4,
    letterSpacing: 0, // Material spreads the letters; the system font does not need it
    color: textColor,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: windowColors.first,
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    textTheme: const TextTheme(bodyMedium: body, bodyLarge: body),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: accentTextColor,
      selectionColor: Color(0x668B6CFF),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      textStyle: body.copyWith(fontSize: 13),
      decoration: BoxDecoration(
        color: const Color(0xFF453684),
        borderRadius: BorderRadius.circular(8),
      ),
    ),
    scrollbarTheme: const ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(Color(0x40FFFFFF)),
      thickness: WidgetStatePropertyAll(7),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: panelColor,
      hintStyle: mutedStyle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(smallRadius),
        borderSide: const BorderSide(color: lineColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(smallRadius),
        borderSide: const BorderSide(color: accentTextColor, width: 2),
      ),
    ),
    // A hand over everything that can be pressed; Material shows it only on the web.
    textButtonTheme: const TextButtonThemeData(style: _hand),
    iconButtonTheme: const IconButtonThemeData(style: _hand),
    checkboxTheme: const CheckboxThemeData(
      mouseCursor: WidgetStateMouseCursor.clickable,
      side: BorderSide(color: mutedColor, width: 1.5),
    ),
    switchTheme: SwitchThemeData(
      mouseCursor: WidgetStateMouseCursor.clickable,
      thumbColor: const WidgetStatePropertyAll(textColor),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? accentColor : const Color(0x33FFFFFF),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF2E2266),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(largeRadius),
        side: const BorderSide(color: lineColor),
      ),
      titleTextStyle: body.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
      contentTextStyle: body,
    ),
  );
}
