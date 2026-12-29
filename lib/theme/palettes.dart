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
  ThemePalette(id: 'grad_neon_mvt', name: 'Neon MVT', isGradient: true, c1: Color(0xFFF03098), c2: Color(0xFF9040C0), c3: Color(0xFF30C0E0)),
  ThemePalette(id: 'grad_sunset', name: 'Sunset Fire', isGradient: true, c1: Color(0xFFFF5E3A), c2: Color(0xFFFF2A68), c3: Color(0xFFFFB347)),
  ThemePalette(id: 'grad_aurora', name: 'Aurora Mint', isGradient: true, c1: Color(0xFF00F5A0), c2: Color(0xFF00D9F5), c3: Color(0xFF6C5CE7)),
  ThemePalette(id: 'grad_ocean', name: 'Ocean Breeze', isGradient: true, c1: Color(0xFF0093E9), c2: Color(0xFF4FACFE), c3: Color(0xFF80D0C7)),
  ThemePalette(id: 'grad_cyber_gold', name: 'Cyber Gold', isGradient: true, c1: Color(0xFFF7971E), c2: Color(0xFFFFD200), c3: Color(0xFFFF6A00)),
  ThemePalette(id: 'grad_crimson', name: 'Crimson Rose', isGradient: true, c1: Color(0xFFFF416C), c2: Color(0xFFE91E63), c3: Color(0xFFFF4B2B)),
  ThemePalette(id: 'grad_emerald', name: 'Emerald Pulse', isGradient: true, c1: Color(0xFF11998E), c2: Color(0xFF38EF7D), c3: Color(0xFF00C9A7)),
  ThemePalette(id: 'grad_indigo', name: 'Indigo Sky', isGradient: true, c1: Color(0xFF5F72BD), c2: Color(0xFF9B23EA), c3: Color(0xFF48C6EF)),
  ThemePalette(id: 'grad_peach', name: 'Peach Glow', isGradient: true, c1: Color(0xFFFF9A8B), c2: Color(0xFFFF6A88), c3: Color(0xFFFFB199)),
  ThemePalette(id: 'grad_violet_ice', name: 'Violet Ice', isGradient: true, c1: Color(0xFFB721FF), c2: Color(0xFF7C3AED), c3: Color(0xFF21D4FD)),
];

const List<ThemePalette> solidPalettes = [
  ThemePalette(id: 'solid_magenta', name: 'Magenta', isGradient: false, c1: Color(0xFFF03098), c2: Color(0xFFF03098), c3: Color(0xFFF03098)),
  ThemePalette(id: 'solid_violet', name: 'Violet', isGradient: false, c1: Color(0xFF9040C0), c2: Color(0xFF9040C0), c3: Color(0xFF9040C0)),
  ThemePalette(id: 'solid_cyan', name: 'Cyan', isGradient: false, c1: Color(0xFF30C0E0), c2: Color(0xFF30C0E0), c3: Color(0xFF30C0E0)),
  ThemePalette(id: 'solid_blue', name: 'Blue', isGradient: false, c1: Color(0xFF3B82F6), c2: Color(0xFF3B82F6), c3: Color(0xFF3B82F6)),
  ThemePalette(id: 'solid_emerald', name: 'Emerald', isGradient: false, c1: Color(0xFF10B981), c2: Color(0xFF10B981), c3: Color(0xFF10B981)),
  ThemePalette(id: 'solid_amber', name: 'Amber', isGradient: false, c1: Color(0xFFF59E0B), c2: Color(0xFFF59E0B), c3: Color(0xFFF59E0B)),
  ThemePalette(id: 'solid_rose', name: 'Rose', isGradient: false, c1: Color(0xFFF43F5E), c2: Color(0xFFF43F5E), c3: Color(0xFFF43F5E)),
  ThemePalette(id: 'solid_orange', name: 'Orange', isGradient: false, c1: Color(0xFFF97316), c2: Color(0xFFF97316), c3: Color(0xFFF97316)),
  ThemePalette(id: 'solid_indigo', name: 'Indigo', isGradient: false, c1: Color(0xFF6366F1), c2: Color(0xFF6366F1), c3: Color(0xFF6366F1)),
  ThemePalette(id: 'solid_silver', name: 'Silver', isGradient: false, c1: Color(0xFFCBD5E1), c2: Color(0xFFCBD5E1), c3: Color(0xFFCBD5E1)),
];

ThemePalette paletteById(String id) {
  for (final p in [...gradientPalettes, ...solidPalettes]) {
    if (p.id == id) return p;
  }
  return gradientPalettes.first;
}
