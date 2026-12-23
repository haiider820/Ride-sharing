import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

/// CO-Ride palette, tuned to Apple's system colours.
///
/// The Haider kit derives everything from three colours, so a subclass fills
/// in the exact iOS surfaces instead of the kit's tinted steps:
///
/// - light: grouped background #F2F2F7, white cards, label #1C1C1E,
///   secondary label #616166, separator #D8D8DE, system blue.
/// - dark: true black background, #1C1C1E cards, white labels,
///   #2C2C2E raised surfaces, the dark-mode system blue.
///
/// Primary/accent are deliberately chosen to pass the kit's 4.5:1 rule for
/// anything used as text (test/palette_contrast_test.dart).
abstract final class CoRidePalette {
  static const HaiderPalette palette = _ApplePalette(
    name: 'CO-Ride Dark',
    background: Color(0xFF000000), // systemBackground (dark)
    primary: Color(0xFFF5F5F7), // monochrome: white actions in the dark
    accent: Color(0xFFFFB340), // systemOrange (dark)
  );

  /// The Apple-style light theme, and the app default. Monochrome ink for
  /// actions (the black that reads as premium) with one bronze accent.
  static const HaiderPalette lightPalette = _ApplePalette(
    name: 'CO-Ride Light',
    background: Color(0xFFF2F2F7), // systemGroupedBackground
    primary: Color(0xFF1C1C1E), // label / ink black
    accent: Color(0xFF7A5200), // accessible bronze
  );

  static ThemeData get theme => _appleTheme(palette);

  static ThemeData get lightTheme => _appleTheme(lightPalette);

  /// The kit's theme with Apple's shape, motion and component defaults on
  /// top: hairline-free cards, centred nav titles, iOS page transitions and
  /// flat (no ripple) taps.
  static ThemeData _appleTheme(HaiderPalette p) {
    final base = HaiderTheme.fromPalette(p);
    return base.copyWith(
      // iOS has no Material ripple; the pressed highlight is enough.
      splashFactory: NoSplash.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: base.appBarTheme.copyWith(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 48,
        backgroundColor: p.background,
        titleTextStyle: HaiderText.section.copyWith(
          color: p.ink,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: p.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        backgroundColor: p.ink,
        contentTextStyle: HaiderText.small.copyWith(color: p.background),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: p.surface,
        height: 68,
        // iOS tab bars have no selected pill - only the tinted icon/label.
        indicatorColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: p.surfaceHigh,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: HaiderSpacing.s16,
          vertical: HaiderSpacing.s16,
        ),
        hintStyle: HaiderText.body.copyWith(color: p.inkMuted),
        labelStyle: HaiderText.small.copyWith(
          color: p.inkMuted,
          fontWeight: FontWeight.w500,
        ),
        helperStyle: HaiderText.small.copyWith(color: p.inkMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.primary, width: 1.5),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.primary,
        selectionColor: p.primary.withValues(alpha: 0.18),
        selectionHandleColor: p.primary,
      ),
    );
  }
}

/// The kit's palette contract, filled with Apple's exact surfaces.
class _ApplePalette extends HaiderPalette {
  const _ApplePalette({
    required super.name,
    required super.background,
    required super.primary,
    required super.accent,
  });

  @override
  Color get ink => isLight
      ? const Color(0xFF1C1C1E) // label
      : const Color(0xFFFFFFFF);

  @override
  Color get inkMuted => isLight
      ? const Color(0xFF55555A) // secondaryLabel (opaque, 4.5+)
      : const Color(0xFF9B9BA1);

  @override
  Color get surface => isLight
      ? const Color(0xFFFFFFFF) // secondarySystemGroupedBackground
      : const Color(0xFF1C1C1E); // secondarySystemBackground

  @override
  Color get surfaceHigh => isLight
      ? const Color(0xFFE9E9EE) // tertiarySystemFill
      : const Color(0xFF2C2C2E); // tertiarySystemBackground

  @override
  Color get border => isLight
      ? const Color(0xFFD8D8DE) // separator
      : const Color(0xFF3A3A3C);
}
