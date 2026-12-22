import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// OpenMeeting's colours: paper and ink, a seal red for the council, a
/// highlighter yellow for what is mine and a leaf green for the caucus.
@immutable
class OmColors extends ThemeExtension<OmColors> {
  const OmColors({
    required this.paper,
    required this.card,
    required this.ink,
    required this.muted,
    required this.line,
    required this.seal,
    required this.live,
    required this.mine,
    required this.mineInk,
    required this.caucus,
    required this.caucusInk,
    required this.done,
    required this.warn,
    required this.onSeal,
    required this.edge,
  });

  final Color paper;
  final Color card;
  final Color ink;
  final Color muted;
  final Color line;
  final Color seal;
  final Color live;
  final Color mine;
  final Color mineInk;
  final Color caucus;
  final Color caucusInk;
  final Color done;

  /// Besloten, and a vote that ended in a tie.
  final Color warn;

  /// Text on a button filled with [seal], [done] or [live].
  final Color onSeal;

  /// The outline of a text field: 3:1 against the paper and the card, where
  /// [line] only divides (WCAG 1.4.11).
  final Color edge;

  static const light = OmColors(
    paper: Color(0xFFF5F2EC),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF1D1C1A),
    muted: Color(0xFF65615A),
    line: Color(0xFFE3DED4),
    seal: Color(0xFFB23A26),
    live: Color(0xFFBE1C32),
    mine: Color(0xFFFFF3C4),
    mineInk: Color(0xFF7A5A00),
    caucus: Color(0xFFE6F0DD),
    caucusInk: Color(0xFF3B6420),
    done: Color(0xFF246B41),
    warn: Color(0xFF8A5000),
    onSeal: Color(0xFFFFFFFF),
    edge: Color(0xFF857F74),
  );

  static const dark = OmColors(
    paper: Color(0xFF161513),
    card: Color(0xFF211F1C),
    ink: Color(0xFFF1EDE6),
    muted: Color(0xFFA39E94),
    line: Color(0xFF34312C),
    seal: Color(0xFFE87A64),
    live: Color(0xFFFF5A6E),
    mine: Color(0xFF3A3115),
    mineInk: Color(0xFFF2D27A),
    caucus: Color(0xFF223018),
    caucusInk: Color(0xFFA9D18A),
    done: Color(0xFF6CC48F),
    warn: Color(0xFFF0B45C),
    onSeal: Color(0xFF1A0E0B),
    edge: Color(0xFF8A8479),
  );

  /// The same colours with [color] for the council, instead of the seal red.
  OmColors withSeal(Color color) => OmColors(
        paper: paper,
        card: card,
        ink: ink,
        muted: muted,
        line: line,
        seal: color,
        live: live,
        mine: mine,
        mineInk: mineInk,
        caucus: caucus,
        caucusInk: caucusInk,
        done: done,
        warn: warn,
        onSeal: onSeal,
        edge: edge,
      );

  @override
  OmColors copyWith() => this;

  @override
  OmColors lerp(ThemeExtension<OmColors>? other, double t) =>
      t < 0.5 ? this : (other as OmColors? ?? this);
}

extension OmTheme on BuildContext {
  OmColors get om => Theme.of(this).extension<OmColors>()!;
}

/// How [a] stands out against [b], from 1 to 21 (WCAG 1.4.3).
double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// [brand] as text and buttons can carry it: darker, or lighter in the dark
/// theme, until it reads as well as the app's own colour.
Color readableBrand(Color brand, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = dark ? OmColors.dark : OmColors.light;
  final behind = dark ? c.card : c.paper;
  final enough = contrast(c.seal, behind);
  var hsl = HSLColor.fromColor(brand);
  while (contrast(hsl.toColor(), behind) < enough) {
    final next = hsl.lightness + (dark ? 0.01 : -0.01);
    if (next <= 0 || next >= 1) break;
    hsl = hsl.withLightness(next);
  }
  return hsl.toColor();
}

/// The app's theme, in the council's colour [brand] (RRGGBB) when it has one.
ThemeData omTheme(Brightness brightness, {int? brand}) {
  final own = brightness == Brightness.dark ? OmColors.dark : OmColors.light;
  final c = brand == null
      ? own
      : own.withSeal(readableBrand(Color(0xFF000000 | brand), brightness));
  final scheme = ColorScheme.fromSeed(
    seedColor: c.seal,
    brightness: brightness,
    surface: c.paper,
    primary: c.seal,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: c.paper,
    extensions: [c],
  );
  final text = base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink);
  final menuStyle = MenuStyle(
    backgroundColor: WidgetStatePropertyAll(c.card),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  );
  return base.copyWith(
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium
          ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineSmall: text.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    // Swipe from the left edge goes back one level, on every platform.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemBars(brightness),
      backgroundColor: c.paper,
      foregroundColor: c.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.line),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.card, surfaceTintColor: Colors.transparent),
    dialogTheme: DialogThemeData(
        backgroundColor: c.card, surfaceTintColor: Colors.transparent),
    dividerTheme: DividerThemeData(color: c.line, space: 1, thickness: 1),
    // Rounded hover and press highlights, like the cards and buttons.
    listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    expansionTileTheme: ExpansionTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      collapsedShape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // Menus and dropdowns on the card colour (white), not Material's tinted
    // surface.
    menuTheme: MenuThemeData(style: menuStyle),
    dropdownMenuTheme: DropdownMenuThemeData(menuStyle: menuStyle),
    popupMenuTheme:
        PopupMenuThemeData(color: c.card, surfaceTintColor: Colors.transparent),
    canvasColor: c.card,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.card,
      indicatorColor: c.seal.withValues(alpha: 0.14),
      surfaceTintColor: Colors.transparent,
      // The current tab also in colour and weight: the pill behind its icon
      // is too light to go by (WCAG 1.4.11).
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? c.seal : c.ink)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
          fontSize: 12,
          letterSpacing: 0,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: s.contains(WidgetState.selected) ? c.seal : c.ink)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      indicatorColor: c.seal.withValues(alpha: 0.14),
      selectedIconTheme: IconThemeData(color: c.seal),
      unselectedIconTheme: IconThemeData(color: c.ink),
      selectedLabelTextStyle:
          TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.seal),
      unselectedLabelTextStyle:
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: BorderSide(color: c.line),
      backgroundColor: c.card,
      labelStyle: TextStyle(color: c.ink, fontWeight: FontWeight.w600),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.seal,
        foregroundColor: c.onSeal,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: c.line),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.edge)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.edge)),
    ),
  );
}

/// The status and navigation bars: dark icons on a light app, light icons
/// on a dark one, over a see-through bar (Android draws edge to edge).
SystemUiOverlayStyle systemBars(Brightness brightness) {
  final light = brightness == Brightness.light;
  final icons = light ? Brightness.dark : Brightness.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: icons,
    statusBarBrightness: brightness,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  );
}
