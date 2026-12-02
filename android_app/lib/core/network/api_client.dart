import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/storage/secure_storage.dart';

class ApiClient {
  late final Dio _dio;
  final SecureStorage _secureStorage;

  ApiClient(this._secureStorage) {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _setupInterceptors();
  }

  /// Ensures every request path starts with /api/v1 if it doesn't already.
  /// This is a safety net for any Dio usage that bypasses the normal path construction.
  static String _ensureApiV1Path(String path) {
    // If path already starts with /api/v1 or /api/v1/, keep as-is
    if (path.startsWith('/api/v1') || path.startsWith('/api/v1/')) return path;
    // If path is /health or other special endpoints, keep as-is
    if (path == '/health') return path;
    // Prepend /api/v1
    return '/api/v1$path';
  }

  /// Global request interceptor that:
  /// 1. Guarantees /api/v1 is always present on API paths
  /// 2. Attaches the stored Authorization: Bearer <token> header automatically
  void _setupInterceptors() {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // --- Guarantee /api/v1 prefix on API paths ---
if (options.path != '/health' &&
!options.baseUrl.contains('/api/v1') &&
!options.path.startsWith('/api/v1')) {
final cleanPath = options.path.startsWith('/') ? options.path : '/${options.path}';
options.path = '/api/v1$cleanPath';
}

// --- Attach Authorization: Bearer <token> from SecureStorage ---
          final storedToken = await _secureStorage.getAccessToken();
          if (storedToken != null && storedToken.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $storedToken';
          }

          if (kDebugMode) {
            print('REQUEST[${options.method}] => PATH: ${options.path}');
            print('AUTH HEADER: Authorization: Bearer ${storedToken ?? '(none)'}');
            print('NORMALIZED BASE_URL: ${options.baseUrl}');
          }
          return handler.next(options);
        },
        onResponse: (response, handler) {
          if (kDebugMode) {
            print('RESPONSE[${response.statusCode}] => PATH: ${response.requestOptions.path}');
          }
          return handler.next(response);
        },
        onError: (error, handler) async {
          if (kDebugMode) {
            print('ERROR[${error.response?.statusCode}] => PATH: ${error.requestOptions.path}');
            print('ERROR MESSAGE: ${error.message}');
          }

          if (error.response?.statusCode == 401) {
            await _handleUnauthorized();
          }

          return handler.next(error);
        },
      ),
    );

    if (kDebugMode) {
      _dio.interceptors.add(
        LogInterceptor(
          requestBody: true,
          responseBody: true,
          requestHeader: true,
          responseHeader: false,
        ),
      );
    }
  }

  Dio get dio => _dio;

  Future<void> _handleUnauthorized() async {
    await _secureStorage.clearAuthTokens();
  }

  Future<void> updateAuthToken(String? token) async {
    if (token != null) {
      await _secureStorage.setAccessToken(token);
    } else {
      await _secureStorage.clearAuthTokens();
    }
  }
}