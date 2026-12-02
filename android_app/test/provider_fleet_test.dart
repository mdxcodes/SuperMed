import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/data/provider/datasources/provider_remote_data_source.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/provider/presentation/providers/provider_notifier.dart';
import 'package:supermed/features/provider/presentation/providers/provider_providers.dart';
import 'package:supermed/features/provider/presentation/screens/provider_fleet_screen.dart';
import 'package:supermed/features/provider/presentation/screens/provider_inspection_screen.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// In-memory stand-in for the provider data source so the notifier's state
/// machine can be exercised without a backend.
class FakeProviderRemoteDataSource implements ProviderRemoteDataSource {
  ProviderProfile profile = const ProviderProfile(id: 'p1', name: 'City Provider');
  List<Ambulance> ambulances = const [];
  List<AmbulanceInspection> inspections = const [];
  EligibilityReport? eligibilityReport;

  // Recorded calls, so a test can assert the notifier asked for the right thing.
  final List<String> calls = [];

  /// Set to make a write fail, to test the failure path.
  Object? writeError;

  /// Set to make a read fail, to test the failure path.
  Object? loadError;

  /// When true, ownership failures are simulated for another provider's fleet.
  bool simulateForbidden = false;

  void _maybeThrowWrite() {
    if (simulateForbidden) {
      throw EmergencyException.forbidden('You do not have permission');
    }
    if (writeError != null) throw writeError!;
  }

  void _maybeThrowLoad() {
    if (simulateForbidden) {
      throw EmergencyException.forbidden('You do not have permission');
    }
    if (loadError != null) throw loadError!;
  }

  @override
  Future<ProviderProfile> getProfile() async {
    calls.add('getProfile');
    _maybeThrowLoad();
    return profile;
  }

  @override
  Future<List<Ambulance>> getAmbulances({
    String? status,
    String? type,
    String? search,
  }) async {
    calls.add('getAmbulances');
    _maybeThrowLoad();
    var result = ambulances;
    if (status != null) {
      result = result.where((a) => a.status.wireValue == status).toList();
    }
    if (type != null) {
      result = result.where((a) => a.type.wireValue == type).toList();
    }
    if (search != null && search.trim().isNotEmpty) {
      final needle = search.trim().toLowerCase();
      result = result.where((a) {
        return a.callSign.toLowerCase().contains(needle) ||
            a.capabilities.any((c) => c.toLowerCase().contains(needle));
      }).toList();
    }
    return result;
  }

  @override
  Future<Ambulance> getAmbulance(String ambulanceId) async {
    calls.add('getAmbulance');
    _maybeThrowLoad();
    return ambulances.firstWhere(
      (a) => a.id == ambulanceId,
      orElse: () => throw EmergencyException.notFound('Ambulance not found'),
    );
  }

  @override
  Future<Ambulance> createAmbulance({
    required String callSign,
    required AmbulanceType type,
    String? providerName,
    double? currentLat,
    double? currentLng,
    List<String> capabilities = const [],
    AmbulanceStatus status = AmbulanceStatus.available,
  }) async {
    calls.add('createAmbulance');
    _maybeThrowWrite();
    final created = Ambulance(
      id: 'amb-new',
      callSign: callSign,
      type: type,
      status: status,
      capabilities: capabilities,
      operators: const [FleetOperator(id: 'op-1', name: 'Ana', isActive: true)],
    );
    ambulances = [...ambulances, created];
    return created;
  }

  @override
  Future<Ambulance> updateAmbulance({
    required String ambulanceId,
    String? callSign,
    AmbulanceType? type,
    String? providerName,
    double? currentLat,
    double? currentLng,
    List<String>? capabilities,
    AmbulanceStatus? status,
    bool? isActive,
  }) async {
    calls.add('updateAmbulance');
    _maybeThrowWrite();
    final existing = ambulances.firstWhere((a) => a.id == ambulanceId);
    final updated = Ambulance(
      id: existing.id,
      callSign: callSign ?? existing.callSign,
      type: type ?? existing.type,
      status: status ?? existing.status,
      capabilities: capabilities ?? existing.capabilities,
      operators: existing.operators,
    );
    ambulances = ambulances.map((a) => a.id == ambulanceId ? updated : a).toList();
    return updated;
  }

  @override
  Future<void> deactivateAmbulance(String ambulanceId) async {
    calls.add('deactivateAmbulance');
    _maybeThrowWrite();
  }

  @override
  Future<List<Equipment>> getEquipment(String ambulanceId) async {
    calls.add('getEquipment');
    _maybeThrowLoad();
    return const [];
  }

