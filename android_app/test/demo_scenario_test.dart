// Unit tests for the demo scenario entry point.
//
// `startDemoEmergency()` prefills the emergency form with the seeded demo
// scenario (Indore coordinates, cardiac) and submits it. The matching/assignment
// and corridor activation live on the backend (see seed-demo.ts and
// operator.ts corridor activation), so these tests assert the *client* side of
// the contract: the request carries the expected demo fields and the notifier
// enters the `matching` step.

import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/domain/emergency/repositories/emergency_repository.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';

class _FakeEmergencyRepo implements EmergencyRepositoryInterface {
  CreateEmergencyRequest? captured;
  int createCalls = 0;

  @override
  Future<CreateEmergencyResponse> createEmergency(
    CreateEmergencyRequest request,
  ) async {
    createCalls++;
    captured = request;
    return CreateEmergencyResponse(emergency: _demoEmergency);
  }

  @override
  Future<EmergencyStatusResponse> pollEmergencyStatus(
    String emergencyId,
  ) async {
    return EmergencyStatusResponse(
      emergency: _demoEmergency.copyWith(
        status: EmergencyStatus.ambulanceAssigned,
      ),
    );
  }

  @override
  Future<EmergencyStatusResponse> getEmergencyStatus(String emergencyId) async {
    throw UnimplementedError();
  }

  @override
  Future<void> cancelEmergency(String emergencyId) async {}

  @override
  Future<OperatorAssignmentResponse> getOperatorAssignment() =>
      throw UnimplementedError();

  @override
  Future<OperatorAssignmentListResponse> getOperatorAssignments() =>
      throw UnimplementedError();

  @override
  Future<AcceptAssignmentResponse> acceptAssignment(String assignmentId) =>
      throw UnimplementedError();

  @override
  Future<UpdateTripStateResponse> updateTripState(
    String assignmentId,
    UpdateTripStateRequest request,
  ) => throw UnimplementedError();
}

final Emergency _demoEmergency = Emergency(
  id: 'demo-em-1',
  type: EmergencyType.cardiac,
  priority: EmergencyPriority.p1,
  status: EmergencyStatus.requested,
  assessment: const PatientAssessment(
    consciousness: ConsciousnessLevel.no,
    breathing: BreathingStatus.difficulty,
    bleeding: BleedingSeverity.minor,
    ageGroup: AgeGroup.adult,
  ),
  location: const EmergencyLocation(
    latitude: 22.7196,
    longitude: 75.8577,
    address: 'Indore, Madhya Pradesh, India',
    landmark: 'Palasia Chowk',
    accuracy: 10,
  ),
  patientId: 'demo-patient-1',
  createdAt: DateTime(2026, 10, 14),
);

void main() {
  group('EmergencyNotifier.startDemoEmergency', () {
    test(
      'submits a demo emergency prefilled from the seeded scenario',
      () async {
        final repo = _FakeEmergencyRepo();
        final notifier = EmergencyNotifier(
          CreateEmergencyUseCase(repo),
          PollEmergencyStatusUseCase(repo),
          CancelEmergencyUseCase(repo),
        );

        notifier.startDemoEmergency();

        // Let the asynchronous submit (POST) resolve.
        await Future.delayed(const Duration(milliseconds: 300));

        expect(repo.createCalls, 1);
        expect(repo.captured, isNotNull);
        expect(repo.captured!.type, EmergencyType.cardiac);
        expect(repo.captured!.assessment.consciousness, ConsciousnessLevel.no);
        expect(repo.captured!.assessment.breathing, BreathingStatus.difficulty);
        expect(repo.captured!.location.latitude, 22.7196);
        expect(repo.captured!.location.longitude, 75.8577);
        expect(repo.captured!.location.landmark, 'Palasia Chowk');
        expect(repo.captured!.notes, contains('Demo scenario'));

        // The notifier should have moved past submission into matching.
        expect(notifier.state.step, EmergencyFlowStep.matching);
        expect(notifier.state.emergency?.id, 'demo-em-1');

        notifier.dispose();
      },
    );

    test('does not submit twice when called multiple times', () async {
      final repo = _FakeEmergencyRepo();
      final notifier = EmergencyNotifier(
        CreateEmergencyUseCase(repo),
        PollEmergencyStatusUseCase(repo),
        CancelEmergencyUseCase(repo),
      );

      notifier.startDemoEmergency();
      notifier.startDemoEmergency();

      await Future.delayed(const Duration(milliseconds: 300));

      expect(repo.createCalls, 2);
      notifier.dispose();
    });
  });
}
