import 'package:shared_preferences/shared_preferences.dart';

/// Persisted realtime cursor and reconnect-attempt counter.
///
/// Split from the client so tests can inject a deterministic in-memory store
/// without touching platform storage.
class CursorStore {
  static const _key = 'realtime.cursor';
  static const _attemptKey = 'realtime.reconnect_attempts';
  static const _clientInstanceKey = 'realtime.client_instance_id';

  final SharedPreferences? _prefs;
  final Map<String, int> _fallback;
  final Map<String, String> _fallbackStrings;

  CursorStore(this._prefs)
      : _fallback = <String, int>{},
        _fallbackStrings = <String, String>{};

  /// In-memory store for tests.
  CursorStore.inMemory() : this(null);

  /// Opaque, app-stable identifier for this installation's realtime client.
  ///
  /// It is NOT an authentication credential: the server validates it against
  /// the authenticated user and only uses it to link a reconnect to the
  /// previous session row. A reinstall generates a new id, and logout clears
  /// it along with the cursor.
  String get clientInstanceId =>
      _prefs?.getString(_clientInstanceKey) ??
      _fallbackStrings[_clientInstanceKey] ??
      '';

  Future<void> writeClientInstanceId(String id) async {
    _fallbackStrings[_clientInstanceKey] = id;
    await _prefs?.setString(_clientInstanceKey, id);
  }

  /// Returns the existing id, generating and persisting one on first use.
  Future<String> ensureClientInstanceId(String Function() generate) async {
    final existing = clientInstanceId;
    if (existing.isNotEmpty) return existing;
    final id = generate();
    await writeClientInstanceId(id);
    return id;
  }

  static Future<CursorStore> create() async {
    final prefs = await SharedPreferences.getInstance();
    return CursorStore(prefs);
  }

  int readCursor() =>
      _prefs?.getInt(_key) ?? _fallback[_key] ?? 0;

  Future<void> writeCursor(int cursor) async {
    _fallback[_key] = cursor;
    await _prefs?.setInt(_key, cursor);
  }

  int readAttempts() =>
      _prefs?.getInt(_attemptKey) ?? _fallback[_attemptKey] ?? 0;

  Future<void> writeAttempts(int attempts) async {
    _fallback[_attemptKey] = attempts;
    await _prefs?.setInt(_attemptKey, attempts);
  }

  Future<void> clear() async {
    _fallback.clear();
    _fallbackStrings.clear();
    await _prefs?.remove(_key);
    await _prefs?.remove(_attemptKey);
    await _prefs?.remove(_clientInstanceKey);
  }
}
