import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/data/auth/models/auth_models.dart';
import 'package:supermed/data/auth/datasources/auth_remote_data_source.dart';
import 'package:supermed/domain/auth/usecases/auth_usecases.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/auth/presentation/screens/login_screen.dart';
import 'package:supermed/features/auth/presentation/screens/register_screen.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Stand-in for the auth use cases so the register flow can be driven without
/// a backend. Records the requested credentials for assertions.
/// Scriptable stand-in for the register use case.
///
/// Records the payload it is handed, so a test can assert the exact keys that
/// reach the wire. The regression this suite guards against is `name` being
/// dropped between the form and the request object.
class FakeRegisterUseCase implements RegisterUseCase {
  String? requestedName;
  String? requestedEmail;
  String? requestedPassword;
  String? requestedPhone;

  /// Set to make registration fail.
  Object? errorToThrow;

  /// The role the fake "server" issues.
  String role = 'PATIENT';

  int callCount = 0;

  @override
  Future<LoginResponse> call(RegisterRequest request) async {
    callCount++;
    requestedName = request.name;
    requestedEmail = request.email;
    requestedPassword = request.password;
    requestedPhone = request.phone;

    if (errorToThrow != null) throw errorToThrow!;
    return fakeAuthResponse(request.email, role);
  }
}

/// Scriptable stand-in for the login use case.
class FakeLoginUseCase implements LoginUseCase {
  String? requestedEmail;
  String? requestedPassword;

  @override
  Future<LoginResponse> call(LoginRequest request) async {
    requestedEmail = request.email;
    requestedPassword = request.password;
    return fakeAuthResponse(request.email, 'PATIENT');
  }
}

/// Shared response builder for both fakes.
LoginResponse fakeAuthResponse(String email, String role) => LoginResponse(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      user: User(
        id: '1',
        email: email,
        name: 'Registered Patient',
        role: role,
      ),
    );

/// A failed registration, expressed with the app's real auth error type so the
/// notifier surfaces the server's own message rather than the generic fallback.
class FakeAuthException implements Exception {
  final String message;
  const FakeAuthException(this.message);
  @override
  String toString() => message;
}

AuthException _authFailure(String message) => AuthException.unknown(message);

/// Enlarges the test surface so long forms are fully laid out.
void _setTallSurface(WidgetTester tester) {
  tester.binding.window.physicalSizeTestValue = const Size(1080, 3200);
  tester.binding.window.devicePixelRatioTestValue = 1.0;
  addTearDown(tester.binding.window.clearPhysicalSizeTestValue);
  addTearDown(tester.binding.window.clearDevicePixelRatioTestValue);
}

