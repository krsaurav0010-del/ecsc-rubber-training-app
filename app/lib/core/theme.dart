import 'package:flutter/material.dart';

class C {
  static const deep = Color(0xFF0F3D3E);
  static const teal = Color(0xFF136F63);
  static const tealSoft = Color(0xFFE3F0ED);
  static const amber = Color(0xFFF2A541);
  static const amberSoft = Color(0xFFFFF1DC);
  static const ground = Color(0xFFF3F6F5);
  static const ink = Color(0xFF10201F);
  static const muted = Color(0xFF4A5D5C);
  static const line = Color(0xFFDCE6E3);
  static const wrong = Color(0xFFC2410C);
  static const wrongSoft = Color(0xFFFDECE4);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: C.teal, primary: C.teal, secondary: C.amber, surface: Colors.white),
    scaffoldBackgroundColor: C.ground,
  );
  return base.copyWith(
    appBarTheme: const AppBarTheme(backgroundColor: C.deep, foregroundColor: Colors.white, elevation: 0, centerTitle: false),
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.line)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.teal,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

BoxDecoration card({Color color = Colors.white}) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: C.line),
    );
