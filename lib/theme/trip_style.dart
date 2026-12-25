import 'package:flutter/material.dart';

/// Colours and text of the add-trip form, shared by the trips page.
class TripStyle {
  static const gold = Color(0xFF7A5A12);
  static const ink = Color(0xFF1C2430);
  static const grey = Color(0xFF5B6472);
  static const line = Color(0xFFDDE1E7);
  static const edge = Color(0xFFC5CBD4);
  static const page = Color(0xFFF4F5F7);
  static const cream = Color(0xFFFBF6E9);
  static const creamEdge = Color(0xFFE8DCC0);
  static const warn = Color(0xFF9A3412);

  static TextStyle text(double size, [FontWeight w = FontWeight.w400, Color c = ink]) =>
      TextStyle(fontFamily: 'IBMPlexSansArabic', fontSize: size, fontWeight: w, color: c, height: 1.5);

  static BoxDecoration get card =>
      BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: line));

  static ButtonStyle get main => FilledButton.styleFrom(
        backgroundColor: gold,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text(15, FontWeight.w700, Colors.white),
      );

  static ButtonStyle get light => OutlinedButton.styleFrom(
        backgroundColor: cream,
        foregroundColor: gold,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: gold),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: text(14, FontWeight.w700, gold),
      );

  static InputDecoration input([String? hint]) {
    OutlineInputBorder b(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: text(14, FontWeight.w400, grey),
      filled: true,
      fillColor: Colors.white,
      constraints: const BoxConstraints(minHeight: 48),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: b(edge),
      enabledBorder: b(edge),
      focusedBorder: b(gold, 2),
    );
  }
}
