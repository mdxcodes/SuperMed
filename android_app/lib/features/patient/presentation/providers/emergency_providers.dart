import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';
import 'package:supermed/domain/emergency/repositories/emergency_repository.dart';
import 'package:supermed/data/emergency/repositories/emergency_repository.dart';
import 'package:supermed/data/emergency/datasources/emergency_remote_data_source.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

final emergencyRemoteDataSourceProvider = Provider<EmergencyRemoteDataSource>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return EmergencyRemoteDataSource(apiClient);
});

final emergencyRepositoryProvider = Provider<EmergencyRepositoryInterface>((ref) {
  final remoteDataSource = ref.watch(emergencyRemoteDataSourceProvider);
  return EmergencyRepository(remoteDataSource);
});

final createEmergencyUseCaseProvider = Provider<CreateEmergencyUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return CreateEmergencyUseCase(repository);
});

final getEmergencyStatusUseCaseProvider = Provider<GetEmergencyStatusUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return GetEmergencyStatusUseCase(repository);
});

final pollEmergencyStatusUseCaseProvider = Provider<PollEmergencyStatusUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return PollEmergencyStatusUseCase(repository);
});

final cancelEmergencyUseCaseProvider = Provider<CancelEmergencyUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return CancelEmergencyUseCase(repository);
});