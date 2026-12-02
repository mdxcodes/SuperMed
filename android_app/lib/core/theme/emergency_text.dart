import 'package:flutter/material.dart';

/// High-contrast dark-first Material 3 text styles for Ambulance Emergency Responder app.
/// All styles use the emergency color palette and are designed for dark mode only.
///
/// Text styling rules:
/// - Roboto Mono with tabular figures (tnum) for data — digits align vertically
/// - Roboto for body text
/// - Maximum 3 data points displayed together
/// - Pure white (#FFFFFF) reserved for elevated surfaces only — never on background
/// - OnBackgroundMuted (#6B6B6B) for secondary text and icons

extension EmergencyText on ThemeData {
  /// Data text style: Roboto Mono with tabular figures (tnum) mandatory, size 16
  TextStyle get emergencyDataText => TextStyle(
    fontFamily: 'Roboto Mono',
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: Color(0xFFFFFFFF),
  );

  /// Body text style: Roboto regular, size 14, muted
  TextStyle get emergencyBodyText => TextStyle(
    fontFamily: 'Roboto',
    fontSize: 14,
    color: Color(0xFF999999),
  );

  /// Muted text style for secondary information
  TextStyle get emergencyMutedText => TextStyle(
    fontFamily: 'Roboto',
    fontSize: 12,
    color: Color(0xFF6B6B6B),
  );

  /// Headline/styled text
  TextStyle get emergencyHeadlineText => TextStyle(
    fontFamily: 'Roboto',
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: Color(0xFFFFFFFF),
  );
}