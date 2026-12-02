// Tests for the emergency creation payload's optional-field contract.
//
// These exist because the app emitted every nullable field as an explicit
// `null`, and the backend validator treated `null` as a type error for an
// optional field ("expected string, received null"). Absent and null are both
// valid for an optional field; only a wrong *type* is not.

import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/auth/models/auth_models.dart';

void main() {
  group('CreateEmergencyRequest payload', () {
    test('omits absent optional fields rather than sending null', () {
      final request = CreateEmergencyRequest(
        type: EmergencyType.trauma,
        assessment: const PatientAssessment(
          consciousness: ConsciousnessLevel.yes,
          breathing: BreathingStatus.normal,
          bleeding: BleedingSeverity.none,
          ageGroup: AgeGroup.adult,
        ),
        location: const EmergencyLocation(
          latitude: 22.7196,
          longitude: 75.8577,
        ),
      );

      final json = request.toJson();

      // The optional fields must be absent, not present-as-null.
      expect(json.containsKey('additionalNotes'), isFalse);
      expect(json.containsKey('landmark'), isFalse);
      expect(json.containsKey('accuracy'), isFalse);
      expect(json.containsKey('patientPhone'), isFalse);
      expect(json.containsKey('callerPhone'), isFalse);
      expect(json.containsKey('notes'), isFalse);

      // The required fields are still present.
      expect(json['type'], 'TRAUMA');
      expect(json['assessment'], isA<Map<String, dynamic>>());
      expect(json['location'], isA<Map<String, dynamic>>());
    });

    test('nested optional fields are omitted too, not just top level', () {
      final request = CreateEmergencyRequest(
        type: EmergencyType.cardiac,
        assessment: const PatientAssessment(
          consciousness: ConsciousnessLevel.yes,
          breathing: BreathingStatus.normal,
          bleeding: BleedingSeverity.none,
          ageGroup: AgeGroup.adult,
        ),
        location: const EmergencyLocation(
          latitude: 22.7196,
          longitude: 75.8577,
        ),
      );

      final json = request.toJson();
      final assessment = json['assessment'] as Map<String, dynamic>;
      final location = json['location'] as Map<String, dynamic>;

      expect(assessment.containsKey('additionalNotes'), isFalse);
      expect(location.containsKey('landmark'), isFalse);
      expect(location.containsKey('accuracy'), isFalse);

      // Required nested values survive.
      expect(location['latitude'], 22.7196);
      expect(assessment['consciousness'], 'YES');
    });

    test('includes optional fields when they are actually supplied', () {
      final request = CreateEmergencyRequest(
        type: EmergencyType.trauma,
        assessment: const PatientAssessment(
          consciousness: ConsciousnessLevel.yes,
          breathing: BreathingStatus.normal,
          bleeding: BleedingSeverity.none,
          ageGroup: AgeGroup.adult,
          additionalNotes: 'Possible fractured leg',
        ),
        location: const EmergencyLocation(
          latitude: 22.7196,
          longitude: 75.8577,
          address: '12 Residency Road',
          landmark: 'Opposite the chemist',
          accuracy: 8.5,
        ),
        patientPhone: '+15551234567',
        callerPhone: '+15559998888',
        notes: 'Second floor, no lift',
      );

      final json = request.toJson();
      final assessment = json['assessment'] as Map<String, dynamic>;
      final location = json['location'] as Map<String, dynamic>;

      expect(assessment['additionalNotes'], 'Possible fractured leg');
      expect(location['landmark'], 'Opposite the chemist');
      expect(location['accuracy'], 8.5);
      expect(json['patientPhone'], '+15551234567');
      expect(json['callerPhone'], '+15559998888');
      expect(json['notes'], 'Second floor, no lift');
    });
  });

  group('RegisterRequest payload', () {
    test('sends the exact keys the endpoint requires', () {
      // Regression: registration reused the login request type, which had no
      // name field, so the backend rejected every registration.
      final json = RegisterRequest(
        email: 'a@example.com',
        password: 'password123',
        name: 'Test Patient',
      ).toJson();

      expect(json.keys.toSet(), {'name', 'email', 'password'});
      expect(json['name'], 'Test Patient');
      expect(json.containsKey('phone'), isFalse);
    });

    test('omits an absent phone rather than sending null', () {
      final json = RegisterRequest(
        email: 'b@example.com',
        password: 'password123',
        name: 'B',
      ).toJson();

      expect(json.containsKey('phone'), isFalse);
    });
  });
}
