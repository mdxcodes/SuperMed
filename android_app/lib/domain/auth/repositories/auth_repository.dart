import 'package:supermed/data/auth/models/auth_models.dart';

abstract class AuthRepositoryInterface {
  Future<LoginResponse> login(LoginRequest request);
  Future<LoginResponse> register(RegisterRequest request);
  Future<void> logout();
  Future<User?> getCurrentUser();
  Future<bool> refreshSession();
  Future<String?> getStoredRole();
  Future<String?> getStoredUserId();
  Future<String?> getStoredUserName();
  Future<String?> getStoredUserEmail();
  Future<bool> hasValidSession();
  Future<String?> getStoredAccessToken();
}