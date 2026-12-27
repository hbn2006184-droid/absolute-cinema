import 'package:flutter/material.dart';

const appName = 'Absolute Cinema';

abstract final class C {
  static const bg = Color(0xFF101218);
  static const panel = Color(0xFF1E222C);
  static const raised = Color(0xFF343B4A);
  static const text = Color(0xFFF3F1EC);
  static const muted = Color(0xFFB9BFCA);
  static const onAccent = Color(0xFF1A0F07);
  static const accents = [
    Color(0xFFFF8A3D), Color(0xFFFF5C5C), Color(0xFF4DA3FF), Color(0xFFB08CFF),
    Color(0xFF3FC9A0), Color(0xFFF2C230), Color(0xFFFF7DB4), Color(0xFFD5DAE2),
  ];
  static const accentNames = ['برتقالي', 'أحمر', 'أزرق', 'بنفسجي', 'أخضر', 'أصفر', 'وردي', 'فضي'];
  static const cards = [
    Color(0xFF1F5A3C), Color(0xFF24506E), Color(0xFF6B2F35), Color(0xFF4A3A78), Color(0xFF2F5566),
    Color(0xFF73500F), Color(0xFF3B4660), Color(0xFF14566B), Color(0xFF5A3420),
  ];
}

/// Stable across runs, unlike String.hashCode.
Color cardColor(String key) => C.cards[key.codeUnits.fold(7, (int h, c) => (h * 31 + c) & 0xFFFFFF) % C.cards.length];

ThemeData buildTheme(Color accent) {
  final scheme = ColorScheme.dark(
    primary: accent,
    onPrimary: C.onAccent,
    secondary: accent,
    onSecondary: C.onAccent,
    surface: C.bg,
    onSurface: C.text,
    surfaceContainerHighest: C.panel,
  );
  OutlineInputBorder border(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 1.5));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    fontFamily: 'Alexandria',
    popupMenuTheme: PopupMenuThemeData(
      color: C.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.panel,
      hintStyle: const TextStyle(color: C.muted, fontSize: 14),
      labelStyle: const TextStyle(color: C.muted),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(accent),
      errorBorder: border(const Color(0xFFFF6B6B)),
      focusedErrorBorder: border(const Color(0xFFFF6B6B)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        textStyle: const TextStyle(fontFamily: 'Alexandria', fontWeight: FontWeight.w700, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}
