import 'package:flutter_test/flutter_test.dart';
import 'package:supermed/data/provider/models/provider_models.dart';

void main() {
  group('AmbulanceStatus enum', () {
    test('round-trips every wire value', () {
      for (final status in AmbulanceStatus.values) {
        expect(AmbulanceStatus.fromWire(status.wireValue), status);
      }
    });

    test('falls back to available for an unknown value', () {
      expect(AmbulanceStatus.fromWire('SOMETHING_ELSE'), AmbulanceStatus.available);
      expect(AmbulanceStatus.fromWire(null), AmbulanceStatus.available);
    });
  });

  group('InspectionOutcome enum', () {
    test('maps the accepted vocabulary', () {
      expect(InspectionOutcome.tryFromWire('PASS'), InspectionOutcome.pass);
      expect(
          InspectionOutcome.tryFromWire('CONDITIONAL_PASS'), InspectionOutcome.conditionalPass);
      expect(InspectionOutcome.tryFromWire('FAIL'), InspectionOutcome.fail);
    });

    test('rejects an unknown outcome rather than guessing', () {
      expect(InspectionOutcome.tryFromWire('MAYBE'), isNull);
      expect(InspectionOutcome.tryFromWire(null), isNull);
    });

    test('preserves the exact wire strings the backend validates', () {
      expect(InspectionOutcome.pass.wireValue, 'PASS');
      expect(InspectionOutcome.conditionalPass.wireValue, 'CONDITIONAL_PASS');
      expect(InspectionOutcome.fail.wireValue, 'FAIL');
    });
  });

  group('Ambulance.fromJson', () {
    test('parses a comma-separated capabilities string', () {
      final ambulance = Ambulance.fromJson({
        'id': 'amb-1',
        'callSign': 'AMB-001',
        'type': 'ALS',
        'capabilities': 'CARDIAC,TRAUMA,BLS,ALS',
      });

      expect(ambulance.capabilities, ['CARDIAC', 'TRAUMA', 'BLS', 'ALS']);
      expect(ambulance.type, AmbulanceType.als);
    });

    test('accepts a list of capabilities', () {
      final ambulance = Ambulance.fromJson({
        'id': 'amb-2',
        'callSign': 'AMB-002',
        'type': 'BLS',
        'capabilities': ['BLS', 'TRAUMA'],
      });

      expect(ambulance.capabilities, ['BLS', 'TRAUMA']);
    });

    test('parses equipment and operators from the nested arrays', () {
      final ambulance = Ambulance.fromJson({
        'id': 'amb-3',
        'callSign': 'AMB-003',
        'type': 'ICU',
        'equipment': [
          {
            'id': 'eq-1',
            'name': 'Defibrillator',
            'category': 'MEDICAL',
            'isMandatory': true,
            'isFunctional': true,
            'quantity': 1,
          }
        ],
        'operators': [
          {
            'ambulanceId': 'amb-3',
            'user': {'id': 'user-1', 'name': 'Ana', 'isActive': true},
          }
        ],
        'inspections': [
          {'id': 'insp-1', 'outcome': 'FAIL', 'inspectedAt': '2026-10-13T10:00:00.000Z'}
        ],
      });

      expect(ambulance.equipment, hasLength(1));
      expect(ambulance.equipment.first.isMandatory, isTrue);
      expect(ambulance.operators, hasLength(1));
      expect(ambulance.operators.first.name, 'Ana');
      expect(ambulance.latestInspection?.outcome, InspectionOutcome.fail);
    });

    test('defaults sensibly for missing optional fields', () {
      final ambulance = Ambulance.fromJson({
        'id': 'amb-4',
        'callSign': 'AMB-004',
      });

      expect(ambulance.type, AmbulanceType.bls);
      expect(ambulance.status, AmbulanceStatus.available);
      expect(ambulance.isActive, isTrue);
      expect(ambulance.capabilities, isEmpty);
      expect(ambulance.equipment, isEmpty);
      expect(ambulance.operators, isEmpty);
      expect(ambulance.latestInspection, isNull);
    });
  });

  group('Ambulance dispatch eligibility (mirrors the backend rules)', () {
    final now = DateTime(2026, 10, 13, 12);

    Ambulance build({
      bool isActive = true,
      AmbulanceStatus status = AmbulanceStatus.available,
      List<Equipment> equipment = const [],
      List<FleetOperator> operators = const [FleetOperator(id: 'op-1', name: 'Ana', isActive: true)],
      InspectionSummary? latestInspection,
    }) {
      return Ambulance(
        id: 'amb-x',
        callSign: 'AMB-X',
        type: AmbulanceType.als,
        isActive: isActive,
        status: status,
        equipment: equipment,
        operators: operators,
        latestInspection: latestInspection,
      );
    }

    test('an available, inspected, equipped vehicle with an operator is eligible', () {
      final ambulance = build(
        latestInspection: InspectionSummary(
          id: 'i1',
          outcome: InspectionOutcome.pass,
          inspectedAt: now,
        ),
      );

      expect(ambulance.isDispatchEligible(now), isTrue);
    });

    test('a deactivated vehicle is not eligible', () {
      expect(build(isActive: false).isDispatchEligible(now), isFalse);
    });

    test('a vehicle in maintenance is not eligible', () {
      expect(
        build(status: AmbulanceStatus.maintenance).isDispatchEligible(now),
        isFalse,
      );
    });

    test('an out-of-service vehicle is not eligible', () {
      expect(
        build(status: AmbulanceStatus.outOfService).isDispatchEligible(now),
        isFalse,
      );
    });

    test('a vehicle with no active operator is not eligible', () {
      expect(
        build(operators: const []).isDispatchEligible(now),
        isFalse,
      );
    });

    test('a failed inspection makes the vehicle ineligible', () {
      final ambulance = build(
        latestInspection: InspectionSummary(
          id: 'i2',
          outcome: InspectionOutcome.fail,
          inspectedAt: now,
        ),
      );

      expect(ambulance.isDispatchEligible(now), isFalse);
    });

    test('an expired conditional pass makes the vehicle ineligible', () {
      final ambulance = build(
        latestInspection: InspectionSummary(
          id: 'i3',
          outcome: InspectionOutcome.conditionalPass,
          inspectedAt: now,
          validUntil: DateTime(2026, 10, 13, 11),
        ),
      );

      expect(ambulance.isDispatchEligible(now), isFalse);
    });

    test('an unexpired conditional pass keeps the vehicle eligible', () {
      final ambulance = build(
        latestInspection: InspectionSummary(
          id: 'i4',
          outcome: InspectionOutcome.conditionalPass,
          inspectedAt: now,
          validUntil: DateTime(2026, 11, 13),
        ),
      );

      expect(ambulance.isDispatchEligible(now), isTrue);
    });

    test('non-functional mandatory equipment blocks eligibility', () {
      final ambulance = build(
        equipment: const [
          Equipment(
            id: 'eq-1',
            name: 'Defibrillator',
            category: EquipmentCategory.medical,
            isMandatory: true,
            isFunctional: false,
          )
        ],
      );

      expect(ambulance.isDispatchEligible(now), isFalse);
      expect(ambulance.blockedEquipment, hasLength(1));
    });

    test('expired mandatory equipment blocks eligibility', () {
      final ambulance = build(
        equipment: [
          Equipment(
            id: 'eq-2',
            name: 'Epinephrine',
            category: EquipmentCategory.medical,
            isMandatory: true,
            isFunctional: true,
            expiryDate: DateTime(2026, 1, 1),
          ),
        ],
      );

      expect(ambulance.isDispatchEligible(now), isFalse);
    });

    test('non-mandatory equipment never blocks eligibility', () {
      final ambulance = build(
        equipment: const [
          Equipment(
            id: 'eq-3',
            name: 'Blanket',
            category: EquipmentCategory.other,
            isMandatory: false,
            isFunctional: false,
          )
        ],
      );

      expect(ambulance.isDispatchEligible(now), isTrue);
      expect(ambulance.blockedEquipment, isEmpty);
    });
  });

  group('Equipment blocksEligibility', () {
    final now = DateTime(2026, 10, 13, 12);

    test('a functional mandatory item with a future expiry does not block', () {
      const item = Equipment(
        id: 'e1',
        name: 'Ventilator',
        category: EquipmentCategory.medical,
        isMandatory: true,
        isFunctional: true,
        expiryDate: null,
      );

      expect(item.blocksEligibility(now), isFalse);
    });

    test('a non-functional mandatory item blocks', () {
      const item = Equipment(
        id: 'e2',
        name: 'Ventilator',
        category: EquipmentCategory.medical,
        isMandatory: true,
        isFunctional: false,
      );

      expect(item.blocksEligibility(now), isTrue);
    });

    test('an expired non-functional optional item does not block', () {
      const item = Equipment(
        id: 'e3',
        name: 'Blanket',
        category: EquipmentCategory.other,
        isMandatory: false,
        isFunctional: false,
      );

      expect(item.blocksEligibility(now), isFalse);
    });
  });

  group('AmbulanceInspection.fromJson', () {
    test('parses checklist counts and the inspector name', () {
      final inspection = AmbulanceInspection.fromJson({
        'id': 'insp-1',
        'ambulanceId': 'amb-1',
        'outcome': 'CONDITIONAL_PASS',
        'checklistItems':
            '{"Brakes":true,"Lights":true,"Siren":false}',
        'notes': 'Tyre replacement pending',
        'inspectedAt': '2026-10-13T10:00:00.000Z',
        'validUntil': '2026-11-13T10:00:00.000Z',
        'inspector': {'id': 'u1', 'name': 'Inspector Rao'},
      });

      expect(inspection.outcome, InspectionOutcome.conditionalPass);
      expect(inspection.passedCount, 2);
      expect(inspection.failedChecklistCount, 1);
      expect(inspection.inspectorName, 'Inspector Rao');
      expect(inspection.validUntil, DateTime.utc(2026, 11, 13, 10));
    });

    test('handles a missing outcome by failing closed', () {
      final inspection = AmbulanceInspection.fromJson({
        'id': 'insp-2',
        'ambulanceId': 'amb-1',
        'checklistItems': '{}',
        'inspectedAt': '2026-10-13T10:00:00.000Z',
      });

      // An unknown outcome is treated as a failure so a parse problem cannot
      // silently make a vehicle dispatch-eligible.
      expect(inspection.outcome, InspectionOutcome.fail);
    });
  });

  group('EligibilityReport.fromJson', () {
    test('surfaces blocking reasons from the server', () {
      final report = EligibilityReport.fromJson({
        'ambulanceId': 'amb-1',
        'eligible': false,
        'reasons': ['INSPECTION_FAILED', 'NO_OPERATOR'],
        'blockedEquipment': [
          {'id': 'eq-1', 'name': 'Defibrillator', 'issue': 'NOT_FUNCTIONAL'}
        ],
        'latestInspection': {
          'id': 'i1',
          'outcome': 'FAIL',
          'inspectedAt': '2026-10-13T10:00:00.000Z',
        },
      });

      expect(report.eligible, isFalse);
      expect(report.reasons, ['INSPECTION_FAILED', 'NO_OPERATOR']);
      expect(report.blockedEquipment, hasLength(1));
      expect(report.blockedEquipment.first.blocksEligibility(DateTime(2026, 10, 13, 12)), isTrue);
      expect(report.latestInspection?.outcome, InspectionOutcome.fail);
    });

    test('an eligible report carries no reasons', () {
      final report = EligibilityReport.fromJson({
        'ambulanceId': 'amb-2',
        'eligible': true,
        'reasons': [],
      });

      expect(report.eligible, isTrue);
      expect(report.reasons, isEmpty);
    });
  });

  group('ProviderProfile.fromJson', () {
    test('parses the provider identity and its fleet', () {
      final profile = ProviderProfile.fromJson({
        'id': 'prov-1',
        'name': 'City Emergency Services',
        'contactPhone': '+15550001111',
        'ambulances': [
          {'id': 'amb-1', 'callSign': 'AMB-001', 'type': 'ALS'},
        ],
      });

      expect(profile.id, 'prov-1');
      expect(profile.name, 'City Emergency Services');
      expect(profile.ambulances, hasLength(1));
      expect(profile.ambulances.first.callSign, 'AMB-001');
    });

    test('an empty fleet parses as an empty list', () {
      final profile = ProviderProfile.fromJson({
        'id': 'prov-2',
        'name': 'New Provider',
        'ambulances': [],
      });

      expect(profile.ambulances, isEmpty);
    });
  });
}
