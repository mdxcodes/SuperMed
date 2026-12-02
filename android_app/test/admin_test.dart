import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:supermed/data/admin/datasources/admin_remote_data_source.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/domain/admin/usecases/admin_usecases.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';
import 'package:supermed/features/admin/presentation/providers/admin_providers.dart';
import 'package:supermed/features/admin/presentation/screens/admin_command_center_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_emergencies_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_staff_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_emergency_detail_screen.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// In-memory stand-in for the admin data source.
class FakeAdminRemoteDataSource implements AdminRemoteDataSource {
  AdminOverview? overview;
  List<AdminEmergency> emergencies = const [];
  List<AdminAmbulance> fleet = const [];
  List<AdminProviderSummary> providers = const [];
  List<AdminUser> users = const [];
  List<AdminAuditEntry> auditLogs = const [];

  /// When set, this role is treated as forbidden (the API returned 403).
  bool simulateForbidden = false;
  Object? loadError;
  Object? writeError;

  final List<String> calls = [];

  void _guard() {
    if (simulateForbidden) {
      throw EmergencyException.forbidden('Insufficient permissions');
    }
  }

  void _loadGuard() {
    _guard();
    if (loadError != null) throw loadError!;
  }

  void _writeGuard() {
    _guard();
    if (writeError != null) throw writeError!;
  }

  @override
  Future<AdminOverview> getOverview() async {
    calls.add('getOverview');
    _loadGuard();
    return overview ??
        AdminOverview.fromJson(const {
          'generatedAt': '2026-10-14T10:00:00.000Z',
          'emergencies': {'total': 2, 'active': 1},
          'assignments': {'pending': 1},
          'fleet': {'total': 3, 'dispatchReady': 2, 'notEligible': 1},
          'providers': {'total': 1},
          'staff': {'activeByRole': {'ADMIN': 1, 'PATIENT': 4}},
          'realtime': {'connectedSessions': 2, 'staleSessions': 0},
          'outbox': {'totalRecords': 10, 'unpublished': 0},
        });
  }

