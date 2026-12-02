import 'package:flutter/material.dart';
import 'package:supermed/core/theme/emergency_colors.dart';
import 'package:supermed/core/theme/emergency_text.dart';

export 'package:supermed/core/theme/emergency_colors.dart';
export 'package:supermed/core/theme/emergency_text.dart';

/// High-contrast dark-first Material 3 theme for Ambulance Emergency Responder app.
/// Dark-first: background is EmergencyDark, light mode prohibited.
/// All UI must follow emergency-design rules: thumb zones, tabular figures, 3 data points max.

class AppTheme {
  /// Dark theme with emergency color palette — the only supported theme.
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.dark(
        brightness: Brightness.dark,
        primary: EmergencyColors.emergencyRed,
        secondary: EmergencyColors.routeAmber,
        tertiary: EmergencyColors.medicalGreen,
        surface: EmergencyColors.surfaceMid,
        onPrimary: Color(0xFFFFFFFF),
        onSecondary: Color(0xFF111111),
        onTertiary: Color(0xFF111111),
        error: EmergencyColors.emergencyRed,
        onError: Color(0xFFFFFFFF),
        surfaceVariant: EmergencyColors.surfaceMid,
        onSurfaceVariant: EmergencyColors.onBackgroundMuted,
        inverseSurface: EmergencyColors.emergencyRed,
        onInverseSurface: Color(0xFFFFFFFF),
      ),
      scaffoldBackgroundColor: EmergencyColors.emergencyDark,
      appBarTheme: const AppBarTheme(
        centerTitle: true,
        elevation: 0,
        backgroundColor: EmergencyColors.surfaceMid,
        foregroundColor: EmergencyColors.onSurface,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: EmergencyColors.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        margin: const EdgeInsets.all(8),
        color: EmergencyColors.surfaceMid,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(double.infinity, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor: EmergencyColors.emergencyRed,
          foregroundColor: Color(0xFFFFFFFF),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundColor: EmergencyColors.onSurface,
          side: const BorderSide(color: EmergencyColors.dividerColor),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(double.infinity, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundColor: EmergencyColors.emergencyRed,
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: EmergencyColors.surfaceMid,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: EmergencyColors.dividerColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: EmergencyColors.emergencyRed, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: EmergencyColors.emergencyRed, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        labelStyle: TextStyle(color: EmergencyColors.emergencyRed),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 32,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        displayMedium: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 28,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        displaySmall: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        headlineLarge: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        headlineMedium: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        headlineSmall: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFFFFF),
        ),
        titleLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: EmergencyColors.onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: EmergencyColors.onSurface,
        ),
        titleSmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: EmergencyColors.onBackgroundMuted,
        ),
        bodyLarge: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          color: Color(0xFF999999),
        ),
        bodyMedium: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 14,
          color: Color(0xFF999999),
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: EmergencyColors.onBackgroundMuted,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: EmergencyColors.emergencyRed,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: EmergencyColors.emergencyRed,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          color: EmergencyColors.onBackgroundMuted,
        ),
      ),
    );
  }

  /// Patient-facing theme — same dark-first emergency palette
  static ThemeData getPatientTheme() => darkTheme;

  /// Operator-facing theme — same dark-first emergency palette
  static ThemeData getOperatorTheme() => darkTheme;

  /// Provider-facing theme — same dark-first emergency palette
  static ThemeData getProviderTheme() => darkTheme;
}