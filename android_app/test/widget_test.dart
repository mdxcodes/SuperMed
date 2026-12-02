// This is a basic Flutter widget test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/routing/app_router.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';
import 'package:supermed/domain/auth/repositories/auth_repository.dart';
import 'package:supermed/data/auth/models/auth_models.dart';

class MockAuthRepository implements AuthRepositoryInterface {
  @override
  Future<LoginResponse> login(LoginRequest request) async {
    await Future.delayed(const Duration(milliseconds: 100));
    return LoginResponse(
      accessToken: 'test-token',
      refreshToken: 'test-refresh',
      user: User(
        id: '1',
        email: request.email,
        name: 'Test User',
        role: 'PATIENT',
      ),
    );
  }

  @override
  Future<LoginResponse> register(RegisterRequest request) async {
    await Future.delayed(const Duration(milliseconds: 100));
    return LoginResponse(
      accessToken: 'test-token',
      refreshToken: 'test-refresh',
      user: User(
        id: '1',
        email: request.email,
        name: 'Test User',
        role: 'PATIENT',
      ),
    );
  }

  @override
  Future<void> logout() async {}

  @override
  Future<User?> getCurrentUser() async => null;

  @override
  Future<bool> refreshSession() async => false;

  @override
  Future<String?> getStoredRole() async => null;

  @override
  Future<String?> getStoredUserId() async => null;

  @override
  Future<String?> getStoredUserName() async => null;

  @override
  Future<String?> getStoredUserEmail() async => null;

  @override
  Future<bool> hasValidSession() async => false;

  @override
  Future<String?> getStoredAccessToken() async => 'test-stored-token';
}

class TestAmbulanceApp extends ConsumerStatefulWidget {
  const TestAmbulanceApp({super.key});

  @override
  ConsumerState<TestAmbulanceApp> createState() => _TestAmbulanceAppState();
}

class _TestAmbulanceAppState extends ConsumerState<TestAmbulanceApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = AppRouter.createRouter(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeAuth();
    });
  }

  Future<void> _initializeAuth() async {
    if (mounted) {
      await ref.read(authNotifierProvider.notifier).initialize();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.getPatientTheme(),
      routerConfig: _router,
    );
  }
}

Widget createTestApp({List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => MockAuthRepository()),
      ...overrides,
    ],
    child: const TestAmbulanceApp(),
  );
}

void main() {
  testWidgets('App loads login screen', (WidgetTester tester) async {
    await tester.pumpWidget(createTestApp());
    await tester.pumpAndSettle();

    // Verify that the login screen loads
    expect(find.text('Ambulance Emergency Responder'), findsOneWidget);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
}