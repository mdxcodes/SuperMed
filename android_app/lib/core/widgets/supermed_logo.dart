import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// SuperMed brand logo widget.
///
/// Supports three visual variants:
/// - [SuperMedLogo.primary] — clean monochrome SVG (preferred for app bars, headers)
/// - [SuperMedLogo.colorful] — full-color SVG (preferred for onboarding, splash, marketing)
/// - [SuperMedLogo.fallback] — JPEG raster (used when SVG rendering is unavailable)
///
/// Usage:
/// ```dart
/// SuperMedLogo.primary(size: 48)
/// SuperMedLogo.colorful(size: 120)
/// SuperMedLogo(size: 60) // auto-selects primary
/// ```
class SuperMedLogo extends StatelessWidget {
  const SuperMedLogo({
    super.key,
    required this.variant,
    this.size,
    this.color,
    this.semanticLabel = 'SuperMed',
  });

  /// Primary monochrome logo (SVG).
  const SuperMedLogo.primary({
    super.key,
    this.size,
    this.color,
    this.semanticLabel = 'SuperMed',
  }) : variant = LogoVariant.primary;

  /// Full-color logo (SVG).
  const SuperMedLogo.colorful({
    super.key,
    this.size,
    this.color,
    this.semanticLabel = 'SuperMed',
  }) : variant = LogoVariant.colorful;

  /// JPEG fallback logo.
  const SuperMedLogo.fallback({
    super.key,
    this.size,
    this.color,
    this.semanticLabel = 'SuperMed',
  }) : variant = LogoVariant.fallback;

  final LogoVariant variant;
  final double? size;
  final Color? color;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final effectiveSize = size ?? 48.0;
    final effectiveColor = color ?? Theme.of(context).colorScheme.onSurface;

    Widget logo;
    switch (variant) {
      case LogoVariant.primary:
        // Primary logo is monochrome — always tint with effectiveColor (white on dark, dark on light)
        // for proper contrast on EmergencyDark surfaceMid AppBars
        logo = SvgPicture.asset(
          'assets/images/supermed_logo.svg',
          width: effectiveSize,
          height: effectiveSize,
          colorFilter: ColorFilter.mode(effectiveColor, BlendMode.srcIn),
          placeholderBuilder: (context) => _FallbackLogo(size: effectiveSize, color: effectiveColor),
        );
      case LogoVariant.colorful:
        logo = SvgPicture.asset(
          'assets/images/supermed_logo_colorful.svg',
          width: effectiveSize,
          height: effectiveSize,
          placeholderBuilder: (context) => _FallbackLogo(size: effectiveSize, color: effectiveColor),
        );
      case LogoVariant.fallback:
        logo = _FallbackLogo(size: effectiveSize, color: effectiveColor);
    }

    return Semantics(
      label: semanticLabel,
      image: true,
      child: logo,
    );
  }
}

enum LogoVariant { primary, colorful, fallback }

class _FallbackLogo extends StatelessWidget {
  const _FallbackLogo({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/supermed_logo.jpeg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: color,
      errorBuilder: (context, error, stackTrace) => Icon(
        Icons.local_hospital,
        size: size,
        color: color,
      ),
    );
  }
}