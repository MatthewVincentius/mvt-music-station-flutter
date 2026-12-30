import 'package:flutter/material.dart';

class ThemePalette {
  final String id;
  final String name;
  final bool isGradient;
  final Color c1;
  final Color c2;
  final Color c3;

  const ThemePalette({
    required this.id,
    required this.name,
    required this.isGradient,
    required this.c1,
    required this.c2,
    required this.c3,
  });

  Color sample(double t) {
    if (!isGradient) return c1;
    final clamped = t.clamp(0.0, 1.0);
    if (clamped < 0.5) {
      return Color.lerp(c1, c2, clamped * 2.0)!;
    }
    return Color.lerp(c2, c3, (clamped - 0.5) * 2.0)!;
  }

  Color tintDark(Color accent, Color base, double amount, [double opacity = 1.0]) {
    final c = Color.lerp(base, accent, amount)!;
    return c.withOpacity(opacity);
  }

  Color get bgRoot => const Color(0xFF000000);
  Color get bgSurface => const Color(0xFF0A0A12);
  Color get bgBar => const Color(0xEB0A0A12);
  Color get borderStrong => c2.withOpacity(0.48);
  Color get softPrimary => c1.withOpacity(0.20);
  Color get softSecondary => c3.withOpacity(0.18);

  Color bgRootFor(bool darkMode) =>
      darkMode ? const Color(0xFF000000) : tintDark(c2, const Color(0xFF0B0E1A), 0.14);

  Color bgSurfaceFor(bool darkMode) =>
      darkMode ? const Color(0xFF0A0A12) : tintDark(c2, const Color(0xFF181C30), 0.14, 0.88);

  Color bgCardFor(bool darkMode) =>
      darkMode ? const Color(0xFF0F0F18) : Colors.white.withOpacity(0.08);

  Color bgBarFor(bool darkMode) =>
      darkMode ? const Color(0xF00A0A12) : tintDark(c1, const Color(0xFF14182B), 0.16, 0.90);

  Color borderStrongFor(bool darkMode) =>
      darkMode ? c2.withOpacity(0.50) : Colors.white.withOpacity(0.22);

  Color neonBorder(Color accent, bool darkMode) =>
      darkMode ? accent.withOpacity(0.52) : accent.withOpacity(0.38);
}

const List<ThemePalette> gradientPalettes = [
  ThemePalette(id: 'grad_neon_mvt', name: 'Neon MVT', isGradient: true, c1: Color(0xFFf03098), c2: Color(0xFF9040c0), c3: Color(0xFF30c0e0)),
  ThemePalette(id: 'grad_sunset', name: 'Sunset Fire', isGradient: true, c1: Color(0xFFff512f), c2: Color(0xFFdd2476), c3: Color(0xFFffb347)),
  ThemePalette(id: 'grad_aurora', name: 'Aurora Borealis', isGradient: true, c1: Color(0xFF00f5a0), c2: Color(0xFF00d9f5), c3: Color(0xFF7c3aed)),
  ThemePalette(id: 'grad_solar_gold', name: 'Solar Gold', isGradient: true, c1: Color(0xFFf7971e), c2: Color(0xFFffd200), c3: Color(0xFFff6a00)),
  ThemePalette(id: 'grad_deep_ocean', name: 'Deep Ocean', isGradient: true, c1: Color(0xFF0072ff), c2: Color(0xFF00c6ff), c3: Color(0xFF0f766e)),
  ThemePalette(id: 'grad_matcha_cream', name: 'Matcha Mint', isGradient: true, c1: Color(0xFF84cc16), c2: Color(0xFF10b981), c3: Color(0xFF065f46)),
  ThemePalette(id: 'grad_sakura', name: 'Sakura Blossom', isGradient: true, c1: Color(0xFFff9a9e), c2: Color(0xFFfad0c4), c3: Color(0xFFf472b6)),
  ThemePalette(id: 'grad_crimson_eclipse', name: 'Crimson Eclipse', isGradient: true, c1: Color(0xFFdc2626), c2: Color(0xFF7f1d1d), c3: Color(0xFFf97316)),
  ThemePalette(id: 'grad_cyber_lime', name: 'Cyber Lime', isGradient: true, c1: Color(0xFFa3e635), c2: Color(0xFF22d3ee), c3: Color(0xFF3b82f6)),
  ThemePalette(id: 'grad_royal_velvet', name: 'Royal Velvet', isGradient: true, c1: Color(0xFF4c1d95), c2: Color(0xFF9333ea), c3: Color(0xFFeab308)),
  ThemePalette(id: 'grad_nordic_ice', name: 'Nordic Ice', isGradient: true, c1: Color(0xFFe0f2fe), c2: Color(0xFF7dd3fc), c3: Color(0xFF6366f1)),
  ThemePalette(id: 'grad_coffee_bronze', name: 'Coffee Bronze', isGradient: true, c1: Color(0xFFd97706), c2: Color(0xFF78350f), c3: Color(0xFFfcd34d)),
  ThemePalette(id: 'grad_synthwave', name: 'Synthwave 84', isGradient: true, c1: Color(0xFFff00cc), c2: Color(0xFF333399), c3: Color(0xFF00ffff)),
  ThemePalette(id: 'grad_coral_reef', name: 'Coral Reef', isGradient: true, c1: Color(0xFFfb7185), c2: Color(0xFFf59e0b), c3: Color(0xFF14b8a6)),
  ThemePalette(id: 'grad_graphite_pearl', name: 'Graphite Pearl', isGradient: true, c1: Color(0xFF94a3b8), c2: Color(0xFFe2e8f0), c3: Color(0xFF475569)),
  ThemePalette(id: 'grad_forest_ember', name: 'Forest Ember', isGradient: true, c1: Color(0xFF15803d), c2: Color(0xFFca8a04), c3: Color(0xFFb91c1c)),
];

