/// Map renderer configuration.
///
/// One place decides which style the MapLibre renderer loads, and what
/// attribution the provider requires. Tracking, markers and the admin map read
/// from here, so switching from the public OpenFreeMap style to a self-hosted or
/// commercial provider is a configuration change rather than a code change.
library;

/// The OpenFreeMap "Liberty" style: an OpenStreetMap-derived vector style that
/// needs no API key for its public endpoint.
///
/// Note this is a best-effort public service with no availability guarantee, no
/// SLA and no capacity commitment. It is not a substitute for a contracted map
/// provider in a safety-critical dispatch service. [isDefaultStyle] records that
/// fact so the UI can say so plainly instead of implying enterprise readiness.
const String kDefaultOpenFreeMapStyleUrl =
    'https://tiles.openfreemap.org/styles/liberty';

/// Where this implementation's data ultimately comes from, used for attribution.
const String kOpenStreetMapAttribution = 'OpenStreetMap contributors';

class MapConfig {
  const MapConfig._();

  /// The style used when nothing is overridden at build time.
  static const String defaultStyleUrl = kDefaultOpenFreeMapStyleUrl;

  /// Attribution required by the OpenFreeMap / OpenStreetMap data licence.
  ///
  /// Shown whenever the map is visible. It is deliberately a list so additional
  /// provider notices can be added without the map screen knowing about them.
  static const List<String> attributions = [
    '© OpenStreetMap contributors',
    'Map tiles: OpenFreeMap',
  ];

  /// True when the configured style is the public OpenFreeMap endpoint.
  ///
  /// The admin map surfaces this as a caveat: availability is best-effort, so a
  /// user should know the basemap is not a contracted service.
  static bool isDefaultStyle(String styleUrl) =>
      styleUrl.trim() == defaultStyleUrl;

  /// True when the URL can plausibly be loaded by MapLibre.
  ///
  /// A style URL is fetched as JSON; anything that is not an absolute http(s)
  /// URL will fail at runtime, and failing here gives a clear message instead.
  static bool isValidStyleUrl(String styleUrl) {
    final trimmed = styleUrl.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    if (!uri.hasScheme) return false;
    return uri.scheme == 'http' || uri.scheme == 'https';
  }

  /// Initial camera framing for the platform-wide operational map.
  ///
  /// Chosen to cover a typical service area rather than any one depot; the
  /// snapshot then re-centres on real markers, so this is only the starting
  /// view before any location has loaded.
  static const double initialLatitude = 22.7196;
  static const double initialLongitude = 75.8577;
  static const double initialZoom = 10.0;
}