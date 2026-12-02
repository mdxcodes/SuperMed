import 'package:supermed/domain/auth/repositories/auth_repository.dart';
import 'package:supermed/data/auth/datasources/auth_remote_data_source.dart';
import 'package:supermed/data/auth/models/auth_models.dart';
import 'package:supermed/core/storage/secure_storage.dart';

class AuthRepository implements AuthRepositoryInterface {
  final AuthRemoteDataSource _remoteDataSource;
  final SecureStorage _secureStorage;

  AuthRepository(this._remoteDataSource, this._secureStorage);

  @override
  Future<LoginResponse> login(LoginRequest request) async {
    final response = await _remoteDataSource.login(request);
    await _storeSession(response);
    return response;
  }

  @override
  Future<LoginResponse> register(RegisterRequest request) async {
    final response = await _remoteDataSource.register(request);
    await _storeSession(response);
    return response;
  }

  @override
  Future<void> logout() async {
    try {
      await _remoteDataSource.logout();
    } finally {
      await _secureStorage.clearAuthTokens();
    }
  }

  @override
  Future<User?> getCurrentUser() async {
    final hasSession = await _secureStorage.hasValidSession();
    if (!hasSession) return null;

    try {
      final user = await _remoteDataSource.getCurrentUser();
      await _updateStoredUser(user);
      return user;
    } catch (e) {
      await _secureStorage.clearAuthTokens();
      return null;
    }
  }

  @override
  Future<bool> refreshSession() async {
    final refreshToken = await _secureStorage.getRefreshToken();
    if (refreshToken == null) return false;

    try {
      final request = RefreshTokenRequest(refreshToken: refreshToken);
      final response = await _remoteDataSource.refreshToken(request);
      await _secureStorage.setAccessToken(response.accessToken);
      await _secureStorage.setRefreshToken(response.refreshToken);
      return true;
    } catch (e) {
      await _secureStorage.clearAuthTokens();
      return false;
    }
  }

  Future<void> _storeSession(LoginResponse response) async {
    await _secureStorage.setAccessToken(response.accessToken);
    await _secureStorage.setRefreshToken(response.refreshToken);
    await _secureStorage.setUserId(response.user.id);
    await _secureStorage.setUserEmail(response.user.email);
    await _secureStorage.setUserName(response.user.name);
    await _secureStorage.setUserRole(response.user.role);
  }

  Future<void> _updateStoredUser(User user) async {
    await _secureStorage.setUserId(user.id);
    await _secureStorage.setUserEmail(user.email);
    await _secureStorage.setUserName(user.name);
    await _secureStorage.setUserRole(user.role);
  }

  @override
  Future<String?> getStoredRole() async {
    return await _secureStorage.getUserRole();
  }

  @override
  Future<String?> getStoredUserId() async {
    return await _secureStorage.getUserId();
  }

  @override
  Future<String?> getStoredUserName() async {
    return await _secureStorage.getUserName();
  }

  @override
  Future<String?> getStoredUserEmail() async {
    return await _secureStorage.getUserEmail();
  }

  @override
  Future<bool> hasValidSession() async {
    return await _secureStorage.hasValidSession();
  }

  @override
  Future<String?> getStoredAccessToken() async {
    return await _secureStorage.getAccessToken();
  }
}