void main() {
  group('RegisterRequest payload', () {
    test('sends name, email and password under the exact expected keys', () {
      final request = RegisterRequest(
        email: 'patient@example.com',
        password: 'strong-password-1',
        name: 'Test Patient',
      );

      final json = request.toJson();

      // The backend requires a top-level `name`; a missing or wrongly-named
      // field is the bug this test locks down.
      expect(json['name'], 'Test Patient');
      expect(json['email'], 'patient@example.com');
      expect(json['password'], 'strong-password-1');

      // Exactly the fields the endpoint accepts, and no extras that a strict
      // validator might reject.
      expect(json.keys.toSet(), {'name', 'email', 'password'});
    });

    test('includes phone only when supplied', () {
      final withPhone = RegisterRequest(
        email: 'a@example.com',
        password: 'password-1',
        name: 'A',
        phone: '+15551234567',
      ).toJson();
      expect(withPhone['phone'], '+15551234567');

      final withoutPhone = RegisterRequest(
        email: 'b@example.com',
        password: 'password-1',
        name: 'B',
      ).toJson();
      expect(withoutPhone.containsKey('phone'), isFalse);

      // A whitespace-only phone is treated as absent rather than sent blank.
      final blankPhone = RegisterRequest(
        email: 'c@example.com',
        password: 'password-1',
        name: 'C',
        phone: '   ',
      ).toJson();
      expect(blankPhone.containsKey('phone'), isFalse);
    });

    test('carries no role, so a client cannot escalate', () {
      // Public registration is PATIENT-only, and the role is the server's
      // decision. There is deliberately no field for it to travel in.
      final json = RegisterRequest(
        email: 'x@example.com',
        password: 'password-1',
        name: 'X',
      ).toJson();

      expect(json.containsKey('role'), isFalse);
      expect(json.containsKey('userId'), isFalse);
      expect(json.containsKey('providerId'), isFalse);
    });

    test('round-trips through fromJson', () {
      final original = RegisterRequest(
        email: 'rt@example.com',
        password: 'password-1',
        name: 'Round Trip',
        phone: '+15550000000',
      );

      final restored = RegisterRequest.fromJson(original.toJson());

      expect(restored.name, original.name);
      expect(restored.email, original.email);
      expect(restored.password, original.password);
      expect(restored.phone, original.phone);
    });
  });

  group('Login screen offers Register', () {
    testWidgets('shows a Register action beside the Sign In button',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
          GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
              loginUseCaseProvider.overrideWithValue(FakeLoginUseCase()),
            ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign In'), findsOneWidget);
      expect(
        find.text("Don't have an account? Register"),
        findsOneWidget,
      );
    });

    testWidgets('navigates to the Register screen', (tester) async {
      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
          GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
              loginUseCaseProvider.overrideWithValue(FakeLoginUseCase()),
            ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text("Don't have an account? Register"));
      await tester.pumpAndSettle();

      expect(find.byType(RegisterScreen), findsOneWidget);
      expect(find.text('Register'), findsOneWidget);
    });

    testWidgets('the Sign In button still authenticates', (tester) async {
      final useCases = FakeLoginUseCase();
      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
          GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
          GoRoute(
            path: '/patient',
            builder: (_, __) => const Scaffold(body: Center(child: Text('Patient home'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loginUseCaseProvider.overrideWithValue(useCases),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byType(TextFormField).first, 'patient@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'password123');
      await tester.tap(find.text('Sign In'));
      await tester.pumpAndSettle();

      expect(useCases.requestedEmail, 'patient@test.com');
      expect(find.text('Patient home'), findsOneWidget);
    });
  });

  group('Register screen validation', () {
    Future<void> pumpRegister(
      WidgetTester tester, {
      required RegisterUseCase useCase,
    }) async {
      // A tall surface keeps the whole form on screen so taps land.
      _setTallSurface(tester);
      final router = GoRouter(
        initialLocation: '/register',
        routes: [
          GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
          GoRoute(
            path: '/patient',
            builder: (_, __) =>
                const Scaffold(body: Center(child: Text('Patient home'))),
          ),
          GoRoute(
            path: '/login',
            builder: (_, __) => const Scaffold(body: Center(child: Text('Login'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [registerUseCaseProvider.overrideWithValue(useCase)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('requires a name', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      // Fill only email and password.
      await tester.enterText(
          find.byType(TextFormField).at(1), 'new@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter your name'), findsOneWidget);
    });

    testWidgets('rejects an invalid email format', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      await tester.enterText(
          find.byType(TextFormField).at(0), 'New Patient');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'not-an-email');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email'), findsOneWidget);
    });

    testWidgets('rejects a short password', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      await tester.enterText(
          find.byType(TextFormField).at(0), 'New Patient');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'new@test.com');
      await tester.enterText(find.byType(TextFormField).at(2), '123');
      await tester.enterText(find.byType(TextFormField).at(3), '123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(
        find.text('Password must be at least 6 characters'),
        findsOneWidget,
      );
    });

    testWidgets('requires the passwords to match', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      await tester.enterText(
          find.byType(TextFormField).at(0), 'New Patient');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'new@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'different456');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(find.text('Passwords do not match'), findsOneWidget);
    });

    testWidgets('submits and routes the new patient to their home screen',
        (tester) async {
      final useCases = FakeRegisterUseCase();
      await pumpRegister(tester, useCase: useCases);

      await tester.enterText(
          find.byType(TextFormField).at(0), 'New Patient');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'new@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(useCases.requestedEmail, 'new@test.com');
      expect(useCases.requestedPassword, 'password123');
      expect(find.text('Patient home'), findsOneWidget);
    });

    testWidgets('offers a route back to Sign In', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      expect(
        find.text('Already have an account? Sign In'),
        findsOneWidget,
      );

      await tester.tap(find.text('Already have an account? Sign In'));
      await tester.pumpAndSettle();

      expect(find.text('Login'), findsOneWidget);
    });

    testWidgets('shows a server-provided registration error', (tester) async {
      final useCases = FakeRegisterUseCase()
        ..errorToThrow = _authFailure('Email already registered');

      await pumpRegister(tester, useCase: useCases);

      await tester.enterText(
          find.byType(TextFormField).at(0), 'Duplicate Patient');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'dupe@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(find.text('Email already registered'), findsOneWidget);
      // The failed registration stays on the register screen.
      expect(find.byType(RegisterScreen), findsOneWidget);
    });

    testWidgets('passes the entered name through to the request',
        (tester) async {
      // The original defect: the screen read the name field but the request
      // object had nowhere to put it, so the backend saw no `name` and rejected
      // the registration. This asserts the end-to-end wiring, not just the type.
      final useCase = FakeRegisterUseCase();

      await pumpRegister(tester, useCase: useCase);

      await tester.enterText(
          find.byType(TextFormField).at(0), 'Dr. Asha Rao');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'asha@example.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Register'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      // The name the operator typed, not a fallback or an empty string.
      expect(useCase.requestedName, 'Dr. Asha Rao');
      expect(useCase.requestedEmail, 'asha@example.com');
      expect(useCase.requestedPassword, 'password123');
      expect(useCase.callCount, 1);
    });

    testWidgets('does not offer any staff role selector', (tester) async {
      await pumpRegister(tester, useCase: FakeRegisterUseCase());

      // A public registration form must never expose privileged roles.
      expect(find.text('AMBULANCE_PROVIDER'), findsNothing);
      expect(find.text('AMBULANCE_OPERATOR'), findsNothing);
      expect(find.text('TRAFFIC_POLICE'), findsNothing);
      expect(find.text('ADMIN'), findsNothing);
      expect(find.byType(DropdownButtonFormField), findsNothing);
    });
  });

  group('Provider role routing', () {
    testWidgets('an AMBULANCE_PROVIDER registration routes to the fleet screen',
        (tester) async {
      final useCases = FakeRegisterUseCase()..role = 'AMBULANCE_PROVIDER';
      _setTallSurface(tester);
      final router = GoRouter(
        initialLocation: '/register',
        routes: [
          GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
          GoRoute(
            path: '/provider',
            builder: (_, __) =>
                const Scaffold(body: Center(child: Text('My Fleet'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [registerUseCaseProvider.overrideWithValue(useCases)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
          find.byType(TextFormField).at(0), 'Provider Account');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'provider@test.com');
      await tester.enterText(
          find.byType(TextFormField).at(2), 'password123');
      await tester.enterText(
          find.byType(TextFormField).at(3), 'password123');
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();

      expect(find.text('My Fleet'), findsOneWidget);
    });
  });
}


