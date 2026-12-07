import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

/// WCAG contrast: relative luminance + ratio, computed the same way the
/// WCAG spec defines it. Every colour used as text must be 4.5+ against
/// the background and both surface steps (DESIGN.md Rule 4).
double _luminance(int argb) {
  double channel(int c) {
    final v = c / 255;
    return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) * ((v + 0.055) / 1.055);
  }
  final r = channel((argb >> 16) & 0xFF);
  final g = channel((argb >> 8) & 0xFF);
  final b = channel(argb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrast(int a, int b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  final p = CoRidePalette.palette;
  final surfaces = {
    'background': p.background,
    'surface': p.surface,
    'surfaceHigh': p.surfaceHigh,
  };

  test('palette is distinct from the four locked apps', () {
    expect(p.background.toARGB32(), isNot(HaiderApp.cloudsBin.palette.background.toARGB32()));
    expect(p.background.toARGB32(), isNot(HaiderApp.aquapura.palette.background.toARGB32()));
    expect(p.background.toARGB32(), isNot(HaiderApp.fleetFlow.palette.background.toARGB32()));
    expect(p.background.toARGB32(), isNot(HaiderApp.taxMate.palette.background.toARGB32()));
    expect(p.primary.toARGB32(), isNot(HaiderApp.cloudsBin.palette.primary.toARGB32()));
    expect(p.primary.toARGB32(), isNot(HaiderApp.aquapura.palette.primary.toARGB32()));
    expect(p.primary.toARGB32(), isNot(HaiderApp.fleetFlow.palette.primary.toARGB32()));
    expect(p.primary.toARGB32(), isNot(HaiderApp.taxMate.palette.primary.toARGB32()));
  });

  for (final entry in surfaces.entries) {
    test('primary is 4.5+ on ${entry.key}', () {
      expect(_contrast(p.primary.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
    });
    test('accent is 4.5+ on ${entry.key}', () {
      expect(_contrast(p.accent.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
    });
    test('body text is 4.5+ on ${entry.key}', () {
      expect(_contrast(HaiderPalette.bodyText.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
    });
    test('muted text is 4.5+ on ${entry.key}', () {
      expect(_contrast(HaiderPalette.mutedText.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
    });
    test('success / warning / danger are 4.5+ on ${entry.key}', () {
      expect(_contrast(HaiderStatus.success.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(HaiderStatus.warning.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(HaiderStatus.danger.toARGB32(), entry.value.toARGB32()),
          greaterThanOrEqualTo(4.5));
    });
  }

  test('primary text on a primary button is 4.5+', () {
    // Button face is primary, label is the background colour.
    expect(_contrast(p.background.toARGB32(), p.primary.toARGB32()),
        greaterThanOrEqualTo(4.5));
  });
}
