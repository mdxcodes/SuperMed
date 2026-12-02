import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SecureStorage {
static const _storage = FlutterSecureStorage(
aOptions: AndroidOptions(
encryptedSharedPreferences: true,
resetOnError: true,
),
iOptions: IOSOptions(
accessibility: KeychainAccessibility.first_unlock_this_device,
),
);

static const _accessTokenKey = 'access_token';
static const _refreshTokenKey = 'refresh_token';
static const _userRoleKey = 'user_role';
static const _userIdKey = 'user_id';
static const _userEmailKey = 'user_email';
static const _userNameKey = 'user_name';

Future<void> _write(String key, String value) async {
try {
await _storage.write(key: key, value: value);
} catch (_) {}
final prefs = await SharedPreferences.getInstance();
await prefs.setString('sec_$key', value);
}

Future<String?> _read(String key) async {
try {
final val = await _storage.read(key: key);
if (val != null && val.isNotEmpty) return val;
} catch (_) {}
final prefs = await SharedPreferences.getInstance();
return prefs.getString('sec_$key');
}

Future<void> _delete(String key) async {
try {
await _storage.delete(key: key);
} catch (_) {}
final prefs = await SharedPreferences.getInstance();
await prefs.remove('sec_$key');
}

Future<void> setAccessToken(String token) => _write(_accessTokenKey, token);
Future<String?> getAccessToken() => _read(_accessTokenKey);
Future<void> setRefreshToken(String token) => _write(_refreshTokenKey, token);
Future<String?> getRefreshToken() => _read(_refreshTokenKey);
Future<void> setUserRole(String role) => _write(_userRoleKey, role);
Future<String?> getUserRole() => _read(_userRoleKey);
Future<void> setUserId(String userId) => _write(_userIdKey, userId);
Future<String?> getUserId() => _read(_userIdKey);
Future<void> setUserEmail(String email) => _write(_userEmailKey, email);
Future<String?> getUserEmail() => _read(_userEmailKey);
Future<void> setUserName(String name) => _write(_userNameKey, name);
Future<String?> getUserName() => _read(_userNameKey);

Future<void> clearAuthTokens() async {
await _delete(_accessTokenKey);
await _delete(_refreshTokenKey);
await _delete(_userRoleKey);
await _delete(_userIdKey);
await _delete(_userEmailKey);
await _delete(_userNameKey);
}

Future<bool> hasValidSession() async {
final token = await getAccessToken();
final role = await getUserRole();
return token != null && token.isNotEmpty && role != null && role.isNotEmpty;
}
}
