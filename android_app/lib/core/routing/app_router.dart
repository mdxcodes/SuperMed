import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/auth/presentation/screens/login_screen.dart';
import 'package:supermed/features/auth/presentation/screens/register_screen.dart';
import 'package:supermed/features/patient/presentation/screens/patient_home_screen.dart';
import 'package:supermed/features/patient/presentation/screens/emergency_type_screen.dart';
import 'package:supermed/features/patient/presentation/screens/condition_screen.dart';
import 'package:supermed/features/patient/presentation/screens/location_screen.dart';
import 'package:supermed/features/patient/presentation/screens/review_screen.dart';
import 'package:supermed/features/patient/presentation/screens/matching_screen.dart';
import 'package:supermed/features/patient/presentation/screens/assignment_screen.dart';
import 'package:supermed/features/operator/presentation/screens/operator_home_screen.dart';
import 'package:supermed/features/operator/presentation/screens/assignment_inbox_screen.dart';
import 'package:supermed/features/operator/presentation/screens/assignment_detail_screen.dart';
import 'package:supermed/features/operator/presentation/screens/trip_screen.dart';
import 'package:supermed/features/traffic_police/presentation/screens/traffic_police_home_screen.dart';
import 'package:supermed/features/traffic_police/presentation/screens/traffic_operations_screen.dart';
import 'package:supermed/features/traffic_police/presentation/screens/junction_detail_screen.dart';
import 'package:supermed/features/provider/presentation/screens/provider_fleet_screen.dart';
import 'package:supermed/features/provider/presentation/screens/provider_ambulance_detail_screen.dart';
import 'package:supermed/features/provider/presentation/screens/provider_ambulance_form_screen.dart';
import 'package:supermed/features/provider/presentation/screens/provider_inspection_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_command_center_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_emergencies_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_emergency_detail_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_fleet_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_staff_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_audit_log_screen.dart';
import 'package:supermed/features/admin/presentation/screens/admin_map_screen.dart';

class AppRouter {
  static final _rootNavigatorKey = GlobalKey<NavigatorState>();

