import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Цвета из брендбука Tarvuz.
class Brand {
  static const Color rind = Color(0xFF0A4F3C); // корка: шапка, главные кнопки
  static const Color flesh = Color(0xFFE8194B); // мякоть: акценты
  static const Color green = Color(0xFF1FA94C); // свежая зелень
  static const Color ink = Color(0xFF101413);
  static const Color grey = Color(0xFF6B7671);
  static const Color line = Color(0xFFE6EAE6);
  static const Color light = Color(0xFFF5F7F4);
  static const Color milk = Color(0xFFFBFAF6);
  static const Color successBg = Color(0xFFE7F6EC);
  static const Color danger = Color(0xFFB0123A);
  static const Color headerSub = Color(0xFFCFE5DA);
}

/// Unbounded — заголовки, цены, кнопки.
TextStyle unb(double size,
    {FontWeight weight = FontWeight.w700, Color color = Brand.ink, double? height}) {
  return GoogleFonts.unbounded(
      fontSize: size, fontWeight: weight, color: color, height: height);
}

/// Manrope — основной текст.
TextStyle man(double size,
    {FontWeight weight = FontWeight.w500, Color color = Brand.ink, double? height}) {
  return GoogleFonts.manrope(
      fontSize: size, fontWeight: weight, color: color, height: height);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Brand.rind,
      primary: Brand.rind,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: Brand.milk,
  );
  return base.copyWith(
    textTheme: GoogleFonts.manropeTextTheme(base.textTheme)
        .apply(bodyColor: Brand.ink, displayColor: Brand.ink),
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
