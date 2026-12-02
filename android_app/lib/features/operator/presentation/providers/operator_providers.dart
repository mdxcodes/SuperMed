import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_providers.dart';

final getOperatorAssignmentUseCaseProvider = Provider<GetOperatorAssignmentUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return GetOperatorAssignmentUseCase(repository);
});

final getOperatorAssignmentsUseCaseProvider = Provider<GetOperatorAssignmentsUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return GetOperatorAssignmentsUseCase(repository);
});

final acceptAssignmentUseCaseProvider = Provider<AcceptAssignmentUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return AcceptAssignmentUseCase(repository);
});

final updateTripStateUseCaseProvider = Provider<UpdateTripStateUseCase>((ref) {
  final repository = ref.watch(emergencyRepositoryProvider);
  return UpdateTripStateUseCase(repository);
});