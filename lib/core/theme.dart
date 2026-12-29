import 'package:flutter/material.dart';

const appName = 'Absolute Cinema';
const appVersion = '0.11.2';

abstract final class C {
  static const bg = Color(0xFF0A0A0C);
  static const panel = Color(0xFF17171A);
  static const raised = Color(0xFF2E2E33);
  static const line = Color(0xFF3A3A40);
  static const text = Color(0xFFF6F3EF);
  static const muted = Color(0xFFA9A5A1);

  /// Buttons and the logo. Text on it is white.
  static const red = Color(0xFFA80F1A);

  /// The same red, light enough for thin lines and focus rings on black.
  static const bright = Color(0xFFD3303B);

  /// Light enough for words on black.
  static const redText = Color(0xFFFF8D94);
  static const good = Color(0xFF7FD69A);
  static const warn = Color(0xFFFFC46B);

  /// The background colour, see-through.
  static const glass = Color(0xB80A0A0C);
  static const clear = Color(0x000A0A0C);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: C.red,
    onPrimary: Colors.white,
    secondary: C.red,
    onSecondary: Colors.white,
    error: C.redText,
    surface: C.bg,
    onSurface: C.text,
    surfaceContainerHighest: C.panel,
  );
  OutlineInputBorder border(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c, width: 2));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    fontFamily: 'Alexandria',
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.bright),
    sliderTheme: const SliderThemeData(activeTrackColor: C.bright, thumbColor: Colors.white),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF1E1E22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dialogTheme: DialogThemeData(
        backgroundColor: C.panel, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    snackBarTheme: const SnackBarThemeData(
        backgroundColor: C.raised,
        contentTextStyle: TextStyle(fontFamily: 'Alexandria', color: C.text),
        behavior: SnackBarBehavior.floating),
    checkboxTheme: const CheckboxThemeData(checkColor: WidgetStatePropertyAll(Colors.white)),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            foregroundColor: C.redText,
            minimumSize: const Size(48, 44),
            textStyle: const TextStyle(fontFamily: 'Alexandria', fontWeight: FontWeight.w500, fontSize: 15))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF121215),
      hintStyle: const TextStyle(color: Color(0xFF8E8A87), fontSize: 15),
      labelStyle: const TextStyle(color: C.muted),
      border: border(C.line),
      enabledBorder: border(C.line),
      disabledBorder: border(C.panel),
      focusedBorder: border(C.bright),
      errorBorder: border(C.bright),
      focusedErrorBorder: border(C.bright),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        disabledBackgroundColor: C.raised,
        disabledForegroundColor: C.muted,
        textStyle: const TextStyle(fontFamily: 'Alexandria', fontWeight: FontWeight.w700, fontSize: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}
