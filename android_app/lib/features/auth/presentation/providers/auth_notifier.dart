import 'dart:developer';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/domain/auth/usecases/auth_usecases.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';
import 'package:supermed/data/auth/models/auth_models.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/auth/datasources/auth_remote_data_source.dart';

class AuthState {
  final User? user;
  final String? role;
  final bool isLoading;
  final bool isAuthenticated;
  final String? error;
  final String? jwtToken;

  const AuthState({
    this.user,
    this.role,
    this.isLoading = false,
    this.isAuthenticated = false,
    this.error,
    this.jwtToken,
  });

  AuthState copyWith({
    User? user,
    String? role,
    bool? isLoading,
    bool? isAuthenticated,
    String? error,
    String? jwtToken,
  }) {
    return AuthState(
      user: user ?? this.user,
      role: role ?? this.role,
      isLoading: isLoading ?? this.isLoading,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      error: error,
      jwtToken: jwtToken ?? this.jwtToken,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final LoginUseCase _loginUseCase;
  final RegisterUseCase _registerUseCase;
  final LogoutUseCase _logoutUseCase;
  final GetCurrentUserUseCase _getCurrentUserUseCase;
  final RefreshSessionUseCase _refreshSessionUseCase;
  final GetStoredRoleUseCase _getStoredRoleUseCase;
  final GetStoredUserUseCase _getStoredUserUseCase;
  final HasValidSessionUseCase _hasValidSessionUseCase;
  final GetStoredAccessTokenUseCase _getStoredAccessTokenUseCase;

  AuthNotifier(
    this._loginUseCase,
    this._registerUseCase,
    this._logoutUseCase,
    this._getCurrentUserUseCase,
    this._refreshSessionUseCase,
    this._getStoredRoleUseCase,
    this._getStoredUserUseCase,
    this._hasValidSessionUseCase,
    this._getStoredAccessTokenUseCase,
  ) : super(const AuthState());

  Future<void> initialize() async {
    state = state.copyWith(isLoading: true);

    // Try to get the stored token first
    final storedToken = await _getStoredAccessTokenUseCase();

    final hasSession = await _hasValidSessionUseCase();
    if (!hasSession) {
      state = state.copyWith(isLoading: false, isAuthenticated: false, jwtToken: storedToken);
      return;
    }

    final storedUser = await _getStoredUserUseCase();
    final role = storedUser.role;
    final user = await _getCurrentUserUseCase();

    if (user != null && role != null) {
      state = state.copyWith(
        user: user,
        role: role,
        isLoading: false,
        isAuthenticated: true,
        jwtToken: storedToken,
      );
    } else {
      final refreshed = await _refreshSessionUseCase();
      if (refreshed) {
        final newUser = await _getCurrentUserUseCase();
        final newRole = await _getStoredRoleUseCase();
        if (newUser != null && newRole != null) {
          final freshToken = await _getStoredAccessTokenUseCase();
          state = state.copyWith(
            user: newUser,
            role: newRole,
            isLoading: false,
            isAuthenticated: true,
            jwtToken: freshToken,
          );
        } else {
          state = state.copyWith(isLoading: false, isAuthenticated: false, jwtToken: storedToken);
        }
      } else {
        state = state.copyWith(isLoading: false, isAuthenticated: false, jwtToken: storedToken);
      }
    }
  }

  Future<void> login(String phone, String password) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final request = LoginRequest(phone: phone, password: password);
      final response = await _loginUseCase(request);

      state = state.copyWith(
        user: response.user,
        role: response.user.role,
        jwtToken: response.accessToken,
        isLoading: false,
        isAuthenticated: true,
        error: null,
      );
    } on AuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.message,
        isAuthenticated: false,
      );
      rethrow;
    } catch (e, st) {
      print('AUTH_NOTIFIER_LOGIN_ERROR: $e\n$st');
      state = state.copyWith(
        isLoading: false,
        error: AppErrors.unknown,
        isAuthenticated: false,
      );
      rethrow;
    }
  }

  Future<void> register(String email, String password, String name) async {
    state = state.copyWith(isLoading: true, error: null);

    try {
      final request = RegisterRequest(email: email, password: password, name: name);
      final response = await _registerUseCase(request);

      state = state.copyWith(
        user: response.user,
        role: response.user.role,
        jwtToken: response.accessToken,
        isLoading: false,
        isAuthenticated: true,
        error: null,
      );
    } on AuthException catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: e.message,
        isAuthenticated: false,
      );
      rethrow;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: AppErrors.unknown,
        isAuthenticated: false,
      );
      rethrow;
    }
  }

  Future<void> logout() async {
    state = state.copyWith(isLoading: true);

    try {
      await _logoutUseCase();
    } finally {
      state = const AuthState();
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }
}

final authNotifierProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(
    ref.watch(loginUseCaseProvider),
    ref.watch(registerUseCaseProvider),
    ref.watch(logoutUseCaseProvider),
    ref.watch(getCurrentUserUseCaseProvider),
    ref.watch(refreshSessionUseCaseProvider),
    ref.watch(getStoredRoleUseCaseProvider),
    ref.watch(getStoredUserUseCaseProvider),
    ref.watch(hasValidSessionUseCaseProvider),
    ref.watch(getStoredAccessTokenUseCaseProvider),
  );
});