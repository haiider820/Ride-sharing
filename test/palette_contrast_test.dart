import 'package:co_ride/theme/co_ride_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haider_ui/haider_ui.dart';

/// WCAG contrast: relative luminance + ratio, computed the same way the
/// WCAG spec defines it. Every colour used as text must be 4.5+ against
/// the background and both surface steps (DESIGN.md Rule 4).
double _luminance(int argb) {
  double channel(int c) {
    final v = c / 255;
    return v <= 0.03928
        ? v / 12.92
        : ((v + 0.055) / 1.055) * ((v + 0.055) / 1.055);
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
    expect(
      p.background.toARGB32(),
      isNot(HaiderApp.cloudsBin.palette.background.toARGB32()),
    );
    expect(
      p.background.toARGB32(),
      isNot(HaiderApp.aquapura.palette.background.toARGB32()),
    );
    expect(
      p.background.toARGB32(),
      isNot(HaiderApp.fleetFlow.palette.background.toARGB32()),
    );
    expect(
      p.background.toARGB32(),
      isNot(HaiderApp.taxMate.palette.background.toARGB32()),
    );
    expect(
      p.primary.toARGB32(),
      isNot(HaiderApp.cloudsBin.palette.primary.toARGB32()),
    );
    expect(
      p.primary.toARGB32(),
      isNot(HaiderApp.aquapura.palette.primary.toARGB32()),
    );
    expect(
      p.primary.toARGB32(),
      isNot(HaiderApp.fleetFlow.palette.primary.toARGB32()),
    );
    expect(
      p.primary.toARGB32(),
      isNot(HaiderApp.taxMate.palette.primary.toARGB32()),
    );
  });

  for (final entry in surfaces.entries) {
    test('primary is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(p.primary.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('accent is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(p.accent.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('body text is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(HaiderPalette.bodyText.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('muted text is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(HaiderPalette.mutedText.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('success / warning / danger are 4.5+ on ${entry.key}', () {
      expect(
        _contrast(HaiderStatus.success.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(HaiderStatus.warning.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(HaiderStatus.danger.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
  }

  test('primary text on a primary button is 4.5+', () {
    // Button face is primary, label is the background colour.
    expect(
      _contrast(p.background.toARGB32(), p.primary.toARGB32()),
      greaterThanOrEqualTo(4.5),
    );
  });

  // The optional light theme must hold the same bar: its ink and the darker
  // status shades are what the kit actually draws on light surfaces.
  final light = CoRidePalette.lightPalette;
  final lightSurfaces = {
    'light background': light.background,
    'light surface': light.surface,
    'light surfaceHigh': light.surfaceHigh,
  };

  test('light palette really is light', () {
    expect(light.isLight, isTrue);
  });

  for (final entry in lightSurfaces.entries) {
    test('primary is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(light.primary.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('accent is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(light.accent.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('ink is 4.5+ on ${entry.key}', () {
      expect(
        _contrast(light.ink.toARGB32(), entry.value.toARGB32()),
        greaterThanOrEqualTo(4.5),
      );
    });
    test('light status colours are 4.5+ on ${entry.key}', () {
      // neutral IS the kit's muted ink (checked on its own below), which the
      // kit tunes for the background, not every surface step.
      for (final kind in const [
        HaiderStatusKind.success,
        HaiderStatusKind.warning,
        HaiderStatusKind.danger,
        HaiderStatusKind.info,
      ]) {
        expect(
          _contrast(
            HaiderStatus.of(kind, light).toARGB32(),
            entry.value.toARGB32(),
          ),
          greaterThanOrEqualTo(4.5),
          reason: '$kind',
        );
      }
    });
  }

  test('muted ink is 4.5+ on the light background', () {
    expect(
      _contrast(light.inkMuted.toARGB32(), light.background.toARGB32()),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('light primary and danger button labels are 4.5+', () {
    expect(
      _contrast(light.background.toARGB32(), light.primary.toARGB32()),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(
        light.background.toARGB32(),
        HaiderStatus.of(HaiderStatusKind.danger, light).toARGB32(),
      ),
      greaterThanOrEqualTo(4.5),
    );
  });
}
