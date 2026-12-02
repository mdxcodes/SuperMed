import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_providers.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/domain/emergency/usecases/emergency_usecases.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

enum EmergencyFlowStep {
  typeSelection,
  condition,
  location,
  review,
  submitting,
  matching,
  assigned,
  noAmbulance,
  error,
}

class EmergencyFormState {
  final EmergencyType? selectedType;
  final PatientAssessment? assessment;
  final EmergencyLocation? location;
  final String? patientPhone;
  final String? callerPhone;
  final String? notes;

  const EmergencyFormState({
    this.selectedType,
    this.assessment,
    this.location,
    this.patientPhone,
    this.callerPhone,
    this.notes,
  });

  EmergencyFormState copyWith({
    EmergencyType? selectedType,
    PatientAssessment? assessment,
    EmergencyLocation? location,
    String? patientPhone,
    String? callerPhone,
    String? notes,
    bool clearType = false,
    bool clearAssessment = false,
    bool clearLocation = false,
  }) {
    return EmergencyFormState(
      selectedType: clearType ? null : (selectedType ?? this.selectedType),
      assessment: clearAssessment ? null : (assessment ?? this.assessment),
      location: clearLocation ? null : (location ?? this.location),
      patientPhone: patientPhone ?? this.patientPhone,
      callerPhone: callerPhone ?? this.callerPhone,
      notes: notes ?? this.notes,
    );
  }

  bool get isValidForSubmission {
    return selectedType != null && assessment != null && location != null;
  }
}

class EmergencyState {
  final EmergencyFlowStep step;
  final EmergencyFormState form;
  final Emergency? emergency;
  final bool isSubmitting;
  final bool isPolling;
  final String? error;
  final String? matchingMessage;
  final int pollAttempts;

  const EmergencyState({
    this.step = EmergencyFlowStep.typeSelection,
    this.form = const EmergencyFormState(),
    this.emergency,
    this.isSubmitting = false,
    this.isPolling = false,
    this.error,
    this.matchingMessage,
    this.pollAttempts = 0,
  });

  EmergencyState copyWith({
    EmergencyFlowStep? step,
    EmergencyFormState? form,
    Emergency? emergency,
    bool? isSubmitting,
    bool? isPolling,
    String? error,
    String? matchingMessage,
    int? pollAttempts,
    bool clearError = false,
  }) {
    return EmergencyState(
      step: step ?? this.step,
      form: form ?? this.form,
      emergency: emergency ?? this.emergency,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isPolling: isPolling ?? this.isPolling,
      error: clearError ? null : (error ?? this.error),
      matchingMessage: matchingMessage ?? this.matchingMessage,
      pollAttempts: pollAttempts ?? this.pollAttempts,
    );
  }

  bool get isTerminal =>
      step == EmergencyFlowStep.assigned ||
      step == EmergencyFlowStep.noAmbulance ||
      step == EmergencyFlowStep.error;
}

class EmergencyNotifier extends StateNotifier<EmergencyState> {
  final CreateEmergencyUseCase _createEmergencyUseCase;
  final PollEmergencyStatusUseCase _pollEmergencyStatusUseCase;
  final CancelEmergencyUseCase _cancelEmergencyUseCase;

  bool _isActive = true;

  EmergencyNotifier(
    this._createEmergencyUseCase,
    this._pollEmergencyStatusUseCase,
    this._cancelEmergencyUseCase,
  ) : super(const EmergencyState());

  @override
  void dispose() {
    _isActive = false;
    super.dispose();
  }

  void selectEmergencyType(EmergencyType type) {
    state = state.copyWith(
      step: EmergencyFlowStep.condition,
      form: state.form.copyWith(selectedType: type, clearAssessment: true),
      clearError: true,
    );
  }

  void setAssessment(PatientAssessment assessment) {
    state = state.copyWith(
      step: EmergencyFlowStep.location,
      form: state.form.copyWith(assessment: assessment),
      clearError: true,
    );
  }

  void setLocation(EmergencyLocation location) {
    state = state.copyWith(
      step: EmergencyFlowStep.review,
      form: state.form.copyWith(location: location),
      clearError: true,
    );
  }

  void updatePhoneNumbers({String? patientPhone, String? callerPhone}) {
    state = state.copyWith(
      form: state.form.copyWith(
        patientPhone: patientPhone,
        callerPhone: callerPhone,
      ),
    );
  }

  void updateNotes(String? notes) {
    state = state.copyWith(form: state.form.copyWith(notes: notes));
  }

  void goBack() {
    switch (state.step) {
      case EmergencyFlowStep.condition:
        state = state.copyWith(
          step: EmergencyFlowStep.typeSelection,
          form: state.form.copyWith(clearType: true),
          clearError: true,
        );
        break;
      case EmergencyFlowStep.location:
        state = state.copyWith(
          step: EmergencyFlowStep.condition,
          clearError: true,
        );
        break;
      case EmergencyFlowStep.review:
        state = state.copyWith(
          step: EmergencyFlowStep.location,
          clearError: true,
        );
        break;
      case EmergencyFlowStep.submitting:
      case EmergencyFlowStep.matching:
      case EmergencyFlowStep.assigned:
      case EmergencyFlowStep.noAmbulance:
      case EmergencyFlowStep.error:
        // Don't go back from these states
        break;
      case EmergencyFlowStep.typeSelection:
        break;
    }
  }