  @override
  Future<Equipment> addEquipment({
    required String ambulanceId,
    required String name,
    required EquipmentCategory category,
    int quantity = 1,
    bool isMandatory = false,
    bool isFunctional = true,
    DateTime? expiryDate,
    String? notes,
  }) async {
    calls.add('addEquipment');
    _maybeThrowWrite();
    return Equipment(
      id: 'eq-new',
      name: name,
      category: category,
      quantity: quantity,
      isMandatory: isMandatory,
      isFunctional: isFunctional,
    );
  }

  @override
  Future<Equipment> updateEquipment({
    required String equipmentId,
    String? name,
    EquipmentCategory? category,
    int? quantity,
    bool? isMandatory,
    bool? isFunctional,
    DateTime? expiryDate,
    String? notes,
  }) async {
    calls.add('updateEquipment');
    _maybeThrowWrite();
    return Equipment(
      id: equipmentId,
      name: name ?? 'Equipment',
      category: category ?? EquipmentCategory.other,
      isMandatory: isMandatory ?? false,
      isFunctional: isFunctional ?? true,
    );
  }

  @override
  Future<void> removeEquipment(String equipmentId) async {
    calls.add('removeEquipment');
    _maybeThrowWrite();
  }

  @override
  Future<void> assignOperator({
    required String ambulanceId,
    required String operatorId,
  }) async {
    calls.add('assignOperator');
    _maybeThrowWrite();
  }

  @override
  Future<void> removeOperator(String ambulanceId) async {
    calls.add('removeOperator');
    _maybeThrowWrite();
  }

  @override
  Future<List<AmbulanceInspection>> getInspections(String ambulanceId) async {
    calls.add('getInspections');
    _maybeThrowLoad();
    return inspections;
  }

  @override
  Future<AmbulanceInspection> createInspection({
    required String ambulanceId,
    required InspectionOutcome outcome,
    required Map<String, bool> checklistItems,
    Map<String, bool>? mandatoryEquipmentChecks,
    Map<String, bool>? documentChecks,
    List<String> failedItems = const [],
    String? notes,
    DateTime? validUntil,
  }) async {
    calls.add('createInspection');
    _maybeThrowWrite();
    return AmbulanceInspection(
      id: 'insp-new',
      ambulanceId: ambulanceId,
      outcome: outcome,
      checklistItems: checklistItems,
      failedItems: failedItems,
      notes: notes,
      inspectedAt: DateTime.now(),
      validUntil: validUntil,
      inspectorName: 'Test Inspector',
    );
  }

  @override
  Future<EligibilityReport> getEligibility(String ambulanceId) async {
    calls.add('getEligibility');
    _maybeThrowLoad();
    return eligibilityReport ??
        const EligibilityReport(eligible: true, reasons: []);
  }
}

/// Scrolls [finder] into view, building any lazy list item it refers to.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Ambulance buildAmbulance({
  String id = 'amb-1',
  String callSign = 'AMB-001',
  AmbulanceType type = AmbulanceType.als,
  AmbulanceStatus status = AmbulanceStatus.available,
  bool isActive = true,
  List<String> capabilities = const ['BLS', 'ALS'],
  List<Equipment> equipment = const [],
  List<FleetOperator> operators = const [
    FleetOperator(id: 'op-1', name: 'Ana', isActive: true)
  ],
  InspectionSummary? latestInspection,
}) {
  return Ambulance(
    id: id,
    callSign: callSign,
    type: type,
    status: status,
    isActive: isActive,
    capabilities: capabilities,
    equipment: equipment,
    operators: operators,
    latestInspection: latestInspection,
  );
}

