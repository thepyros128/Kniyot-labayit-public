import 'package:flutter/material.dart';

/// Couleurs de l'application (thème clair / sombre), mêmes teintes que la version PC.
class Pal {
  const Pal({
    required this.accent,
    required this.text,
    required this.muted,
    required this.red,
    required this.green,
    required this.income,
    required this.expense,
    required this.grid,
    required this.soft,
    required this.card,
    required this.bg,
    required this.border,
    required this.field,
    required this.fieldRo,
    required this.invalidBg,
    required this.head,
    required this.chart,
  });

  final Color accent, text, muted, red, green, income, expense, grid, soft, card, bg, border;
  final Color field, fieldRo, invalidBg, head;
  final List<Color> chart;

  Color amount(int v) => v < 0 ? red : (v > 0 ? green : text);
}

const lightPal = Pal(
  accent: Color(0xFF1F3A5F),
  text: Color(0xFF1D232B),
  muted: Color(0xFF5F6B7A),
  red: Color(0xFFC62828),
  green: Color(0xFF1B7F3B),
  income: Color(0xFF2E8B57),
  expense: Color(0xFFD9534F),
  grid: Color(0xFFE6EBF1),
  soft: Color(0xFFE3ECF7),
  card: Color(0xFFFFFFFF),
  bg: Color(0xFFF1F4F8),
  border: Color(0xFFDCE3EB),
  field: Color(0xFFFFFFFF),
  fieldRo: Color(0xFFEEF2F7),
  invalidBg: Color(0xFFFDECEC),
  head: Color(0xFFE8EEF6),
  chart: [
    Color(0xFF2F6DB5), Color(0xFFE0803B), Color(0xFF3FA66B), Color(0xFFC0504D), Color(0xFF8064A2),
    Color(0xFF2BA3B5), Color(0xFFD4A72C), Color(0xFF7F8C8D), Color(0xFFE377C2), Color(0xFF6B8E23),
    Color(0xFFA0522D), Color(0xFF4B6584),
  ],
);

const darkPal = Pal(
  accent: Color(0xFF5B9BD5),
  text: Color(0xFFE6EAF0),
  muted: Color(0xFF98A3B3),
  red: Color(0xFFF06A63),
  green: Color(0xFF4CC07A),
  income: Color(0xFF4CC07A),
  expense: Color(0xFFF06A63),
  grid: Color(0xFF2A323C),
  soft: Color(0xFF22344A),
  card: Color(0xFF1D232B),
  bg: Color(0xFF14181E),
  border: Color(0xFF2E3743),
  field: Color(0xFF11161C),
  fieldRo: Color(0xFF1A2028),
  invalidBg: Color(0xFF40201F),
  head: Color(0xFF26303C),
  chart: [
    Color(0xFF5B9BD5), Color(0xFFF0A05A), Color(0xFF5CC489), Color(0xFFE57373), Color(0xFFA78BD4),
    Color(0xFF4DC3D3), Color(0xFFE8C04A), Color(0xFFA0AAB4), Color(0xFFF09ACD), Color(0xFF9CC45A),
    Color(0xFFD08A5A), Color(0xFF7F9BC0),
  ],
);

Pal pal(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? darkPal : lightPal;

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.dark ? darkPal : lightPal;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF1F3A5F),
    brightness: b,
  ).copyWith(primary: p.accent, surface: p.card, onSurface: p.text, error: p.red);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    appBarTheme: AppBarTheme(
      backgroundColor: p.card,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
    ),
    dividerTheme: DividerThemeData(color: p.border, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.soft,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.field,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
    ),
  );
}