  static GoRouter createRouter(WidgetRef ref) {
    return GoRouter(
      navigatorKey: _rootNavigatorKey,
      initialLocation: '/login',
      debugLogDiagnostics: true,
      redirect: (context, state) {
        final authState = ref.read(authNotifierProvider);
        final isLoggedIn = authState.isAuthenticated;
        final userRole = authState.role;
        final location = state.matchedLocation;

        // Public routes.
        if (location == '/login' || location == '/register') {
          if (isLoggedIn) {
            return _getHomeRoute(userRole);
          }
          return null;
        }

        if (!isLoggedIn) {
          return '/login';
        }

        // Each role is confined to its own section. A provider cannot reach
        // patient, operator or traffic screens and vice versa.
        if (location.startsWith('/patient') && userRole != 'PATIENT') {
          return _getHomeRoute(userRole);
        }
        if (location.startsWith('/operator') && userRole != 'AMBULANCE_OPERATOR') {
          return _getHomeRoute(userRole);
        }
        if (location.startsWith('/traffic') && userRole != 'TRAFFIC_POLICE') {
          return _getHomeRoute(userRole);
        }
        if (location.startsWith('/provider') && userRole != 'AMBULANCE_PROVIDER' && userRole != 'ADMIN') {
          return _getHomeRoute(userRole);
        }
        if (location.startsWith('/admin') && userRole != 'ADMIN') {
          return _getHomeRoute(userRole);
        }

        // An administrator lands in the command center. Non-admin roles are
        // kept out by the same guard above.
        if (location == '/unauthorized') {
          if (userRole == 'ADMIN') return '/admin';
          return null;
        }

        return null;
      },
      routes: [
        GoRoute(
          path: '/login',
          name: 'login',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/register',
          name: 'register',
          builder: (context, state) => const RegisterScreen(),
        ),
        // Patient routes - dedicated dashboard with own scaffold
        GoRoute(
          path: '/patient',
          name: 'patient-home',
          builder: (context, state) => const PatientHomeScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/type',
          name: 'patient-emergency-type',
          builder: (context, state) => const EmergencyTypeScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/condition',
          name: 'patient-emergency-condition',
          builder: (context, state) => const ConditionScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/location',
          name: 'patient-emergency-location',
          builder: (context, state) => const LocationScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/review',
          name: 'patient-emergency-review',
          builder: (context, state) => const ReviewScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/matching',
          name: 'patient-emergency-matching',
          builder: (context, state) => const MatchingScreen(),
        ),
        GoRoute(
          path: '/patient/emergency/assignment',
          name: 'patient-emergency-assignment',
          builder: (context, state) => const AssignmentScreen(),
        ),
        // Operator routes - dedicated dashboard with own scaffold
        GoRoute(
          path: '/operator',
          name: 'operator-home',
          builder: (context, state) => const OperatorHomeScreen(),
        ),
        GoRoute(
          path: '/operator/assignments',
          name: 'operator-assignments',
          builder: (context, state) => const OperatorAssignmentInboxScreen(),
        ),
        GoRoute(
          path: '/operator/assignment/:assignmentId',
          name: 'operator-assignment-detail',
          builder: (context, state) => OperatorAssignmentDetailScreen(
            assignmentId: state.pathParameters['assignmentId']!,
          ),
        ),
        GoRoute(
          path: '/operator/trip/:assignmentId',
          name: 'operator-trip',
          builder: (context, state) => OperatorTripScreen(
            assignmentId: state.pathParameters['assignmentId']!,
          ),
        ),
        // Traffic Police routes - dedicated dashboard with own scaffold
        GoRoute(
          path: '/traffic',
          name: 'traffic-home',
          builder: (context, state) => const TrafficPoliceHomeScreen(),
        ),
        GoRoute(
          path: '/traffic/operations',
          name: 'traffic-operations',
          builder: (context, state) => const TrafficOperationsScreen(),
        ),
        GoRoute(
          path: '/traffic/junction/:id',
          name: 'traffic-junction',
          builder: (context, state) => TrafficJunctionDetailScreen(
            taskId: state.pathParameters['id']!,
          ),
        ),
        // Provider fleet management - dedicated dashboard with own scaffold
        GoRoute(
          path: '/provider',
          name: 'provider-fleet',
          builder: (context, state) => const ProviderFleetScreen(),
        ),
        GoRoute(
          path: '/provider/ambulance/new',
          name: 'provider-ambulance-new',
          builder: (context, state) => const ProviderAmbulanceFormScreen(),
        ),
        GoRoute(
          path: '/provider/ambulance/:id',
          name: 'provider-ambulance-detail',
          builder: (context, state) => ProviderAmbulanceDetailScreen(
            ambulanceId: state.pathParameters['id']!,
          ),
        ),
        GoRoute(
          path: '/provider/ambulance/:id/edit',
          name: 'provider-ambulance-edit',
          builder: (context, state) => ProviderAmbulanceFormScreen(
            ambulanceId: state.pathParameters['id']!,
          ),
        ),
        GoRoute(
          path: '/provider/ambulance/:id/inspect',
          name: 'provider-ambulance-inspect',
          builder: (context, state) => ProviderInspectionScreen(
            ambulanceId: state.pathParameters['id']!,
          ),
        ),
        // Admin Command Center - dedicated dashboard with own scaffold
        GoRoute(
          path: '/admin',
          name: 'admin-command-center',
          builder: (context, state) => const AdminCommandCenterScreen(),
        ),
        GoRoute(
          path: '/admin/emergencies',
          name: 'admin-emergencies',
          builder: (context, state) => const AdminEmergenciesScreen(),
        ),
        GoRoute(
          path: '/admin/emergencies/:id',
          name: 'admin-emergency-detail',
          builder: (context, state) => AdminEmergencyDetailScreen(
            emergencyId: state.pathParameters['id']!,
          ),
        ),
        GoRoute(
          path: '/admin/fleet',
          name: 'admin-fleet',
          builder: (context, state) => const AdminFleetScreen(),
        ),
        GoRoute(
          path: '/admin/staff',
          name: 'admin-staff',
          builder: (context, state) => const AdminStaffScreen(),
        ),
        GoRoute(
          path: '/admin/audit-log',
          name: 'admin-audit-log',
          builder: (context, state) => const AdminAuditLogScreen(),
        ),
        GoRoute(
          path: '/admin/map',
          name: 'admin-map',
          builder: (context, state) => const AdminMapScreen(),
        ),
        GoRoute(
          path: '/unauthorized',
          name: 'unauthorized',
          builder: (context, state) => const UnauthorizedScreen(),
        ),
      ],
    );
  }

  static String _getHomeRoute(String? role) {
    switch (role) {
      case 'PATIENT':
        return '/patient';
      case 'AMBULANCE_OPERATOR':
        return '/operator';
      case 'TRAFFIC_POLICE':
        return '/traffic';
      case 'AMBULANCE_PROVIDER':
        return '/provider';
      case 'ADMIN':
        return '/admin';
      default:
        return '/login';
    }
  }
}

class UnauthorizedScreen extends StatelessWidget {
  const UnauthorizedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Access Denied')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.block, size: 80, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 16),
              Text(
                'Management Interface',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'This mobile application is for Patients, Ambulance Operators, and Traffic Police only.\n\nAdmin Command Center management is provided separately.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.grey[600]),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go('/login'),
                child: const Text('Go to Login'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}