  Future<void> submitEmergency() async {
    if (!state.form.isValidForSubmission) {
      state = state.copyWith(
        step: EmergencyFlowStep.error,
        error: 'Please complete all required steps',
      );
      return;
    }

    state = state.copyWith(
      step: EmergencyFlowStep.submitting,
      isSubmitting: true,
      clearError: true,
    );

    try {
      final request = CreateEmergencyRequest(
        type: state.form.selectedType!,
        assessment: state.form.assessment!,
        location: state.form.location!,
        patientPhone: state.form.patientPhone,
        callerPhone: state.form.callerPhone,
        notes: state.form.notes,
      );

      final response = await _createEmergencyUseCase(request);

      state = state.copyWith(
        step: EmergencyFlowStep.matching,
        isSubmitting: false,
        emergency: response.emergency,
        matchingMessage: 'Finding the right ambulance...',
        pollAttempts: 0,
      );

      _startPolling(response.emergency.id);
    } on EmergencyException catch (e) {
      state = state.copyWith(
        step: EmergencyFlowStep.error,
        isSubmitting: false,
        error: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        step: EmergencyFlowStep.error,
        isSubmitting: false,
        error: AppErrors.unknown,
      );
    }
  }

  void _startPolling(String emergencyId) {
    state = state.copyWith(isPolling: true);
    _pollLoop(emergencyId);
  }

  Future<void> _pollLoop(String emergencyId) async {
    while (state.isPolling && _isActive) {
      await Future.delayed(const Duration(seconds: 5));

      if (!state.isPolling || !_isActive) break;

      try {
        final response = await _pollEmergencyStatusUseCase(emergencyId);

        if (!_isActive) break;

        final emergency = response.emergency;
        state = state.copyWith(
          emergency: emergency,
          pollAttempts: state.pollAttempts + 1,
        );

        switch (emergency.status) {
          case EmergencyStatus.ambulanceAssigned:
            state = state.copyWith(
              step: EmergencyFlowStep.assigned,
              isPolling: false,
              matchingMessage: null,
            );
            return;
          case EmergencyStatus.noAmbulanceAvailable:
            state = state.copyWith(
              step: EmergencyFlowStep.noAmbulance,
              isPolling: false,
              matchingMessage: emergency.assignment != null
                  ? null
                  : 'We are still looking for a suitable emergency ambulance.',
            );
            return;
          case EmergencyStatus.cancelled:
            state = state.copyWith(
              step: EmergencyFlowStep.error,
              isPolling: false,
              error: 'Emergency was cancelled',
            );
            return;
          case EmergencyStatus.ambulanceMatching:
            _updateMatchingMessage();
            break;
          default:
            _updateMatchingMessage();
            break;
        }
      } on EmergencyException catch (e) {
        if (!_isActive) break;
        state = state.copyWith(
          step: EmergencyFlowStep.error,
          isPolling: false,
          error: e.message,
        );
        return;
      } catch (e) {
        if (!_isActive) break;
        // Continue polling on network errors
        _updateMatchingMessage();
      }
    }
  }

  void _updateMatchingMessage() {
    final messages = [
      'Finding the right ambulance...',
      'Checking nearby emergency resources...',
      'Matching with available units...',
      'Coordinating with dispatch...',
    ];
    final index = state.pollAttempts % messages.length;
    state = state.copyWith(matchingMessage: messages[index]);
  }

  Future<void> cancelEmergency() async {
    if (state.emergency == null) return;

    state = state.copyWith(isSubmitting: true);

    try {
      await _cancelEmergencyUseCase(state.emergency!.id);
      state = const EmergencyState();
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        error: 'Failed to cancel emergency. Please try again.',
      );
    }
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void reset() {
    state = const EmergencyState();
  }

  /// Prefills the form with the documented three-device demo scenario and
  /// immediately submits it. Wired to the patient "Start Demo Emergency"
  /// action, which is only exposed when `AppConfig.demoMode` is `true`.
  ///
  /// The demo emergency is reported from Indore (the seeded demo city), where
  /// the single seeded ambulance has a null position but is still the only
  /// eligible unit, so the matcher assigns it and the corridor/clearance tasks
  /// activate as the operator progresses the trip state.
  void startDemoEmergency() {
    state = state.copyWith(
      step: EmergencyFlowStep.review,
      isSubmitting: false,
      isPolling: false,
      pollAttempts: 0,
      clearError: true,
      form: const EmergencyFormState(
        selectedType: EmergencyType.cardiac,
        assessment: PatientAssessment(
          consciousness: ConsciousnessLevel.no,
          breathing: BreathingStatus.difficulty,
          bleeding: BleedingSeverity.minor,
          ageGroup: AgeGroup.adult,
        ),
        location: EmergencyLocation(
          latitude: 22.7196,
          longitude: 75.8577,
          address: 'Indore, Madhya Pradesh, India',
          landmark: 'Palasia Chowk',
          accuracy: 10,
        ),
        patientPhone: '+91-98765-0100',
        notes: 'Demo scenario - seeded corridor activation.',
      ),
    );
    submitEmergency();
  }
}

final emergencyNotifierProvider =
    StateNotifierProvider<EmergencyNotifier, EmergencyState>((ref) {
      return EmergencyNotifier(
        ref.watch(createEmergencyUseCaseProvider),
        ref.watch(pollEmergencyStatusUseCaseProvider),
        ref.watch(cancelEmergencyUseCaseProvider),
      );
    });
