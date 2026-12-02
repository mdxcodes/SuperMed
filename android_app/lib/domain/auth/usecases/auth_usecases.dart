import 'package:supermed/domain/auth/repositories/auth_repository.dart';
import 'package:supermed/data/auth/models/auth_models.dart';

class LoginUseCase {
  final AuthRepositoryInterface _repository;

  LoginUseCase(this._repository);

  Future<LoginResponse> call(LoginRequest request) {
    return _repository.login(request);
  }
}

class RegisterUseCase {
  final AuthRepositoryInterface _repository;

  RegisterUseCase(this._repository);

  Future<LoginResponse> call(RegisterRequest request) {
    return _repository.register(request);
  }
}

class LogoutUseCase {
  final AuthRepositoryInterface _repository;

  LogoutUseCase(this._repository);

  Future<void> call() {
    return _repository.logout();
  }
}

class GetCurrentUserUseCase {
  final AuthRepositoryInterface _repository;

  GetCurrentUserUseCase(this._repository);

  Future<User?> call() {
    return _repository.getCurrentUser();
  }
}

class RefreshSessionUseCase {
  final AuthRepositoryInterface _repository;

  RefreshSessionUseCase(this._repository);

  Future<bool> call() {
    return _repository.refreshSession();
  }
}

class GetStoredRoleUseCase {
  final AuthRepositoryInterface _repository;

  GetStoredRoleUseCase(this._repository);

  Future<String?> call() {
    return _repository.getStoredRole();
  }
}

class GetStoredUserUseCase {
  final AuthRepositoryInterface _repository;

  GetStoredUserUseCase(this._repository);

  Future<({String? id, String? name, String? email, String? role})> call() async {
    final id = await _repository.getStoredUserId();
    final name = await _repository.getStoredUserName();
    final email = await _repository.getStoredUserEmail();
    final role = await _repository.getStoredRole();
    return (id: id, name: name, email: email, role: role);
  }
}

class HasValidSessionUseCase {
  final AuthRepositoryInterface _repository;

  HasValidSessionUseCase(this._repository);

  Future<bool> call() {
    return _repository.hasValidSession();
  }
}

class GetStoredAccessTokenUseCase {
  final AuthRepositoryInterface _repository;

  GetStoredAccessTokenUseCase(this._repository);

  Future<String?> call() {
    return _repository.getStoredAccessToken();
  }
}