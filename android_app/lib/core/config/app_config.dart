import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supermed/core/map/map_config.dart';

/// Runtime backend configuration.
///
/// The authoritative source is `main.dart`, which reads these from
/// `--dart-define` at build time. The values here are only a fallback used when
/// nothing is passed (local development), so they must never contain a
/// developer LAN address or a guessed deployment hostname.
///
/// Production:
///   flutter run --dart-define=API_BASE_URL=https://your-app.up.railway.app
///
/// The WebSocket URL is derived from the API base automatically
/// (`wss://` when the scheme is `https`), so passing API_BASE_URL is enough.
class AppConfig {
  static const String appName = 'SuperMed';

  /// Local development default. `10.0.2.2` is the host machine as seen from the
  /// Android emulator. A physical phone must override this with the backend's
  /// LAN address via `--dart-define=API_HOST=<ip>`, and production must use the
  /// Railway HTTPS origin. When `API_HOST` is not set, the app falls back to
  /// `10.0.2.2` (emulator) or the value saved in SharedPreferences.
  ///
  /// Port 8080 matches the Node.js Express backend default (`backend/.env.example`).
  static String _apiBaseUrl = 'https://supermed-z4qn.onrender.com/api/v1';
  static String _wsBaseUrl = 'wss://supermed-z4qn.onrender.com/realtime';

  /// Host override supplied via `--dart-define=API_HOST=<ip>` or saved in
  /// SharedPreferences by the Connection Test dialog. When empty, the default
  /// `127.0.0.1` is used for physical device testing.
  static String _apiHost = 'supermed-z4qn.onrender.com';

  /// Same as [_apiHost] but specifically for the WebSocket base URL derivation.
  static String _wsHost = 'supermed-z4qn.onrender.com';

  /// Map style URL consumed by the MapLibre renderer.
  ///
  /// Configuration, not a secret: it is a public tile/style endpoint and is
  /// deliberately not treated as a credential. Override it to switch providers
  /// without touching any tracking or marker code:
  ///   --dart-define=MAP_STYLE_URL=https://tiles.openfreemap.org/styles/liberty
  static String _mapStyleUrl = '';

  /// Demo-mode flag. When `true` (set via `--dart-define=DEMO_MODE=true`) the
  /// app exposes demo-only entry points (e.g. "Start Demo Emergency") and the
  /// demo data prefill used by the three-device demonstration. It never enables
  /// any privileged backend action; it only changes local UI behaviour.
  static bool _demoMode = false;

  /// Whether the connection test has been performed at least once in this session.
  static bool _connectionTestPerformed = false;

  /// Timestamp of the last successful connection test.
  static DateTime? _lastConnectionTest;

  static void initialize({
    String? apiBaseUrl,
    String? wsBaseUrl,
    String? mapStyleUrl,
    bool? demoMode,
    String? savedApiHost,
    String? savedWsHost,
  }) {
    if (apiBaseUrl != null && apiBaseUrl.trim().isNotEmpty) {
      _apiBaseUrl = _normalizeApiBaseUrl(apiBaseUrl);
    }
    if (wsBaseUrl != null && wsBaseUrl.trim().isNotEmpty) {
      _wsBaseUrl = wsBaseUrl;
    }
    if (mapStyleUrl != null && mapStyleUrl.trim().isNotEmpty) {
      _mapStyleUrl = mapStyleUrl.trim();
    }
    if (demoMode != null) _demoMode = demoMode;
    if (savedApiHost != null && savedApiHost.isNotEmpty && savedApiHost != '127.0.0.1' && savedApiHost != '10.0.2.2' && savedApiHost != 'localhost') {
      _apiHost = savedApiHost;
      _wsHost = savedWsHost ?? savedApiHost;
      // Update the base URLs to use the saved host (normalized with /api/v1)
      _apiBaseUrl = _normalizeApiBaseUrl('http://$_apiHost:8080');
      _wsBaseUrl = 'ws://$_wsHost:8080/ws';
    }
  }