const List<ThemePalette> solidPalettes = [
  ThemePalette(id: 'solid_magenta', name: 'Magenta', isGradient: false, c1: Color(0xFFf03098), c2: Color(0xFFf03098), c3: Color(0xFFf03098)),
  ThemePalette(id: 'solid_crimson', name: 'Crimson Red', isGradient: false, c1: Color(0xFFef4444), c2: Color(0xFFef4444), c3: Color(0xFFef4444)),
  ThemePalette(id: 'solid_orange', name: 'Tangerine', isGradient: false, c1: Color(0xFFf97316), c2: Color(0xFFf97316), c3: Color(0xFFf97316)),
  ThemePalette(id: 'solid_amber', name: 'Amber Gold', isGradient: false, c1: Color(0xFFf59e0b), c2: Color(0xFFf59e0b), c3: Color(0xFFf59e0b)),
  ThemePalette(id: 'solid_yellow', name: 'Sunbeam Yellow', isGradient: false, c1: Color(0xFFfacc15), c2: Color(0xFFfacc15), c3: Color(0xFFfacc15)),
  ThemePalette(id: 'solid_lime', name: 'Acid Lime', isGradient: false, c1: Color(0xFF84cc16), c2: Color(0xFF84cc16), c3: Color(0xFF84cc16)),
  ThemePalette(id: 'solid_emerald', name: 'Emerald Green', isGradient: false, c1: Color(0xFF10b981), c2: Color(0xFF10b981), c3: Color(0xFF10b981)),
  ThemePalette(id: 'solid_teal', name: 'Deep Teal', isGradient: false, c1: Color(0xFF14b8a6), c2: Color(0xFF14b8a6), c3: Color(0xFF14b8a6)),
  ThemePalette(id: 'solid_cyan', name: 'Electric Cyan', isGradient: false, c1: Color(0xFF06b6d4), c2: Color(0xFF06b6d4), c3: Color(0xFF06b6d4)),
  ThemePalette(id: 'solid_blue', name: 'Cobalt Blue', isGradient: false, c1: Color(0xFF3b82f6), c2: Color(0xFF3b82f6), c3: Color(0xFF3b82f6)),
  ThemePalette(id: 'solid_indigo', name: 'Indigo', isGradient: false, c1: Color(0xFF6366f1), c2: Color(0xFF6366f1), c3: Color(0xFF6366f1)),
  ThemePalette(id: 'solid_violet', name: 'Royal Violet', isGradient: false, c1: Color(0xFF8b5cf6), c2: Color(0xFF8b5cf6), c3: Color(0xFF8b5cf6)),
  ThemePalette(id: 'solid_rose', name: 'Coral Rose', isGradient: false, c1: Color(0xFFf43f5e), c2: Color(0xFFf43f5e), c3: Color(0xFFf43f5e)),
  ThemePalette(id: 'solid_copper', name: 'Copper Bronze', isGradient: false, c1: Color(0xFFb45309), c2: Color(0xFFb45309), c3: Color(0xFFb45309)),
  ThemePalette(id: 'solid_silver', name: 'Titanium Silver', isGradient: false, c1: Color(0xFFcbd5e1), c2: Color(0xFFcbd5e1), c3: Color(0xFFcbd5e1)),
  ThemePalette(id: 'solid_pearl', name: 'Pure Pearl', isGradient: false, c1: Color(0xFFf8fafc), c2: Color(0xFFf8fafc), c3: Color(0xFFf8fafc)),
];

// Keep previously selected mobile palettes readable after upgrade.
const _legacy = <ThemePalette>[
  ThemePalette(id: 'grad_ocean', name: 'Ocean Breeze', isGradient: true, c1: Color(0xFF0093E9), c2: Color(0xFF4FACFE), c3: Color(0xFF80D0C7)),
  ThemePalette(id: 'grad_cyber_gold', name: 'Cyber Gold', isGradient: true, c1: Color(0xFFF7971E), c2: Color(0xFFFFD200), c3: Color(0xFFFF6A00)),
  ThemePalette(id: 'grad_crimson', name: 'Crimson Rose', isGradient: true, c1: Color(0xFFFF416C), c2: Color(0xFFE91E63), c3: Color(0xFFFF4B2B)),
  ThemePalette(id: 'grad_emerald', name: 'Emerald Pulse', isGradient: true, c1: Color(0xFF11998E), c2: Color(0xFF38EF7D), c3: Color(0xFF00C9A7)),
  ThemePalette(id: 'grad_indigo', name: 'Indigo Sky', isGradient: true, c1: Color(0xFF5F72BD), c2: Color(0xFF9B23EA), c3: Color(0xFF48C6EF)),
  ThemePalette(id: 'grad_peach', name: 'Peach Glow', isGradient: true, c1: Color(0xFFFF9A8B), c2: Color(0xFFFF6A88), c3: Color(0xFFFFB199)),
  ThemePalette(id: 'grad_violet_ice', name: 'Violet Ice', isGradient: true, c1: Color(0xFFB721FF), c2: Color(0xFF7C3AED), c3: Color(0xFF21D4FD)),
];

ThemePalette paletteById(String id) {
  for (final p in [...gradientPalettes, ...solidPalettes, ..._legacy]) {
    if (p.id == id) return p;
  }
  return gradientPalettes.first;
}