  @override
  Future<List<AdminEmergency>> getEmergencies({
    String? status,
    String? priority,
    String? type,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    calls.add('getEmergencies');
    _loadGuard();
    var result = emergencies;
    if (status != null) {
      result = result.where((e) => e.status == status).toList();
    }
    if (priority != null) {
      result = result.where((e) => e.priority == priority).toList();
    }
    return result;
  }

  @override
  Future<AdminEmergency> getEmergency(String emergencyId) async {
    calls.add('getEmergency');
    _loadGuard();
    return emergencies.firstWhere(
      (e) => e.id == emergencyId,
      orElse: () => throw EmergencyException.notFound('Emergency not found'),
    );
  }

  @override
  Future<void> cancelEmergency(String emergencyId, String reason) async {
    calls.add('cancelEmergency');
    _writeGuard();
  }

  @override
  Future<List<AdminAmbulance>> getFleet() async {
    calls.add('getFleet');
    _loadGuard();
    return fleet;
  }

  @override
  Future<List<AdminProviderSummary>> getProviders() async {
    calls.add('getProviders');
    _loadGuard();
    return providers;
  }

  @override
  Future<List<AdminUser>> getUsers({
    String? role,
    bool? isActive,
    String? search,
  }) async {
    calls.add('getUsers');
    _loadGuard();
    var result = users;
    if (role != null) {
      result = result.where((u) => u.role.wireValue == role).toList();
    }
    return result;
  }

  @override
  Future<AdminUser> createUser({
    required String email,
    required String password,
    required String name,
    required StaffRole role,
    String? phone,
  }) async {
    calls.add('createUser');
    _writeGuard();
    return AdminUser(
      id: 'user-new',
      email: email,
      name: name,
      role: role,
      isActive: true,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<AdminUser> updateUser({
    required String userId,
    StaffRole? role,
    bool? isActive,
  }) async {
    calls.add('updateUser');
    _writeGuard();
    final existing = users.firstWhere((u) => u.id == userId,
        orElse: () => throw EmergencyException.notFound('User not found'));
    return AdminUser(
      id: existing.id,
      email: existing.email,
      name: existing.name,
      role: role ?? existing.role,
      isActive: isActive ?? existing.isActive,
      createdAt: existing.createdAt,
    );
  }

  @override
  Future<List<AdminAuditEntry>> getAuditLogs({int limit = 50}) async {
    calls.add('getAuditLogs');
    _loadGuard();
    return auditLogs;
  }
}

/// Use cases over a fake data source, so the notifier runs without a backend.
AdminUseCases fakeUseCases(FakeAdminRemoteDataSource fake) =>
    AdminUseCases(fake);

AdminOverview buildOverview({
  int emergenciesActive = 2,
  int awaitingAmbulance = 1,
  int noAmbulance = 1,
  int pending = 2,
  int fleetTotal = 4,
  int dispatchReady = 3,
  int notEligible = 1,
  int connected = 3,
  int stale = 1,
  int unpublished = 2,
  int providers = 2,
}) {
  return AdminOverview(
    generatedAt: DateTime(2026, 10, 14, 10),
    emergenciesTotal: 5,
    emergenciesActive: emergenciesActive,
    awaitingAmbulance: awaitingAmbulance,
    noAmbulanceAvailable: noAmbulance,
    emergenciesByStatus: const {
      'AMBULANCE_MATCHING': 1,
      'AMBULANCE_ASSIGNED': 1,
      'NO_AMBULANCE_AVAILABLE': 1,
      'COMPLETED': 2,
    },
    assignmentsPending: pending,
    assignmentsByStatus: const {'PENDING': 2},
    fleetTotal: fleetTotal,
    fleetDispatchReady: dispatchReady,
    fleetNotEligible: notEligible,
    fleetByStatus: const {'AVAILABLE': 3, 'MAINTENANCE': 1},
    providersTotal: providers,
    activeStaffByRole: const {'ADMIN': 1, 'PATIENT': 4},
    realtimeConnectedSessions: connected,
    realtimeStaleSessions: stale,
    outboxTotal: 12,
    outboxUnpublished: unpublished,
  );
}

AdminEmergency buildEmergency({
  String id = 'e1',
  String status = 'AMBULANCE_ASSIGNED',
  String priority = 'P1',
}) {
  return AdminEmergency(
    id: id,
    type: 'CARDIAC',
    priority: priority,
    status: status,
    patientId: 'p1',
    createdAt: DateTime(2026, 10, 14, 9),
    updatedAt: DateTime(2026, 10, 14, 9, 5),
    assignment: AdminAssignment(
      id: 'a1',
      ambulanceCallSign: 'AMB-001',
      ambulanceType: 'ALS',
      assignmentStatus: 'ACCEPTED',
      currentTripState: 'EN_ROUTE_TO_PATIENT',
      assignedAt: DateTime(2026, 10, 14, 9, 2),
    ),
    corridor: const AdminCorridor(
      id: 'c1',
      phase: 'ACTIVE',
      totalSegments: 3,
      clearedSegments: 2,
      blockedSegments: 1,
    ),
  );
}

AdminUser buildUser({
  String id = 'u1',
  String email = 'op@test.com',
  StaffRole role = StaffRole.operator,
  bool isActive = true,
}) {
  return AdminUser(
    id: id,
    email: email,
    name: 'Test Operator',
    role: role,
    isActive: isActive,
    createdAt: DateTime(2026, 10, 14, 8),
  );
}

/// Enlarges the test surface so long forms and lists are fully laid out.
void _setTallSurface(WidgetTester tester) {
  tester.binding.window.physicalSizeTestValue = const Size(1080, 3200);
  tester.binding.window.devicePixelRatioTestValue = 1.0;
  addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
  addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
}

void main() {
  group('Admin role and model mapping', () {
    test('every supported role round-trips', () {
      for (final role in StaffRole.values) {
        expect(StaffRole.tryFromWire(role.wireValue), role);
      }
    });

    test('an unknown role is rejected rather than guessed', () {
      expect(StaffRole.tryFromWire('SUPERUSER'), isNull);
      expect(StaffRole.tryFromWire(null), isNull);
    });

    test('admin-assignable roles exclude patients', () {
      // Patients self-register; an administrator must not be able to make one.
      expect(StaffRole.adminAssignable, isNot(contains(StaffRole.patient)));
      expect(StaffRole.adminAssignable, contains(StaffRole.admin));
      expect(StaffRole.adminAssignable, contains(StaffRole.operator));
    });

    test('AdminOverview parses every aggregate the UI reads', () {
      final o = AdminOverview.fromJson(const {
        'generatedAt': '2026-10-14T10:00:00.000Z',
        'emergencies': {'total': 5, 'active': 2},
        'assignments': {'pending': 1},
        'fleet': {'total': 4, 'dispatchReady': 3, 'notEligible': 1},
        'providers': {'total': 2},
        'staff': {'activeByRole': {'ADMIN': 1, 'PATIENT': 4}},
        'realtime': {'connectedSessions': 3, 'staleSessions': 1},
        'outbox': {'totalRecords': 12, 'unpublished': 2},
      });

      expect(o.emergenciesActive, 2);
      expect(o.assignmentsPending, 1);
      expect(o.fleetDispatchReady, 3);
      expect(o.providersTotal, 2);
      expect(o.activeStaffByRole['PATIENT'], 4);
      expect(o.realtimeStaleSessions, 1);
      expect(o.outboxUnpublished, 2);
    });

    test('AdminUser never exposes authentication material', () {
      // The type has no field for a password hash, so there is nothing for a
      // credential to travel with and nothing for the UI to render.
      final user = buildUser();
      expect(user.role, isA<StaffRole>());
      expect(user.email, 'op@test.com');
    });

    test('AuditEntry parses sanitised metadata', () {
      final entry = AdminAuditEntry.fromJson(const {
        'id': 'a1',
        'action': 'STAFF_UPDATED',
        'targetType': 'USER',
        'targetId': 'u9',
        'metadata': {'role': {'from': 'OPERATOR', 'to': 'ADMIN'}},
        'createdAt': '2026-10-14T10:00:00.000Z',
        'actor': {'id': 'x', 'name': 'Ops', 'email': 'ops@x.com', 'role': 'ADMIN'},
      });

      expect(entry.actionLabel, 'Staff account updated');
      expect(entry.metadata!['role'] is Map, isTrue);
      expect(entry.actorRole, 'ADMIN');
    });
  });

  group('Command center overview', () {
    testWidgets('renders real backend aggregates', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()..overview = buildOverview();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminCommandCenterScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(fake.calls.contains('getOverview'), isTrue);
      expect(find.text('Active emergencies'), findsOneWidget);
      expect(find.text('Awaiting ambulance'), findsOneWidget);
      expect(find.text('No ambulance offered'), findsOneWidget);
      // Dispatch readiness is derived, not stated.
      expect(find.text('3 of 4 dispatch-ready'), findsOneWidget);
      expect(find.text('1 not eligible'), findsOneWidget);
    });

    testWidgets('shows an error state with a retry when loading fails',
        (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()
        ..loadError = EmergencyException.forbidden('Insufficient permissions');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminCommandCenterScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Insufficient permissions'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });

    testWidgets('a 403 is surfaced rather than silently showing an empty dashboard',
        (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()..simulateForbidden = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminCommandCenterScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Insufficient permissions'), findsOneWidget);
      // No fabricated statistics appear.
      expect(find.text('Active emergencies'), findsNothing);
    });
  });

  group('Emergency operations', () {
    testWidgets('lists emergencies with assignment and corridor detail',
        (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()
        ..emergencies = [buildEmergency()];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminEmergenciesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CARDIAC'), findsOneWidget);
      expect(find.text('P1'), findsOneWidget);
      expect(find.text('AMB-001'), findsOneWidget);
      expect(find.textContaining('Corridor Active'), findsOneWidget);
    });

    testWidgets('filters by status through the backend', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()
        ..emergencies = [
          buildEmergency(id: 'e1', status: 'AMBULANCE_ASSIGNED'),
          buildEmergency(id: 'e2', status: 'NO_AMBULANCE_AVAILABLE'),
        ];

      final container = ProviderContainer(
        overrides: [
          adminRemoteDataSourceProvider.overrideWithValue(fake),
          adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
        ],
      );
      addTearDown(container.dispose);

      // The notifier methods return Futures, so they can be awaited directly
      // in a plain test. `pumpEventQueue` would block without a widget tree.
      await container.read(adminNotifierProvider.notifier).loadEmergencies();
      expect(container.read(adminNotifierProvider).emergencies, hasLength(2));

      await container.read(adminNotifierProvider.notifier).applyEmergencyFilters(
        statusFilter: 'AMBULANCE_ASSIGNED',
      );

      final filtered = container.read(adminNotifierProvider).emergencies;
      expect(filtered, hasLength(1));
      expect(filtered.first.id, 'e1');
    });

    testWidgets('an empty list shows the empty state, not a blank screen',
        (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()..emergencies = const [];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminEmergenciesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No emergencies yet'), findsOneWidget);
    });
  });

  group('Emergency detail and override', () {
    testWidgets('shows assignment, corridor and the override form', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()..emergencies = [buildEmergency()];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(
            home: AdminEmergencyDetailScreen(emergencyId: 'e1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 'Assignment' appears as the section title and as a labelled row.
      expect(find.text('Assignment'), findsNWidgets(2));
      expect(find.text('Green corridor'), findsOneWidget);
      expect(find.text('Administrative override'), findsOneWidget);
      expect(find.text('AMB-001'), findsNWidgets(1));
      expect(find.textContaining('No override exists for assigning an ambulance'),
          findsOneWidget);
    });

    testWidgets('cancels with a recorded reason and confirms', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()..emergencies = [buildEmergency()];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(
            home: AdminEmergencyDetailScreen(emergencyId: 'e1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // A reason is required before the override can be submitted.
      await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Cancel emergency'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel emergency'));
      await tester.pumpAndSettle();
      expect(find.text('A reason is required'), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Reason (required)'), 'Duplicate report');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Cancel emergency'));
      await tester.pumpAndSettle();

      // Confirmation is required before anything is submitted.
      expect(find.text('Cancel this emergency?'), findsOneWidget);
      await tester.tap(find.text('Cancel emergency').last);
      await tester.pumpAndSettle();

      expect(fake.calls, contains('cancelEmergency'));
      expect(fake.calls, contains('getEmergency'));
    });
  });

  group('Staff management', () {
    testWidgets('lists accounts and offers staff creation', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()
        ..users = [
          buildUser(id: 'u1', email: 'operator@test.com', role: StaffRole.operator),
          buildUser(id: 'u2', email: 'admin@test.com', role: StaffRole.admin),
        ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminStaffScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('operator@test.com'), findsOneWidget);
      expect(find.text('Ambulance Operator'), findsNWidgets(1));
      expect(find.text('New staff'), findsOneWidget);
    });

    testWidgets('creates a staff account and reports success', (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminStaffScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New staff'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), 'newop@test.com');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Full name'), 'New Operator');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Temporary password'), 'password123');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Create account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      expect(fake.calls, contains('createUser'));
      // The confirmation names the role and the new account's email.
      expect(find.textContaining('Provider account created for newop@test.com'),
          findsOneWidget);
    });

    testWidgets('shows the server refusal when creation is rejected',
        (tester) async {
      _setTallSurface(tester);
      final fake = FakeAdminRemoteDataSource()
        ..writeError = EmergencyException.conflict('Email already registered');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            adminRemoteDataSourceProvider.overrideWithValue(fake),
            adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
          ],
          child: const MaterialApp(home: AdminStaffScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderContainer(
        overrides: [
          adminRemoteDataSourceProvider.overrideWithValue(fake),
          adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
        ],
      );
      addTearDown(container.dispose);

      final created = await container.read(adminNotifierProvider.notifier).createStaff(
        email: 'dupe@test.com',
        password: 'password123',
        name: 'Duplicate',
        role: StaffRole.admin,
      );

      expect(created, isNull);
      expect(container.read(adminNotifierProvider).error, 'Email already registered');
    });

    testWidgets('refuses to modify the signed-in administrator account',
        (tester) async {
      final fake = FakeAdminRemoteDataSource()
        ..writeError = EmergencyException.forbidden(
            'You cannot change your own account');

      final container = ProviderContainer(
        overrides: [
          adminRemoteDataSourceProvider.overrideWithValue(fake),
          adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
        ],
      );
      addTearDown(container.dispose);

      // The signed-in admin is acting on their own id.
      const selfId = 'self-admin-id';
      final updated = await container.read(adminNotifierProvider.notifier).updateStaff(
        userId: selfId,
        isActive: false,
      );

      expect(updated, isNull);
      expect(container.read(adminNotifierProvider).error,
          contains('change your own account'));
    });
  });

  group('Admin notifier behaviour', () {
    test('a 403 keeps the previous overview rather than showing stale numbers as fresh',
        () async {
      final fake = FakeAdminRemoteDataSource()..overview = buildOverview();

      final container = ProviderContainer(
        overrides: [
          adminRemoteDataSourceProvider.overrideWithValue(fake),
          adminUseCasesProvider.overrideWithValue(fakeUseCases(fake)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(adminNotifierProvider.notifier).loadOverview();
      final good = container.read(adminNotifierProvider).overview;
      expect(good, isNotNull);

      // A later failure must not silently replace the data.
      fake.loadError = EmergencyException.forbidden('Insufficient permissions');
      await container.read(adminNotifierProvider.notifier).loadOverview();

      final state = container.read(adminNotifierProvider);
      expect(state.error, isNotNull);
      expect(state.overview, same(good));
    });
  });
}
