import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/domain/traffic/usecases/traffic_usecases.dart';
import 'package:supermed/domain/traffic/repositories/traffic_repository.dart';
import 'package:supermed/data/traffic/repositories/traffic_repository.dart';
import 'package:supermed/data/traffic/datasources/traffic_remote_data_source.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

final trafficRemoteDataSourceProvider = Provider<TrafficRemoteDataSource>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return TrafficRemoteDataSource(apiClient);
});

final trafficRepositoryProvider = Provider<TrafficRepositoryInterface>((ref) {
  final remoteDataSource = ref.watch(trafficRemoteDataSourceProvider);
  return TrafficRepository(remoteDataSource);
});

final getTrafficTasksUseCaseProvider = Provider<GetTrafficTasksUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetTrafficTasksUseCase(repository);
});

final getTrafficTaskDetailUseCaseProvider =
    Provider<GetTrafficTaskDetailUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetTrafficTaskDetailUseCase(repository);
});

final updateClearanceTaskUseCaseProvider =
    Provider<UpdateClearanceTaskUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return UpdateClearanceTaskUseCase(repository);
});

final getJunctionsUseCaseProvider = Provider<GetJunctionsUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetJunctionsUseCase(repository);
});

final getCorridorUseCaseProvider = Provider<GetCorridorUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetCorridorUseCase(repository);
});

final getOperatorCorridorStatusUseCaseProvider =
    Provider<GetOperatorCorridorStatusUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetOperatorCorridorStatusUseCase(repository);
});

final getOfficerSelfUseCaseProvider = Provider<GetOfficerSelfUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetOfficerSelfUseCase(repository);
});

final updateOfficerLocationUseCaseProvider =
    Provider<UpdateOfficerLocationUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return UpdateOfficerLocationUseCase(repository);
});

final updateDutyStatusUseCaseProvider =
    Provider<UpdateDutyStatusUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return UpdateDutyStatusUseCase(repository);
});

final getUnassignedTasksUseCaseProvider =
    Provider<GetUnassignedTasksUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return GetUnassignedTasksUseCase(repository);
});

final manualAssignTaskUseCaseProvider =
    Provider<ManualAssignTaskUseCase>((ref) {
  final repository = ref.watch(trafficRepositoryProvider);
  return ManualAssignTaskUseCase(repository);
});
