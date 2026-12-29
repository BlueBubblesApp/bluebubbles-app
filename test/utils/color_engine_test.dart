import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bluebubbles/utils/color_engine/engine.dart';
import 'package:flutter/material.dart' as material;
import 'package:flutter_test/flutter_test.dart';

/// WCAG 2.1 contrast ratio between two opaque colors (range [1.0, 21.0]).
double _wcagContrast(ui.Color a, ui.Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Shortest angular distance between two hue angles in degrees, in [0, 180].
double _hueDelta(double h1, double h2) {
  final diff = ((h1 - h2) % 360 + 360) % 360;
  return diff > 180 ? 360 - diff : diff;
}

class _SrgbTargetScheme extends ColorScheme {
  const _SrgbTargetScheme();

  ColorSwatch _swatch() => {
        for (final entry in TargetColors.lightnessMap.entries)
          entry.key: Srgb(
            (entry.value * 255).round(),
            (entry.value * 255).round(),
            (entry.value * 255).round(),
          ),
      };

  @override
  ColorSwatch get neutral1 => _swatch();
  @override
  ColorSwatch get neutral2 => _swatch();
  @override
  ColorSwatch get accent1 => _swatch();
  @override
  ColorSwatch get accent2 => _swatch();
  @override
  ColorSwatch get accent3 => _swatch();
}

void main() {
  group('Color math helpers (colors.dart)', () {
    test('toRadians and toDegrees round-trip across positive, negative, and full-turn angles', () {
      for (final deg in [-180.0, -45.0, 0.0, 60.0, 90.0, 180.0, 270.0, 360.0]) {
        expect(toDegrees(toRadians(deg)), closeTo(deg, 1e-10));
      }
      expect(toRadians(180), closeTo(math.pi, 1e-12));
      expect(toDegrees(math.pi / 2), closeTo(90.0, 1e-12));
    });

    test('root computes cube and square roots accurately to 9 decimal places', () {
      expect(root(0, 3), 0.0);
      expect(root(1, 3), 1.0);
      expect(root(8, 3), 2.0);
      expect(root(27, 3), 3.0);
      expect(root(0.001, 3), closeTo(0.1, 1e-9));
      expect(root(9, 2), 3.0);
    });
  });

  group('Color space conversions (colors.dart)', () {
    test('Srgb <-> LinearSrgb round-trips across both linear knee and gamma curve segments', () {
      final samples = [
        Srgb(0, 0, 0),
        Srgb(1, 5, 10), // below 0.04045 linear knee
        Srgb(11, 12, 128), // crosses threshold
        Srgb(255, 0, 0),
        Srgb(0, 255, 0),
        Srgb(0, 0, 255),
        Srgb(33, 150, 243),
        Srgb(255, 255, 255),
      ];

      for (final s in samples) {
        final back = s.toLinearSrgb().toSrgb();
        expect(back.r, closeTo(s.r, 1e-6));
        expect(back.g, closeTo(s.g, 1e-6));
        expect(back.b, closeTo(s.b, 1e-6));
      }
    });

    test('Srgb.fromColor and quantize8 preserve opaque RGB values and clamp out-of-gamut values', () {
      for (final hex in [0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFF2196F3, 0xFF7F8081]) {
        final color = ui.Color(hex);
        expect(Srgb.fromColor(color).quantize8(), hex);
      }

      // Out-of-gamut linear values clamp cleanly to [0, 255]
      expect(const LinearSrgb(-0.5, -1.0, -0.1).toSrgb().quantize8(), 0xFF000000);
      expect(const LinearSrgb(2.0, 5.0, 1.5).toSrgb().quantize8(), 0xFFFFFFFF);
    });

    test('LinearSrgb <-> Oklab <-> Oklch round-trips and wraps negative hue angles into [0, 360)', () {
      final samples = [
        Srgb(0, 0, 0),
        Srgb(255, 255, 255),
        Srgb(128, 128, 128),
        Srgb(255, 0, 0),
        Srgb(0, 255, 0),
        Srgb(0, 0, 255),
        Srgb(255, 255, 0),
        Srgb(0, 255, 255),
        Srgb(255, 0, 255),
        Srgb(33, 150, 243),
      ];

      for (final s in samples) {
        final lin = s.toLinearSrgb();
        final oklab = lin.toOklab();
        final oklch = oklab.toOklch();

        expect(oklch.h, inInclusiveRange(0.0, 360.0));
        expect(oklch.c, greaterThanOrEqualTo(0.0));

        final backLin = oklch.toLinearSrgb();
        expect(backLin.r, closeTo(lin.r, 1e-4));
        expect(backLin.g, closeTo(lin.g, 1e-4));
        expect(backLin.b, closeTo(lin.b, 1e-4));
      }

      // Explicitly test negative b (atan2 < 0) maps hue into (180, 360)
      final negB = const Oklab(0.5, 0.1, -0.1).toOklch();
      expect(negB.h, closeTo(315.0, 1e-9));
      final roundTripLab = negB.toOklab();
      expect(roundTripLab.l, closeTo(0.5, 1e-9));
      expect(roundTripLab.a, closeTo(0.1, 1e-9));
      expect(roundTripLab.b, closeTo(-0.1, 1e-9));
    });

    test('LinearSrgb <-> CieXyz <-> CieLab <-> CieLch round-trips and maps D65 white to (100, 0, 0)', () {
      // D65 white point should yield L*=100, a*≈0, b*≈0
      final whiteLab = Srgb(255, 255, 255).toLinearSrgb().toCieXyz().toCieLab();
      expect(whiteLab.l, closeTo(100.0, 1e-3));
      expect(whiteLab.a, closeTo(0.0, 1e-2));
      expect(whiteLab.b, closeTo(0.0, 1e-2));

      // Pure black should yield L*=0, a*=0, b*=0 (exercises linear branch of _f / _fInv)
      final blackLab = Srgb(0, 0, 0).toLinearSrgb().toCieXyz().toCieLab();
      expect(blackLab.l, closeTo(0.0, 1e-6));
      expect(blackLab.a, closeTo(0.0, 1e-6));
      expect(blackLab.b, closeTo(0.0, 1e-6));

      // Round-trip across dark (linear _f branch) and bright chromatic colors
      for (final s in [Srgb(3, 4, 5), Srgb(128, 128, 128), Srgb(255, 0, 0), Srgb(0, 200, 120), Srgb(30, 80, 240)]) {
        final lin = s.toLinearSrgb();
        final lch = lin.toCieXyz().toCieLab().toCieLch();
        final backLin = lch.toCieLab().toCieXyz().toLinearSrgb();
        expect(backLin.r, closeTo(lin.r, 1e-4));
        expect(backLin.g, closeTo(lin.g, 1e-4));
        expect(backLin.b, closeTo(lin.b, 1e-4));
      }
    });
  });

  group('TargetColors (theme.dart)', () {
    test('generates all 5 swatches with 13 standard shades and scales chroma by chromaFactor', () {
      const defaults = TargetColors();
      expect(defaults.neutralColors.length, 2);
      expect(defaults.accentColors.length, 3);

      const expectedShades = [0, 10, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000];
      for (final swatch in [...defaults.neutralColors, ...defaults.accentColors]) {
        expect(swatch.keys.toList(), expectedShades);
      }

      expect((defaults.neutral1[500] as Oklch).c, closeTo(TargetColors.neutral1Chroma, 1e-9));
      expect((defaults.neutral2[500] as Oklch).c, closeTo(TargetColors.neutral1Chroma / 2, 1e-9));
      expect((defaults.accent1[500] as Oklch).c, closeTo(TargetColors.accent1Chroma, 1e-9));

      const zeroChroma = TargetColors(0.0);
      for (final swatch in [...zeroChroma.neutralColors, ...zeroChroma.accentColors]) {
        for (final color in swatch.values) {
          expect((color as Oklch).c, 0.0);
        }
      }

      const doubleChroma = TargetColors(2.0);
      expect((doubleChroma.accent1[500] as Oklch).c, closeTo(TargetColors.accent1Chroma * 2, 1e-9));
    });
  });

  group('DynamicColorScheme, MonetColors & MonetPalette (theme.dart)', () {
    const shadeOrder = [0, 10, 50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000];

    test('generates accurate, monotonically decreasing L* palettes for chromatic primary', () {
      final scheme = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb.fromColor(const ui.Color(0xFF2196F3)),
      );
      final monet = scheme.asColors;

      for (final palette in [monet.accent1, monet.accent2, monet.accent3, monet.neutral1, monet.neutral2]) {
        expect(palette.colors.length, 13);
        if (!identical(palette, monet.accent3)) {
          expect(palette.shade0, const ui.Color(0xFFFFFFFF));
        }

        double previousLstar = double.infinity;
        for (final shade in shadeOrder) {
          final color = palette[shade]!;
          final lstar = Srgb.fromColor(color).toLinearSrgb().toCieXyz().toCieLab().l;
          if (identical(palette, monet.accent3)) {
            expect(lstar, lessThanOrEqualTo(previousLstar), reason: 'accent3 shade $shade L* should not increase');
          } else {
            expect(lstar, lessThan(previousLstar), reason: 'Shade $shade L* should strictly decrease');
          }
          previousLstar = lstar;

          final targetLstar = TargetColors.lstarLightnessMap[shade]!;
          // Neutral & unshifted accent palettes hit target L* tightly; accent3 shifts hue after L* search
          final tolerance = identical(palette, monet.accent3) ? 8.0 : 1.5;
          expect(
            lstar,
            closeTo(targetLstar, tolerance),
            reason: 'Shade $shade L*=$lstar diverged from target $targetLstar',
          );
        }
      }
    });

    test('accent3 shifts hue by ~60 degrees relative to accent1 and accent1 is more chromatic than neutrals', () {
      final scheme = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb.fromColor(const ui.Color(0xFF2196F3)),
      );
      final monet = scheme.asColors;

      final a1Lch = Srgb.fromColor(monet.accent1.shade500).toLinearSrgb().toOklab().toOklch();
      final a2Lch = Srgb.fromColor(monet.accent2.shade500).toLinearSrgb().toOklab().toOklch();
      final a3Lch = Srgb.fromColor(monet.accent3.shade500).toLinearSrgb().toOklab().toOklch();
      final n1Lch = Srgb.fromColor(monet.neutral1.shade500).toLinearSrgb().toOklab().toOklch();
      final n2Lch = Srgb.fromColor(monet.neutral2.shade500).toLinearSrgb().toOklab().toOklch();

      // Hue shift on accent3 should be close to +60° from accent1
      final expectedH3 = (a1Lch.h + DynamicColorScheme.accent3HueShiftDegrees) % 360;
      expect(_hueDelta(a3Lch.h, expectedH3), lessThan(4.0));

      // Chroma hierarchy: accent1 > accent2 > neutral1 > neutral2
      expect(a1Lch.c, greaterThan(a2Lch.c));
      expect(a2Lch.c, greaterThan(n1Lch.c));
      expect(n1Lch.c, greaterThan(n2Lch.c));
    });

    test('light and dark surface/on-surface pairings satisfy high WCAG contrast', () {
      for (final seedHex in [0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFF6750A4, 0xFF000000, 0xFFFFFFFF]) {
        final monet = DynamicColorScheme(
          targetColors: const TargetColors(),
          primaryColor: Srgb.fromColor(ui.Color(seedHex)),
        ).asColors;

        // Light mode: neutral1.shade50 background vs neutral1.shade900 text
        expect(
          _wcagContrast(monet.neutral1.shade50, monet.neutral1.shade900),
          greaterThan(10.0),
          reason: 'Light mode contrast for seed 0x${seedHex.toRadixString(16)}',
        );
        // Dark mode: neutral1.shade900 background vs neutral1.shade100 text
        expect(
          _wcagContrast(monet.neutral1.shade900, monet.neutral1.shade100),
          greaterThan(10.0),
          reason: 'Dark mode contrast for seed 0x${seedHex.toRadixString(16)}',
        );
        // Accent pill: accent1.shade100 vs accent1.shade900
        expect(
          _wcagContrast(monet.accent1.shade100, monet.accent1.shade900),
          greaterThan(10.0),
          reason: 'Accent container contrast for seed 0x${seedHex.toRadixString(16)}',
        );
      }
    });

    test('handles pure black, pure white, and grayscale seeds as colorless gray palettes without errors', () {
      for (final seed in [Srgb(0, 0, 0), Srgb(255, 255, 255), Srgb(128, 128, 128)]) {
        final monet = DynamicColorScheme(targetColors: const TargetColors(), primaryColor: seed).asColors;

        for (final palette in [monet.accent1, monet.accent2, monet.accent3, monet.neutral1, monet.neutral2]) {
          expect(palette.shade0, const ui.Color(0xFFFFFFFF));
          expect(palette.shade1000, const ui.Color(0xFF000000));
          for (final shade in shadeOrder) {
            final c = palette[shade]!;
            final r = (c.r * 255.0).round();
            final g = (c.g * 255.0).round();
            final b = (c.b * 255.0).round();
            // All channels equal (within ±1 for FP rounding on white) => neutral gray
            expect((r - g).abs(), lessThanOrEqualTo(1));
            expect((g - b).abs(), lessThanOrEqualTo(1));
          }
        }
      }
    });

    test('chromaMultiplier=0 strips chroma from saturated primaries and accurateShades=false skips L* binary search', () {
      final grayscaleFromRed = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb(255, 0, 0),
        chromaMultiplier: 0.0,
      ).asColors;

      for (final shade in shadeOrder) {
        final c = grayscaleFromRed.accent1[shade]!;
        expect(c.r, c.g);
        expect(c.g, c.b);
      }

      final fastScheme = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb(255, 0, 0),
        accurateShades: false,
      ).asColors;
      final accurateScheme = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb(255, 0, 0),
        accurateShades: true,
      ).asColors;

      // accurateShades=true overexposes lightness via L* search so shade0 reaches pure white and shade1000 near-black
      expect(accurateScheme.accent1.shade0, const ui.Color(0xFFFFFFFF));
      expect(
        Srgb.fromColor(accurateScheme.accent1.shade1000).toLinearSrgb().toCieXyz().toCieLab().l,
        lessThan(1.0),
      );
      // accurateShades=false uses raw target Oklch L directly without L* search, so shades differ on saturated red
      expect(fastScheme.accent1.colors.length, 13);
      expect(
        fastScheme.accent1.shade0.computeLuminance(),
        greaterThan(fastScheme.accent1.shade1000.computeLuminance()),
      );
      final anyDifference = shadeOrder.any((s) => fastScheme.accent1[s] != accurateScheme.accent1[s]);
      expect(anyDifference, isTrue);
    });

    test('supports custom non-Lch ColorScheme targets (Srgb swatches)', () {
      final monet = DynamicColorScheme(
        targetColors: const _SrgbTargetScheme(),
        primaryColor: Srgb(33, 150, 243),
      ).asColors;

      expect(monet.accent1.colors.length, 13);
      expect(monet.accent1.shade0, const ui.Color(0xFFFFFFFF));
      expect(monet.accent1.shade1000, const ui.Color(0xFF000000));
    });

    test('MonetPalette named getters, asMaterialColor, and 13-shade assertion work properly', () {
      final monet = DynamicColorScheme(
        targetColors: const TargetColors(),
        primaryColor: Srgb(100, 150, 200),
      ).asColors;
      final p = monet.accent1;

      expect(p.shade0, p[0]);
      expect(p.shade10, p[10]);
      expect(p.shade50, p[50]);
      expect(p.shade100, p[100]);
      expect(p.shade200, p[200]);
      expect(p.shade300, p[300]);
      expect(p.shade400, p[400]);
      expect(p.shade500, p[500]);
      expect(p.shade600, p[600]);
      expect(p.shade700, p[700]);
      expect(p.shade800, p[800]);
      expect(p.shade900, p[900]);
      expect(p.shade1000, p[1000]);

      final mat = p.asMaterialColor;
      expect(mat, isA<material.MaterialColor>());
      expect(mat.toARGB32(), p.shade500.toARGB32());
      expect(mat.shade500, p.shade500);
      expect(mat.shade900, p.shade900);

      // Enforces 13-shade invariant
      expect(() => MonetPalette({500: const ui.Color(0xFF000000)}), throwsAssertionError);
    });
  });
}
