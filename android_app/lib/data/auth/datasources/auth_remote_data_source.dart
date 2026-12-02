import 'package:dio/dio.dart';
import 'package:supermed/data/auth/models/auth_models.dart';
import 'package:supermed/core/network/api_client.dart';

class AuthRemoteDataSource {
  final ApiClient _apiClient;

  AuthRemoteDataSource(this._apiClient);

  Future<LoginResponse> login(LoginRequest request) async {
    try {
      final response = await _apiClient.dio.post(
        '/auth/login',
        data: request.toJson(),
      );
      print('LOGIN_RESPONSE_DATA: ${response.data}');
      return LoginResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      print('LOGIN_DIO_ERROR: ${e.type} - ${e.message}');
      throw _handleError(e);
    } catch (e, st) {
      print('LOGIN_UNEXPECTED_ERROR: $e\n$st');
      rethrow;
    }
  }

  Future<LoginResponse> register(RegisterRequest request) async {
    try {
      final response = await _apiClient.dio.post(
        '/auth/register',
        data: request.toJson(),
      );
      return LoginResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<RefreshTokenResponse> refreshToken(RefreshTokenRequest request) async {
    try {
      final response = await _apiClient.dio.post(
        '/auth/refresh',
        data: request.toJson(),
      );
      return RefreshTokenResponse.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<User> getCurrentUser() async {
    try {
      final response = await _apiClient.dio.get('/auth/me');
      return User.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Future<void> logout() async {
    try {
      await _apiClient.dio.post('/auth/logout');
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  Exception _handleError(DioException e) {
    switch (e.type) {
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final data = e.response?.data;
final message = (data is Map<String, dynamic> ? data['message']?.toString() : null) ?? 'Authentication failed (HTTP $statusCode)';
        if (statusCode == 401) {
          return AuthException.unauthorized(message);
        } else if (statusCode == 403) {
          return AuthException.forbidden(message);
        } else if (statusCode == 422) {
          return AuthException.validation(message);
        }
        return AuthException.server(message);
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return AuthException.timeout();
      case DioExceptionType.connectionError:
        return AuthException.network("${e.type.name} (HTTP ${e.response?.statusCode ?? 'none'}): ${e.message ?? e.error ?? ''} [${e.requestOptions.uri}]");
      default:
        return AuthException.unknown(e.message ?? 'Unknown error');
    }
  }
}

class AuthException implements Exception {
  final String message;
  final AuthErrorType type;

  const AuthException._(this.message, this.type);

  factory AuthException.unauthorized(String message) => AuthException._(message, AuthErrorType.unauthorized);
  factory AuthException.forbidden(String message) => AuthException._(message, AuthErrorType.forbidden);
  factory AuthException.validation(String message) => AuthException._(message, AuthErrorType.validation);
  factory AuthException.server(String message) => AuthException._(message, AuthErrorType.server);
  factory AuthException.timeout() => AuthException._('Request timed out', AuthErrorType.timeout);
  factory AuthException.network([String? detail]) => AuthException._(detail != null && detail.isNotEmpty ? 'Network error: $detail' : 'Network error', AuthErrorType.network);
  factory AuthException.unknown(String message) => AuthException._(message, AuthErrorType.unknown);

  @override
  String toString() => message;
}

enum AuthErrorType {
  unauthorized,
  forbidden,
  validation,
  server,
  timeout,
  network,
  unknown,
}