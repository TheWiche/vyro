import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyro/core/theme/vyro_colors.dart';
import 'package:vyro/core/theme/vyro_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final themes = <String, ThemeData>{
    'light': VyroTheme.buildLight(),
    'dark': VyroTheme.buildDark(),
    'amoled': VyroTheme.buildDark(amoled: true),
  };

  for (final entry in themes.entries) {
    group('contrast (${entry.key})', () {
      final t = entry.value.extension<VyroThemeTokens>()!;
      final surfaces = {
        'background': t.background,
        'surface': t.surface,
        'elevated': t.elevated,
      };

      for (final s in surfaces.entries) {
        test('primary text on ${s.key} >= 7:1', () {
          expect(_contrast(t.textPrimary, s.value), greaterThanOrEqualTo(7));
        });
        test('secondary text on ${s.key} >= 4.5:1 (WCAG AA)', () {
          expect(
            _contrast(t.textSecondary, s.value),
            greaterThanOrEqualTo(4.5),
            reason:
                '${entry.key}: textSecondary ${t.textSecondary} on ${s.key} ${s.value}',
          );
        });
        test('accent on ${s.key} >= 3:1 (UI components)', () {
          expect(
            _contrast(t.primary, s.value),
            greaterThanOrEqualTo(3),
            reason: '${entry.key}: primary ${t.primary} on ${s.key} ${s.value}',
          );
        });
      }

      test('text on accent buttons >= 4.5:1', () {
        expect(_contrast(t.onPrimary, t.primary), greaterThanOrEqualTo(4.5));
      });
      test('error text on surface >= 4.5:1', () {
        expect(_contrast(t.error, t.surface), greaterThanOrEqualTo(4.5));
      });
    });
  }
}
