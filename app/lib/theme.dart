import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Цвета из брендбука Tarvuz.
class Brand {
  /// Включена ли тёмная тема. Меняется в app_state.applyTheme().
  static bool dark = false;

  static const Color rind = Color(0xFF0A4F3C); // корка: шапка, главные кнопки
  static const Color flesh = Color(0xFFE8194B); // мякоть: акценты
  static const Color green = Color(0xFF1FA94C); // свежая зелень
  static const Color danger = Color(0xFFB0123A);
  static const Color headerSub = Color(0xFFCFE5DA);

  // Цвета, которые зависят от темы.
  static Color get ink => dark ? const Color(0xFFEDF2EE) : const Color(0xFF101413);
  static Color get grey => dark ? const Color(0xFF9AA6A0) : const Color(0xFF6B7671);
  static Color get line => dark ? const Color(0xFF55625C) : const Color(0xFFE6EAE6);
  static Color get light => dark ? const Color(0xFF1E2724) : const Color(0xFFF5F7F4);
  static Color get milk => dark ? const Color(0xFF0F1412) : const Color(0xFFFBFAF6);
  static Color get successBg => dark ? const Color(0xFF15382B) : const Color(0xFFE7F6EC);
  /// Цена, иконки и подписи «фирменным» цветом: в тёмной теме тёмно-зелёный
  /// на тёмном не читался — там они белые.
  static Color get accent => dark ? Colors.white : rind;
  /// Обводка кнопок и плашек: в тёмной теме без неё они сливались с фоном.
  static Border? get outline =>
      dark ? Border.all(color: const Color(0x66FFFFFF), width: 1.2) : null;
  /// Рамка контурных кнопок: в тёмной теме светлая, чтобы кнопку было видно.
  static Color get edge => dark ? const Color(0x99FFFFFF) : line;
  static Color get card => dark ? const Color(0xFF18201D) : Colors.white;
}

/// Unbounded — заголовки, цены, кнопки.
TextStyle unb(double size,
    {FontWeight weight = FontWeight.w700, Color? color, double? height}) {
  return GoogleFonts.unbounded(
      fontSize: size, fontWeight: weight, color: color ?? Brand.ink, height: height);
}

/// Manrope — основной текст.
TextStyle man(double size,
    {FontWeight weight = FontWeight.w500, Color? color, double? height}) {
  return GoogleFonts.manrope(
      fontSize: size, fontWeight: weight, color: color ?? Brand.ink, height: height);
}

ThemeData buildTheme() {
  final brightness = Brand.dark ? Brightness.dark : Brightness.light;
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Brand.rind,
      brightness: brightness,
      primary: Brand.dark ? Brand.green : Brand.rind,
      surface: Brand.card,
    ),
    scaffoldBackgroundColor: Brand.milk,
  );
  final accent = Brand.dark ? Brand.green : Brand.rind;
  OutlineInputBorder box(Color c, [double w = 1.2]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  return base.copyWith(
    textTheme: GoogleFonts.manropeTextTheme(base.textTheme)
        .apply(bodyColor: Brand.ink, displayColor: Brand.ink),
    // Все поля ввода — одинаковые «плашки» со скруглением, а не голая линия снизу.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.light,
      hintStyle: man(15, color: Brand.grey),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: box(Brand.dark ? const Color(0x66FFFFFF) : Colors.transparent),
      enabledBorder: box(Brand.dark ? const Color(0x66FFFFFF) : Colors.transparent),
      focusedBorder: box(accent, 2),
      errorBorder: box(Brand.danger),
      focusedErrorBorder: box(Brand.danger, 2),
      counterStyle: man(12, color: Brand.grey),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accent,
      selectionHandleColor: accent,
      selectionColor: accent.withAlpha(70),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Brand.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: unb(17),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: Brand.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      showDragHandle: true,
      dragHandleColor: Brand.line,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.rind,
        foregroundColor: Colors.white,
        minimumSize: const Size(96, 48),
        textStyle: man(15, weight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Brand.grey,
        minimumSize: const Size(64, 48),
        textStyle: man(15, weight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}

/// 6800 -> "6 800"
String money(num value) {
  final digits = value.round().toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(' ');
    out.write(digits[i]);
  }
  return out.toString();
}
