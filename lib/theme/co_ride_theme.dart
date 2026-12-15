import 'package:flutter/material.dart';
import 'package:haider_ui/haider_ui.dart';

/// CO-Ride palette (APP_BRIEF.md §3). Deep slate-indigo background, road
/// orange primary, sky accent. Distinct from the four locked apps
/// (CloudsBin navy/cyan-violet, Aquapura deep-sea/sky-coral, FleetFlow
/// green-teal/amber, TaxMate warm charcoal/emerald-gold).
///
/// Contrast is verified in test/palette_contrast_test.dart — every colour
/// used as text is 4.5+ against background, surface and surfaceHigh.
abstract final class CoRidePalette {
  static const HaiderPalette palette = HaiderPalette(
    name: 'CO-Ride',
    background: Color(0xFF12102B), // deep slate-indigo
    primary: Color(0xFFFF8A3D), // road orange
    accent: Color(0xFF7DD3FC), // sky
  );

  /// Optional light theme (never the default): warm paper background with
  /// a darker road orange and a deep sky accent, so every colour keeps its
  /// 4.5+ contrast on light surfaces.
  static const HaiderPalette lightPalette = HaiderPalette(
    name: 'CO-Ride Light',
    background: Color(0xFFFFFAF5), // warm paper
    primary: Color(0xFF9A3412), // burnt orange
    accent: Color(0xFF075985), // deep sky
  );

  static ThemeData get theme => HaiderTheme.fromPalette(palette);

  static ThemeData get lightTheme => HaiderTheme.fromPalette(lightPalette);
}
