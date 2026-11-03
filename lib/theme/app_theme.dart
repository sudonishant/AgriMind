import 'package:flutter/material.dart';

class AppTheme {
  // Midnight forest, electric lime, and warm field-note cream.
  static const Color bgDark = Color(0xFF08110D);
  static const Color surfaceDark = Color(0xFF101B15);
  static const Color surfaceCard = Color(0xFF15231B);
  static const Color surfaceCardHigh = Color(0xFF203329);
  static const Color borderLight = Color(0x5548E278);
  static const Color borderSubtle = Color(0x20F4F1E7);

  static const Color accentGreen = Color(0xFFB7F36B);
  static const Color accentCyan = Color(0xFF70D9C0);
  static const Color accentYellow = Color(0xFFFFD166);
  static const Color accentRed = Color(0xFFFF6B68);
  static const Color textPrimary = Color(0xFFF4F1E7);
  static const Color textSecondary = Color(0xFFB0BDAF);
  static const Color textMuted = Color(0xFF819184);

  static ThemeData get darkTheme {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDark,
      primaryColor: accentGreen,
      colorScheme: const ColorScheme.dark(
        primary: accentGreen,
        secondary: accentCyan,
        surface: surfaceDark,
        error: accentRed,
        onPrimary: Color(0xFF142116),
        onSurface: textPrimary,
      ),
      // System fonts support Hindi and work without a network connection.
      fontFamily: 'sans-serif',
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.4,
        ),
        displayMedium: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.0,
        ),
        headlineSmall: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
        ),
        titleMedium: TextStyle(color: textPrimary, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: textPrimary, fontSize: 15),
        bodyMedium: TextStyle(color: textSecondary, fontSize: 13),
        bodySmall: TextStyle(color: textMuted, fontSize: 11),
      ),
      cardTheme: CardThemeData(
        color: surfaceCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: borderSubtle, width: 1),
        ),
      ),
    );
    return base.copyWith(
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: accentGreen,
        inactiveTrackColor: surfaceCardHigh,
        thumbColor: accentGreen,
        overlayColor: accentGreen.withValues(alpha: 0.18),
        trackHeight: 4,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceDark,
        labelStyle: const TextStyle(color: textSecondary),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accentGreen, width: 1.4),
        ),
      ),
    );
  }

  static BoxDecoration glassBox({
    Color? color,
    Color? borderColor,
    double radius = 22,
    bool glow = false,
  }) {
    return BoxDecoration(
      color: color ?? surfaceCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? borderSubtle, width: 1),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.28),
          blurRadius: 22,
          offset: const Offset(0, 9),
        ),
        if (glow)
          BoxShadow(
            color: (borderColor ?? accentGreen).withValues(alpha: 0.12),
            blurRadius: 26,
            spreadRadius: -5,
          ),
      ],
    );
  }
}
