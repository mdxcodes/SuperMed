import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/map/map_config.dart';
import 'package:supermed/core/routing/app_router.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load saved API host from SharedPreferences before initializing
  final prefs = await SharedPreferences.getInstance();
  final savedApiHost = prefs.getString('saved_api_host');
  final savedWsHost = prefs.getString('saved_ws_host');

  // Read dart-define values (override saved preferences)
  const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://supermed-z4qn.onrender.com/api/v1',
  );

  const String wsBaseUrl = String.fromEnvironment(
    'WS_BASE_URL',
    defaultValue: 'wss://supermed-z4qn.onrender.com/realtime',
  );

  const String mapStyleUrl = String.fromEnvironment(
    'MAP_STYLE_URL',
    defaultValue: MapConfig.defaultStyleUrl,
  );

  const bool demoMode = bool.fromEnvironment('DEMO_MODE');

  // Determine effective host
  String effectiveApiHost;
  String effectiveWsHost;

  // Check if API_BASE_URL was explicitly provided via dart-define
  final isDefaultApi = const bool.fromEnvironment('API_BASE_URL') == 'https://supermed-z4qn.onrender.com/api/v1';

  if (apiBaseUrl == 'https://supermed-z4qn.onrender.com/api/v1') {
    // Using emulator default - check saved preferences
    effectiveApiHost = (savedApiHost != null && savedApiHost.isNotEmpty && savedApiHost != '127.0.0.1' && savedApiHost != '10.0.2.2' && savedApiHost != 'localhost') ? savedApiHost : 'supermed-z4qn.onrender.com';
    effectiveWsHost = savedWsHost ?? effectiveApiHost;
  } else {
    // dart-define was explicitly provided - extract host from it
    final uri = Uri.parse(apiBaseUrl);
    effectiveApiHost = uri.host;
    effectiveWsHost = savedWsHost ?? uri.host;
  }

  // Initialize AppConfig with the effective host (wrapped in try/catch so a
  // missing SharedPreferences key or unexpected value never prevents runApp())
  try {
    AppConfig.initialize(
      apiBaseUrl: 'http://$effectiveApiHost:8080',
      wsBaseUrl: 'ws://$effectiveWsHost:8080/ws',
      mapStyleUrl: mapStyleUrl,
      demoMode: demoMode,
      savedApiHost: savedApiHost,
      savedWsHost: savedWsHost,
    );
  } catch (_) {
    // If initialization fails, use absolute fallback so runApp() still renders
    AppConfig.initialize(
      apiBaseUrl: 'https://supermed-z4qn.onrender.com/api/v1',
      wsBaseUrl: 'wss://supermed-z4qn.onrender.com/realtime',
      mapStyleUrl: MapConfig.defaultStyleUrl,
      demoMode: false,
      savedApiHost: null,
      savedWsHost: null,
    );
  }

  runApp(const ProviderScope(child: AmbulanceEmergencyResponderApp()));
}

class AmbulanceEmergencyResponderApp extends ConsumerStatefulWidget {
  const AmbulanceEmergencyResponderApp({super.key});

  @override
  ConsumerState<AmbulanceEmergencyResponderApp> createState() =>
      _AmbulanceEmergencyResponderAppState();
}

class _AmbulanceEmergencyResponderAppState
    extends ConsumerState<AmbulanceEmergencyResponderApp> {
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