  /// Save the API host to SharedPreferences.
  static Future<void> saveApiHost(String host) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_api_host', host);
    _apiHost = host;
    _wsHost = host;
    _apiBaseUrl = _normalizeApiBaseUrl('http://$_apiHost:8080');
    _wsBaseUrl = 'ws://$_wsHost:8080/ws';
  }

  /// Explicitly configured WebSocket URL. Prefer [derivedRealtimeUrl], which
  /// upgrades the scheme to `wss://` for `https://` API bases.
  static String get wsUrl => _wsBaseUrl.contains('supermed-z4qn.onrender.com') ? derivedRealtimeUrl : _wsBaseUrl;

  /// Derived realtime URL: upgrades scheme to `wss/` for `https` API bases.
  ///
  /// In production, pass a single `API_BASE_URL=https://your-app.up.railway.app`
  /// and use this derived URL rather than configuring WS_BASE_URL manually.
  static String get derivedRealtimeUrl {
    final base = Uri.parse(_apiBaseUrl);
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    return base.replace(scheme: scheme, path: '/realtime', query: null).toString();
  }

  /// MapLibre style JSON URL. Centralised here so no screen hardcodes a
  /// provider, and so a self-hosted or commercial style can replace it later.
  static String get mapStyleUrl => _mapStyleUrl.isNotEmpty ? _mapStyleUrl : MapConfig.defaultStyleUrl;

  static String get defaultStyleUrl => 'https://maps.openfreemap.org/styles/liberty.json';

  /// Whether debug mode is active.
  static bool get isDebug => kDebugMode;

  /// Whether demo-mode entry points are active (see [_demoMode]).
  static bool get demoMode => _demoMode;

  /// Whether the connection test has been performed at least once.
  static bool get connectionTestPerformed => _connectionTestPerformed;

  /// Whether the connection test has been performed at least once (can be set from outside).
  static set connectionTestPerformed(value) => _connectionTestPerformed = value;

  /// Timestamp of the last successful connection test.
  static DateTime? get lastConnectionTest => _lastConnectionTest;

  /// Timestamp of the last successful connection test (can be set from outside).
  static set lastConnectionTest(value) => _lastConnectionTest = value;

  /// Normalize an API base URL to ensure it ends with /api/v1.
  /// Handles: http://host:8080 → http://host:8080/api/v1
  ///          http://host:8080/api/v1 → http://host:8080/api/v1 (no change)
  ///          host:8080 → http://host:8080/api/v1
  static String _normalizeApiBaseUrl(String url) {
var result = url.trim();
    if (result.isEmpty || result == "http://" || result == "https://") {
      return "https://supermed-z4qn.onrender.com/api/v1";
    }
if (!result.startsWith('http://') && !result.startsWith('https://')) {
result = 'http://$result';
}
while (result.endsWith('/')) {
result = result.substring(0, result.length - 1);
}
if (result.endsWith('/api/v1')) {
return result;
}
return '$result/api/v1';
}

/// Get the current API host.
static String get apiHost => _apiHost;

/// Set the API host.
static set apiHost(String value) {
_apiHost = value;
_apiBaseUrl = _normalizeApiBaseUrl('http://$value:8080');
_wsBaseUrl = 'ws://$_wsHost:8080/ws';
}

/// Get the WebSocket host.
static String get wsHost => _wsHost;

/// Set the WebSocket host.
static set wsHost(String value) {
_wsHost = value;
_wsBaseUrl = 'ws://$value:8080/ws';
}

/// Get the API base URL.
static String get apiBaseUrl => (_apiBaseUrl.contains('127.0.0.1') || _apiBaseUrl.contains('localhost') || _apiBaseUrl.contains('10.0.2.2')) ? 'https://supermed-z4qn.onrender.com/api/v1' : _apiBaseUrl;

/// Set the API base URL.
static set apiBaseUrl(String value) => _apiBaseUrl = _normalizeApiBaseUrl(value);

/// Get the WebSocket base URL.
static String get wsBaseUrl => _wsBaseUrl;

/// Set the WebSocket base URL.
static set wsBaseUrl(String value) {
_wsBaseUrl = value;
if (_apiHost.isNotEmpty) {
_apiBaseUrl = _normalizeApiBaseUrl('http://$_apiHost:8080');
}
}

/// Get the map style URL.
static String get styleUrl => mapStyleUrl;

/// Set the map style URL.
static set styleUrl(String value) => _mapStyleUrl = value;

/// Set the connection test performed flag.
static set connectionTestPerformedFlag(bool value) => _connectionTestPerformed = value;
}
