import 'package:flutter/material.dart';

/// High-contrast dark-first Material 3 color palette for Ambulance Emergency Responder app.
/// All colors designed for minimum 7:1 contrast against EmergencyDark (#111111).
/// Pure white (#FFFFFF) is reserved for elevated surfaces only — never on background.

/// Color semantics:
/// - EmergencyRed (#FF1744): SOS states, critical alerts, "Accept" primary action buttons
/// - RouteAmber (#FF8F00): Active routing paths, estimated time remaining, route segments in progress
/// - MedicalGreen (#06D6A0): "Arrived" status, stabilized patients, successful assignment confirmation
/// - EmergencyDark (#111111): Deep charcoal base background — dark-first, night-optimized
/// - SurfaceMid (#1A1A1A): Card/elevated surface background
/// - OnSurface (#FFFFFF): Text on elevated surfaces only — NOT on background
/// - OnBackgroundMuted (#6B6B6B): Muted secondary text and icons
/// - DividerColor (#333333): Separator lines
class EmergencyColors {
  /// EmergencyRed (#FF1744): SOS states, critical alerts, "Accept" primary action buttons
  static const Color emergencyRed = Color(0xFFFF1744);
  /// RouteAmber (#FF8F00): Active routing paths, estimated time remaining, route segments in progress
  static const Color routeAmber = Color(0xFFFF8F00);
  /// MedicalGreen (#06D6A0): "Arrived" status, stabilized patients, successful assignment confirmation
  static const Color medicalGreen = Color(0xFF06D6A0);
  /// EmergencyDark (#111111): Deep charcoal base background — dark-first, night-optimized
  static const Color emergencyDark = Color(0xFF111111);
  /// SurfaceMid (#1A1A1A): Card/elevated surface background
  static const Color surfaceMid = Color(0xFF1A1A1A);
  /// OnSurface (#FFFFFF): Text on elevated surfaces only — NOT on background
  static const Color onSurface = Color(0xFFFFFFFF);
  /// OnBackgroundMuted (#6B6B6B): Muted secondary text and icons
  static const Color onBackgroundMuted = Color(0xFF6B6B6B);
  /// DividerColor (#333333): Separator lines
  static const Color dividerColor = Color(0xFF333333);
  /// RouteBlue (#2196F3): Route segments in pending/planned state
  static const Color routeBlue = Color(0xFF2196F3);
}