void main() {
  group('Provider fleet list screen', () {
    testWidgets('loads the fleet and renders each vehicle', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [
          buildAmbulance(id: 'amb-1', callSign: 'AMB-001'),
          buildAmbulance(id: 'amb-2', callSign: 'AMB-002', type: AmbulanceType.bls),
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(
            home: ProviderFleetScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(fake.calls.contains('getAmbulances'), isTrue);
      expect(find.text('AMB-001'), findsOneWidget);
      expect(find.text('AMB-002'), findsOneWidget);
      // Both have an active operator and no blocking rule.
      expect(find.text('Dispatch-ready'), findsNWidgets(2));
    });

    testWidgets('shows an empty state when the provider has no vehicles',
        (tester) async {
      final fake = FakeProviderRemoteDataSource()..ambulances = const [];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(home: ProviderFleetScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No ambulances yet'), findsOneWidget);
      // The empty state offers the action, and the floating button repeats it.
      expect(find.text('Register ambulance'), findsNWidgets(2));
    });

    testWidgets('distinguishes a filtered-empty fleet from an empty fleet',
        (tester) async {
      // The single vehicle is AVAILABLE, so filtering to OUT_OF_SERVICE
      // empties the list without the fleet itself being empty.
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [buildAmbulance(callSign: 'AMB-001')];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(home: ProviderFleetScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AMB-001'), findsOneWidget);

      // Apply the status filter chip.
      await tester.tap(find.text('Out of service'));
      await tester.pumpAndSettle();

      expect(find.text('No matching vehicles'), findsOneWidget);
      expect(find.text('No ambulances yet'), findsNothing);
      expect(find.text('Clear filters'), findsOneWidget);
    });

    testWidgets('marks a failed-inspection vehicle as blocked', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [
          buildAmbulance(
            callSign: 'AMB-FAILED',
            latestInspection: InspectionSummary(
              id: 'insp-1',
              outcome: InspectionOutcome.fail,
              inspectedAt: DateTime.now(),
            ),
          ),
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(home: ProviderFleetScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed last inspection'), findsOneWidget);
      expect(find.text('Dispatch-ready'), findsNothing);
    });

    testWidgets('surfaces a load failure with a retry affordance', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..loadError = EmergencyException.server('Fleet unavailable')
        ..ambulances = const [];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: const MaterialApp(home: ProviderFleetScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Fleet unavailable'), findsNWidgets(2));
      expect(find.text('Try Again'), findsOneWidget);
    });
  });

  group('ProviderNotifier workflow', () {
    test('creates an ambulance and refreshes the fleet', () async {
      final fake = FakeProviderRemoteDataSource();
      final container = ProviderContainer(
        overrides: [
          providerRemoteDataSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      final created = await container
          .read(providerNotifierProvider.notifier)
          .createAmbulance(callSign: 'AMB-900', type: AmbulanceType.als);

      expect(created, isNotNull);
      expect(created!.callSign, 'AMB-900');
      expect(fake.calls, contains('createAmbulance'));
      expect(fake.calls, contains('getAmbulances'));
      expect(container.read(providerNotifierProvider).ambulances, hasLength(1));
      expect(container.read(providerNotifierProvider).lastAction, 'registered');
    });

    test('exposes the server error when a write is rejected', () async {
      final fake = FakeProviderRemoteDataSource()
        ..writeError = EmergencyException.conflict('Call sign already in use');

      final container = ProviderContainer(
        overrides: [
          providerRemoteDataSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      final created = await container
          .read(providerNotifierProvider.notifier)
          .createAmbulance(callSign: 'AMB-DUP', type: AmbulanceType.als);

      expect(created, isNull);
      expect(container.read(providerNotifierProvider).error,
          'Call sign already in use');
      expect(container.read(providerNotifierProvider).isSubmitting, isFalse);
    });

    test('a forbidden write reports permission failure', () async {
      final fake = FakeProviderRemoteDataSource()..simulateForbidden = true;

      final container = ProviderContainer(
        overrides: [
          providerRemoteDataSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(providerNotifierProvider.notifier)
          .assignOperator(ambulanceId: 'amb-1', operatorId: 'op-9');

      expect(ok, isFalse);
      expect(container.read(providerNotifierProvider).error,
          contains('permission'));
    });

    test('records an inspection then refreshes eligibility', () async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [buildAmbulance(id: 'amb-1')];

      final container = ProviderContainer(
        overrides: [
          providerRemoteDataSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(providerNotifierProvider.notifier)
          .openAmbulance('amb-1');

      final inspection = await container
          .read(providerNotifierProvider.notifier)
          .submitInspection(
        ambulanceId: 'amb-1',
        outcome: InspectionOutcome.fail,
        checklistItems: {'Brakes': false},
        failedItems: ['Brakes'],
        notes: 'Brake failure',
      );

      expect(inspection, isNotNull);
      expect(inspection!.outcome, InspectionOutcome.fail);
      expect(fake.calls, contains('createInspection'));
      expect(fake.calls, contains('getEligibility'));
      expect(container.read(providerNotifierProvider).selectedAmbulance, isNotNull);
    });

    test('counts how many vehicles are dispatch-ready', () async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [
          buildAmbulance(id: 'amb-1', callSign: 'AMB-001'),
          buildAmbulance(
            id: 'amb-2',
            callSign: 'AMB-002',
            status: AmbulanceStatus.maintenance,
          ),
          buildAmbulance(
            id: 'amb-3',
            callSign: 'AMB-003',
            latestInspection: InspectionSummary(
              id: 'insp-1',
              outcome: InspectionOutcome.fail,
              inspectedAt: DateTime.now(),
            ),
          ),
        ];

      final container = ProviderContainer(
        overrides: [
          providerRemoteDataSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      await container.read(providerNotifierProvider.notifier).loadFleet();
      await pumpEventQueue();

      final state = container.read(providerNotifierProvider);
      expect(state.ambulances, hasLength(3));
      expect(state.eligibleCount, 1);
    });
  });

  group('Inspection screen', () {
    /// Renders the inspection form on a tall surface so the whole form (not
    /// just the first viewport of the lazily-built list) is laid out.
    Future<void> pumpInspection(
      WidgetTester tester,
      FakeProviderRemoteDataSource fake,
    ) async {
      final size = tester.binding.window.physicalSize;
      final ratio = tester.binding.window.devicePixelRatio;
      tester.binding.window.physicalSizeTestValue =
          const Size(1080, 3600);
      tester.binding.window.devicePixelRatioTestValue = ratio;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
      addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
      addTearDown(() => tester.binding.window.physicalSizeTestValue = size);

      // The form navigates back on success, so the test needs a real router.
      // `/detail` stands in for the vehicle detail screen it returns to, and
      // the inspection screen is pushed onto it so a pop has somewhere to go.
      final router = GoRouter(
        initialLocation: '/detail',
        routes: [
          GoRoute(
            path: '/detail',
            builder: (context, __) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => context.push('/inspect'),
                  child: const Text('Vehicle detail'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/inspect',
            builder: (_, __) =>
                const ProviderInspectionScreen(ambulanceId: 'amb-1'),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerRemoteDataSourceProvider.overrideWithValue(fake),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vehicle detail'));
      await tester.pumpAndSettle();
    }

    testWidgets('records a FAIL and explains the consequence', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [
          buildAmbulance(
            callSign: 'AMB-001',
            equipment: const [
              Equipment(
                id: 'eq-1',
                name: 'Defibrillator',
                category: EquipmentCategory.medical,
                isMandatory: true,
              ),
            ],
          ),
        ];

      await pumpInspection(tester, fake);

      expect(find.text('Vehicle checklist'), findsOneWidget);
      expect(find.text('Medical equipment'), findsOneWidget);
      expect(find.text('Defibrillator'), findsOneWidget);
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('Inspection outcome'), findsOneWidget);

      // Fail one checklist item, then choose FAIL as the outcome.
      await tester.tap(find.text('Brakes').first);
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Fail'));
      await tester.tap(find.text('Fail'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('removes AMB-001 from automatic matching'),
        findsOneWidget,
      );

      // Notes become mandatory once something failed.
      await _scrollTo(tester, find.text('Record FAIL'));
      await tester.tap(find.text('Record FAIL'));
      await tester.pumpAndSettle();
      expect(find.text('Notes are required when items failed'), findsOneWidget);

      await _scrollTo(tester, find.widgetWithText(TextFormField, 'Inspector notes'));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Inspector notes'), 'Brake pads worn');
      await _scrollTo(tester, find.text('Record FAIL'));
      await tester.tap(find.text('Record FAIL'));
      await tester.pumpAndSettle();

      expect(fake.calls, contains('createInspection'));
      expect(fake.calls, contains('getEligibility'));

      // Returning to the vehicle detail screen confirms the success path.
      expect(find.text('Vehicle detail'), findsOneWidget);
      expect(find.text('Record inspection'), findsNothing);
    });

    testWidgets('a PASS needs no notes', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [buildAmbulance(callSign: 'AMB-001')];

      await pumpInspection(tester, fake);

      await _scrollTo(tester, find.text('Record inspection'));
      await tester.tap(find.text('Record inspection'));
      await tester.pumpAndSettle();

      expect(fake.calls, contains('createInspection'));
      expect(find.text('Notes are required when items failed'), findsNothing);

      // A PASS needs no notes and returns to the vehicle detail screen.
      expect(find.text('Vehicle detail'), findsOneWidget);
      expect(find.text('Record inspection'), findsNothing);
    });

    testWidgets('warns when the chosen outcome differs from the checks',
        (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [buildAmbulance(callSign: 'AMB-001')];

      await pumpInspection(tester, fake);

      // Everything passed but the inspector chooses FAIL.
      await _scrollTo(tester, find.text('Fail'));
      await tester.tap(find.text('Fail'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Your checks suggest "Pass"'),
        findsOneWidget,
      );
    });

    testWidgets('surfaces a rejected submission', (tester) async {
      final fake = FakeProviderRemoteDataSource()
        ..ambulances = [buildAmbulance(callSign: 'AMB-001')]
        ..writeError = EmergencyException.conflict('Inspection conflict');

      await pumpInspection(tester, fake);

      await _scrollTo(tester, find.text('Record inspection'));
      await tester.tap(find.text('Record inspection'));
      await tester.pumpAndSettle();

      expect(find.text('Inspection conflict'), findsOneWidget);
    });
  });
}
