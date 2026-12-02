import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/domain/auth/usecases/auth_usecases.dart';
import 'package:supermed/domain/auth/repositories/auth_repository.dart';
import 'package:supermed/data/auth/repositories/auth_repository.dart';
import 'package:supermed/data/auth/datasources/auth_remote_data_source.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/core/storage/secure_storage.dart';

final secureStorageProvider = Provider<SecureStorage>((ref) => SecureStorage());

final apiClientProvider = Provider<ApiClient>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return ApiClient(storage);
});

final authRemoteDataSourceProvider = Provider<AuthRemoteDataSource>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AuthRemoteDataSource(apiClient);
});

final authRepositoryProvider = Provider<AuthRepositoryInterface>((ref) {
  final remoteDataSource = ref.watch(authRemoteDataSourceProvider);
  final storage = ref.watch(secureStorageProvider);
  return AuthRepository(remoteDataSource, storage);
});

final loginUseCaseProvider = Provider<LoginUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return LoginUseCase(repository);
});

final registerUseCaseProvider = Provider<RegisterUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return RegisterUseCase(repository);
});

final logoutUseCaseProvider = Provider<LogoutUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return LogoutUseCase(repository);
});

final getCurrentUserUseCaseProvider = Provider<GetCurrentUserUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return GetCurrentUserUseCase(repository);
});

final refreshSessionUseCaseProvider = Provider<RefreshSessionUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return RefreshSessionUseCase(repository);
});

final getStoredRoleUseCaseProvider = Provider<GetStoredRoleUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return GetStoredRoleUseCase(repository);
});

final getStoredUserUseCaseProvider = Provider<GetStoredUserUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return GetStoredUserUseCase(repository);
});

final hasValidSessionUseCaseProvider = Provider<HasValidSessionUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return HasValidSessionUseCase(repository);
});

final getStoredAccessTokenUseCaseProvider = Provider<GetStoredAccessTokenUseCase>((ref) {
  final repository = ref.watch(authRepositoryProvider);
  return GetStoredAccessTokenUseCase(repository);
});