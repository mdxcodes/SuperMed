// Regression tests for the broken-navigation fix.
//
// Previously the operator and traffic-police home screens called
// `Navigator.of(context).pushNamed('/...')`, which is the *MaterialApp*
// named-routes API. This app uses `MaterialApp.router` with go_router, so
// `pushNamed` has no matching `routes:` table and throws
// "Could not find a router for the route named …" at runtime — i.e. the
// buttons were dead. The fix converts every call site to `context.push(...)`
// / `context.go(...)` with the exact route paths registered in `AppRouter`.
//
// These tests guard against that regression two ways:
//  1. A source-level check that no `pushNamed` call survives in the operational
//     screens and that each fixed call targets the correct go_router path.
//  2. A runtime widget test that taps the Traffic Police "View My Tasks" button
//     inside a real go_router and asserts the route actually changes.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/data/auth/models/auth_models.dart';
import 'package:supermed/domain/auth/repositories/auth_repository.dart';
import 'package:supermed/domain/auth/usecases/auth_usecases.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';
import 'package:supermed/features/traffic_police/presentation/screens/traffic_police_home_screen.dart';

const String _lib = 'lib/features';

String _read(String rel) => File(rel).readAsStringSync();

/// A no-op auth repository so the AuthNotifier can be constructed in tests.
class _Repo implements AuthRepositoryInterface {
  @override
  Future<LoginResponse> login(covariant LoginRequest _) async =>
      throw UnimplementedError();
  @override
  Future<LoginResponse> register(covariant RegisterRequest _) async =>
      throw UnimplementedError();
  @override
  Future<void> logout() async {}
  @override
  Future<User?> getCurrentUser() async => null;
  @override
  Future<bool> refreshSession() async => false;
  @override
  Future<String?> getStoredRole() async => 'TRAFFIC_POLICE';
  @override
  Future<String?> getStoredUserId() async => 'u-1';
  @override
  Future<String?> getStoredUserName() async => 'Demo Police';
  @override
  Future<String?> getStoredUserEmail() async => 'demo.police@example.com';
  @override
  Future<String?> getStoredAccessToken() async => 'demo-token';
  @override
  Future<bool> hasValidSession() async => true;
}

/// AuthNotifier that starts in an already-authenticated state, so screens that
/// watch `authNotifierProvider` render their operational bodies without going
/// through a login flow.
class _PresetAuthNotifier extends AuthNotifier {
  _PresetAuthNotifier(String role, User user)
    : super(
        LoginUseCase(_Repo()),
        RegisterUseCase(_Repo()),
        LogoutUseCase(_Repo()),
        GetCurrentUserUseCase(_Repo()),
        RefreshSessionUseCase(_Repo()),
        GetStoredRoleUseCase(_Repo()),
        GetStoredUserUseCase(_Repo()),
        HasValidSessionUseCase(_Repo()),
        GetStoredAccessTokenUseCase(_Repo()),
      ) {
    state = AuthState(
      user: user,
      role: role,
      isAuthenticated: true,
      isLoading: false,
    );
  }
}

final class _TargetPage extends StatelessWidget {
  final String label;
  const _TargetPage(this.label);
  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(label)));
}

void main() {
  group('navigation source guard', () {
    test('no operational screen uses the dead pushNamed API', () {
      final files = [
        '$_lib/operator/presentation/screens/operator_home_screen.dart',
        '$_lib/operator/presentation/screens/assignment_detail_screen.dart',
        '$_lib/operator/presentation/screens/assignment_inbox_screen.dart',
        '$_lib/traffic_police/presentation/screens/traffic_police_home_screen.dart',
        '$_lib/traffic_police/presentation/screens/traffic_operations_screen.dart',
      ];
      for (final f in files) {
        final src = _read(f);
        expect(
          src,
          isNot(contains('pushNamed')),
          reason: '$f still uses pushNamed',
        );
        expect(
          src,
          isNot(contains('pushNamedAndRemoveUntil')),
          reason: '$f still uses pushNamedAndRemoveUntil',
        );
      }
    });

    test('each fixed button targets a route registered in AppRouter', () {
      // operator home
      final opHome = _read(
        '$_lib/operator/presentation/screens/operator_home_screen.dart',
      );
      expect(opHome, contains("context.push('/operator/assignments')"));
      expect(
        opHome,
        contains("context.push('/operator/assignment/\${assignment.id}')"),
      );
      expect(
        opHome,
        contains("context.push('/operator/trip/\${assignment.id}')"),
      );

      // assignment inbox
      final inbox = _read(
        '$_lib/operator/presentation/screens/assignment_inbox_screen.dart',
      );
      expect(
        inbox,
        contains("context.push('/operator/assignment/\${assignment.id}')"),
      );
      expect(
        inbox,
        contains("context.push('/operator/trip/\${assignment.id}')"),
      );

      // assignment detail (accept clears the stack -> context.go, others push)
      final detail = _read(
        '$_lib/operator/presentation/screens/assignment_detail_screen.dart',
      );
      expect(detail, contains("context.go('/operator/trip/\$assignmentId')"));
      expect(detail, contains("context.push('/operator/trip/\$assignmentId')"));

      // traffic police home
      final tpHome = _read(
        '$_lib/traffic_police/presentation/screens/traffic_police_home_screen.dart',
      );
      expect(tpHome, contains("context.push('/traffic/operations')"));

      // traffic operations -> junction detail
      final ops = _read(
        '$_lib/traffic_police/presentation/screens/traffic_operations_screen.dart',
      );
      expect(ops, contains("context.push('/traffic/junction/\${task.id}')"));
    });
  });

  group('runtime navigation', () {
    testWidgets(
      'Traffic Police "View My Tasks" button navigates to /traffic/operations',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/traffic',
          routes: [
            GoRoute(
              path: '/traffic',
              builder: (_, __) => const TrafficPoliceHomeScreen(),
            ),
            GoRoute(
              path: '/traffic/operations',
              builder: (_, __) =>
                  const _TargetPage('TRAFFIC OPERATIONS TARGET'),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authNotifierProvider.overrideWith(
                (ref) => _PresetAuthNotifier(
                  'TRAFFIC_POLICE',
                  User(
                    id: 'u-1',
                    email: 'demo.police@example.com',
                    name: 'Demo Police',
                    role: 'TRAFFIC_POLICE',
                    isActive: true,
                  ),
                ),
              ),
            ],
            child: MaterialApp.router(
              theme: AppTheme.getPatientTheme(),
              routerConfig: router,
            ),
          ),
        );
        // pump (not pumpAndSettle): the screen's deferred post-frame init
        // starts a network load that shows an indeterminate
        // CircularProgressIndicator in the fake-async test env — pumpAndSettle
        // would time out waiting for it to finish.
        await tester.pump();

        // The action lives on an IconButton tooltip, so find it by tooltip.
        final viewTasksButton = find.byTooltip('View My Tasks');
        expect(viewTasksButton, findsOneWidget);

        await tester.ensureVisible(viewTasksButton);
        await tester.tap(viewTasksButton);
        // Advance past the go_router page-transition animation.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        // The pushed target covers the home route (offstage in the Overlay),
        // so the default finder no longer sees the home screen.
        expect(find.text('TRAFFIC OPERATIONS TARGET'), findsOneWidget);
        expect(find.byType(TrafficPoliceHomeScreen), findsNothing);
        expect(router.state.matchedLocation, '/traffic/operations');
      },
    );
  });
}
