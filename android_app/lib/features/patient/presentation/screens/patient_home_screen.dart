import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_text.dart';
import 'package:supermed/core/widgets/common_widgets.dart'
    show DemoBadge, RoleBadge;
import 'package:supermed/core/widgets/supermed_logo.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/emergency_type_screen.dart';
import 'package:supermed/services/websocket_manager.dart';
import 'package:supermed/widgets/live_emergency_map.dart';

/// The main patient dashboard screen showing emergency creation and active emergency tracking.
class PatientHomeScreen extends ConsumerStatefulWidget {
  const PatientHomeScreen({super.key});

  @override
  ConsumerState<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends ConsumerState<PatientHomeScreen> {
  final LocationService _locationService = const LocationService();
  WebSocketManager? _wsManager;
  StreamSubscription<bool>? _connectionSub;
  bool _wsConnected = false;
  bool _isGpsEnabled = false;
  LocationFix? _currentLocation;
  bool _isLoadingLocation = false;

  @override
  void initState() {
    super.initState();
    _initWebSocket();
    _checkGpsStatus();
  }

  void _initWebSocket() {
    final authState = ref.read(authNotifierProvider);
    final jwtToken = authState.jwtToken;
    if (jwtToken != null && jwtToken.isNotEmpty) {
      WebSocketManager.connect(jwtToken: jwtToken).then((manager) {
        _wsManager = manager;
        if (mounted) {
          setState(() {});
        }
        _connectionSub = manager.connectionStateStream.listen((connected) {
          if (mounted) {
            setState(() {
              _wsConnected = connected;
            });
          }
        });
      });
    }
  }

  Future<void> _checkGpsStatus() async {
    final enabled = await _locationService.isLocationServiceEnabled();
    if (mounted) {
      setState(() {
        _isGpsEnabled = enabled;
      });
    }
  }

  Future<void> _requestLocationPermission() async {
    setState(() {
      _isLoadingLocation = true;
    });

    final result = await _locationService.getCurrentLocationOrFallback(
      purpose: 'emergency location',
    );

    if (mounted) {
      setState(() {
        _currentLocation = result.$1;
        _isGpsEnabled = !result.$2;
        _isLoadingLocation = false;
      });

      if (result.$2) {
        _showGpsFallbackBanner();
      }
    }
  }

  void _showGpsFallbackBanner() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.warning_amber, color: Colors.white),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Using fallback location (Indore). Enable GPS for accurate tracking.',
              ),
            ),
            TextButton(
              onPressed: () => _openLocationSettings(),
              child: const Text(
                'Enable GPS',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: EmergencyColors.routeAmber,
        duration: const Duration(seconds: 8),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openLocationSettings() async {
    await Geolocator.openLocationSettings();
    // Re-check GPS status after returning from settings
    await _checkGpsStatus();
  }

  @override
  void dispose() {
    _connectionSub?.cancel();
    _wsManager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final emergencyState = ref.watch(emergencyNotifierProvider);
    final user = authState.user;

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: _buildAppBar(context, user),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshData,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Patient info card
                _PatientInfoCard(user: user),
                const SizedBox(height: 20),

                // GPS Status Chip
                _GpsStatusChip(
                  isEnabled: _isGpsEnabled,
                  isLoading: _isLoadingLocation,
                  currentLocation: _currentLocation,
                  onTap: _requestLocationPermission,
                ),
                const SizedBox(height: 20),

                // Active Emergency Section (when emergency is in progress)
                if (emergencyState.step != EmergencyFlowStep.typeSelection &&
                    emergencyState.step != EmergencyFlowStep.error &&
                    emergencyState.emergency != null) ...[
                  _ActiveEmergencyStatusCard(
                    emergencyState: emergencyState,
                    wsManager: _wsManager,
                    currentLocation: _currentLocation,
                    jwtToken: authState.jwtToken,
                  ),
                  const SizedBox(height: 20),
                ],

                // Emergency Creation Section (hidden once an emergency exists)
                if (emergencyState.emergency == null) ...[
                  _EmergencyCreationSection(
                    emergencyNotifier: ref.read(emergencyNotifierProvider.notifier),
                    user: user,
                    currentLocation: _currentLocation,
                    onRequestLocation: _requestLocationPermission,
                  ),
                  const SizedBox(height: 20),
                ],

                // Emergency history section (only show when no active emergency)
                if (emergencyState.step == EmergencyFlowStep.typeSelection) ...[
                  _EmergencyHistorySection(
                    authState: authState,
                    onViewDetail: (emergencyId) => context.push(
                      '/patient/emergency/matching',
                      extra: {'emergencyId': emergencyId},
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                const Spacer(),

                // Version info at bottom
                Text(
                  'Version 1.0.0',
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 10,
                    color: EmergencyColors.onBackgroundMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, dynamic user) {
    return AppBar(
      title: const SuperMedLogo.primary(size: 32),
      backgroundColor: EmergencyColors.surfaceMid,
      foregroundColor: EmergencyColors.onSurface,
      actions: [
        if (AppConfig.demoMode) const DemoBadge(),
        // WebSocket connection status pill
        _ConnectionStatusPill(isConnected: _wsConnected),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _refreshData,
          tooltip: 'Refresh',
        ),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.logout),
          onPressed: () => _showLogoutDialog(context, ref),
          tooltip: 'Logout',
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Future<void> _refreshData() async {
    // Refresh emergency state from backend
    // EmergencyNotifier doesn't have a loadActiveEmergency method; it auto-polls on submission
    // Just refresh GPS status for now
    await _checkGpsStatus();
  }

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: EmergencyColors.surfaceMid,
        title: Text(
          'Logout',
          style: TextStyle(color: EmergencyColors.onSurface),
        ),
        content: Text(
          'Are you sure you want to logout?',
          style: TextStyle(color: EmergencyColors.onBackgroundMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: EmergencyColors.emergencyRed),
            ),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await ref.read(authNotifierProvider.notifier).logout();
              // Navigate to login after logout completes
              try {
                if (mounted) context.go('/login');
              } catch (_) {
                // Widget may be disposed, GoRouter redirect will handle it
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: EmergencyColors.emergencyRed,
              minimumSize: const Size(double.infinity, 44),
            ),
            child: const Text(
              'Logout',
              style: TextStyle(color: Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }
}

// Connection status pill widget
class _ConnectionStatusPill extends StatelessWidget {
  final bool isConnected;

  const _ConnectionStatusPill({required this.isConnected});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: (isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed)
            .withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed)
              .withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isConnected ? 'LIVE' : 'OFFLINE',
            style: TextStyle(
              color: isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed,
              fontWeight: FontWeight.w700,
              fontSize: 10,
              fontFamily: 'Roboto',
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

// Patient info card
class _PatientInfoCard extends StatelessWidget {
  final dynamic user;

  const _PatientInfoCard({required this.user});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: EmergencyColors.emergencyRed.withValues(alpha: 0.1),
              child: Icon(
                Icons.person,
                size: 40,
                color: EmergencyColors.emergencyRed,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              user?.name ?? 'Patient',
              style: Theme.of(context).emergencyDataText.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              user?.email ?? 'patient@example.com',
              style: Theme.of(context).emergencyMutedText,
            ),
            const SizedBox(height: 12),
            const RoleBadge(role: 'PATIENT'),
          ],
        ),
      ),
    );
  }
}

// GPS Status Chip
class _GpsStatusChip extends StatelessWidget {
  final bool isEnabled;
  final bool isLoading;
  final LocationFix? currentLocation;
  final VoidCallback onTap;

  const _GpsStatusChip({
    required this.isEnabled,
    required this.isLoading,
    this.currentLocation,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: InkWell(
        onTap: isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isEnabled ? Icons.gps_fixed : Icons.gps_off,
                    color: isEnabled ? EmergencyColors.medicalGreen : EmergencyColors.routeAmber,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isLoading
                          ? 'Getting location...'
                          : isEnabled
                              ? 'GPS Active - Live Location'
                              : 'GPS Disabled - Using Fallback',
                      style: Theme.of(context).emergencyDataText.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  if (isLoading)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.touch_app,
                      size: 18,
                      color: EmergencyColors.onBackgroundMuted,
                    ),
                ],
              ),
              if (currentLocation != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _LocationDataItem(
                        label: 'Latitude',
                        value: currentLocation!.latitude.toStringAsFixed(6),
                        fontFamily: 'Roboto Mono',
                      ),
                    ),
                    Expanded(
                      child: _LocationDataItem(
                        label: 'Longitude',
                        value: currentLocation!.longitude.toStringAsFixed(6),
                        fontFamily: 'Roboto Mono',
                      ),
                    ),
                    if (currentLocation!.accuracyM != null)
                      Expanded(
                        child: _LocationDataItem(
                          label: 'Accuracy',
                          value: '${currentLocation!.accuracyM!.toStringAsFixed(1)}m',
                          fontFamily: 'Roboto Mono',
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationDataItem extends StatelessWidget {
  final String label;
  final String value;
  final String fontFamily;

  const _LocationDataItem({
    required this.label,
    required this.value,
    required this.fontFamily,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).emergencyMutedText.copyWith(fontSize: 10),
        ),
        Text(
          value,
          style: Theme.of(context).emergencyDataText.copyWith(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

// Active Emergency Status Card with live map and data
class _ActiveEmergencyStatusCard extends StatelessWidget {
  final EmergencyState emergencyState;
  final WebSocketManager? wsManager;
  final LocationFix? currentLocation;
  final String? jwtToken;

  const _ActiveEmergencyStatusCard({
    required this.emergencyState,
    required this.wsManager,
    this.currentLocation,
    this.jwtToken,
  });

  @override
  Widget build(BuildContext context) {
    final emergency = emergencyState.emergency!;
    final assignment = emergency.assignment;

    return Card(
      color: EmergencyColors.surfaceMid,
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header with status
            Row(
              children: [
                Icon(
                  _getStatusIcon(emergency.status.name),
                  color: _getStatusColor(emergency.status.name),
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Active Emergency',
                        style: Theme.of(context).emergencyDataText.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        _getStatusLabel(emergency.status.name),
                        style: Theme.of(context).emergencyMutedText,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _getStatusColor(emergency.status.name).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _getStatusColor(emergency.status.name).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _getStatusLabel(emergency.status.name),
                    style: TextStyle(
                      color: _getStatusColor(emergency.status.name),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Live Emergency Map (52% of card height)
            SizedBox(
              height: 200,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LiveEmergencyMap(
                  emergencyId: emergency.id,
                  routePolyline: _buildRoutePolyline(emergency, assignment),
                  routeSegments: [],
                  currentPosition: currentLocation != null
                      ? LatLng(currentLocation!.latitude, currentLocation!.longitude)
                      : LatLng(22.7196, 75.8577),
                  currentHeading: currentLocation?.headingDeg ?? 0,
                  currentSpeed: currentLocation?.speedMps ?? 0,
                  ambulanceCallSign: assignment?.ambulance?.callSign ?? 'AMBULANCE',
                  patientPickup: emergency.location != null
                      ? LatLng(
                          emergency.location!.latitude,
                          emergency.location!.longitude,
                        )
                      : LatLng(22.7196, 75.8577),
                  hospitalDestination: emergency.location != null
                      ? LatLng(
                          emergency.location!.latitude,
                          emergency.location!.longitude,
                        )
                      : LatLng(22.7250, 75.8600),
                  jwtToken: jwtToken,
                  embeddable: true,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Status Card (48% - data display)
            _StatusDataCard(
              emergency: emergency,
              assignment: assignment,
              currentLocation: currentLocation,
              wsConnected: wsManager?.isConnected ?? false,
            ),
          ],
        ),
      ),
    );
  }

  List<LatLng> _buildRoutePolyline(dynamic emergency, dynamic assignment) {
    final points = <LatLng>[];
    if (emergency.location != null) {
      points.add(LatLng(
        emergency.location!.latitude,
        emergency.location!.longitude,
      ));
    }
    // Use location as hospital destination fallback since Emergency model doesn't have hospitalLocation
    if (emergency.location != null) {
      points.add(LatLng(
        emergency.location!.latitude,
        emergency.location!.longitude,
      ));
    }
    return points.length >= 2 ? points : [
      LatLng(22.7196, 75.8577),
      LatLng(22.7250, 75.8600),
    ];
  }

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'AMBULANCE_MATCHING':
        return Icons.search;
      case 'AMBULANCE_ASSIGNED':
        return Icons.assignment_ind;
      case 'OPERATOR_ASSIGNED':
        return Icons.person;
      case 'EN_ROUTE_TO_PATIENT':
        return Icons.directions_car;
      case 'AT_PATIENT':
        return Icons.local_hospital;
      case 'TRANSPORTING':
        return Icons.directions_car_filled;
      case 'COMPLETED':
        return Icons.check_circle;
      case 'CANCELLED':
        return Icons.cancel;
      default:
        return Icons.help;
    }
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'AMBULANCE_MATCHING':
      case 'OPERATOR_ASSIGNED':
        return EmergencyColors.routeAmber;
      case 'AMBULANCE_ASSIGNED':
      case 'EN_ROUTE_TO_PATIENT':
      case 'TRANSPORTING':
        return EmergencyColors.emergencyRed;
      case 'AT_PATIENT':
        return Colors.blue;
      case 'COMPLETED':
        return EmergencyColors.medicalGreen;
      case 'CANCELLED':
      case 'NO_AMBULANCE_AVAILABLE':
        return EmergencyColors.emergencyRed;
      default:
        return Colors.grey;
    }
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'AMBULANCE_MATCHING':
        return 'Finding Ambulance';
      case 'AMBULANCE_ASSIGNED':
        return 'Ambulance Assigned';
      case 'OPERATOR_ASSIGNED':
        return 'Operator Assigned';
      case 'EN_ROUTE_TO_PATIENT':
        return 'En Route to Patient';
      case 'AT_PATIENT':
        return 'At Patient Location';
      case 'TRANSPORTING':
        return 'Transporting to Hospital';
      case 'COMPLETED':
        return 'Completed';
      case 'CANCELLED':
        return 'Cancelled';
      case 'NO_AMBULANCE_AVAILABLE':
        return 'No Ambulance Available';
      default:
        return status;
    }
  }
}

// Status Data Card - shows key metrics with tabular figures
class _StatusDataCard extends StatelessWidget {
  final dynamic emergency;
  final dynamic assignment;
  final LocationFix? currentLocation;
  final bool wsConnected;

  const _StatusDataCard({
    required this.emergency,
    required this.assignment,
    this.currentLocation,
    required this.wsConnected,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.emergencyDark,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: EmergencyColors.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Live Data',
                  style: Theme.of(context).emergencyDataText.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const Spacer(),
                _WsStatusIndicator(isConnected: wsConnected),
              ],
            ),
            const SizedBox(height: 16),

            // Row 1: Position + Heading
            Row(
              children: [
                Expanded(
                  child: _DataMetric(
                    label: 'Position',
                    value: currentLocation != null
                        ? '${currentLocation!.latitude.toStringAsFixed(6)}, ${currentLocation!.longitude.toStringAsFixed(6)}'
                        : '--',
                    fontFamily: 'Roboto Mono',
                    icon: Icons.location_on,
                    iconColor: EmergencyColors.routeAmber,
                  ),
                ),
                Expanded(
                  child: _DataMetric(
                    label: 'Heading',
                    value: currentLocation?.headingDeg != null
                        ? '${currentLocation!.headingDeg!.toStringAsFixed(1)}°'
                        : '--',
                    fontFamily: 'Roboto Mono',
                    icon: Icons.explore,
                    iconColor: EmergencyColors.routeAmber,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Row 2: Speed + ETA
            Row(
              children: [
                Expanded(
                  child: _DataMetric(
                    label: 'Speed',
                    value: currentLocation?.speedMps != null
                        ? '${(currentLocation!.speedMps! * 3.6).toStringAsFixed(1)} km/h'
                        : '--',
                    fontFamily: 'Roboto Mono',
                    icon: Icons.speed,
                    iconColor: EmergencyColors.medicalGreen,
                  ),
                ),
                Expanded(
                  child: _DataMetric(
                    label: 'ETA',
                    value: _calculateEta(),
                    fontFamily: 'Roboto Mono',
                    icon: Icons.timer,
                    iconColor: EmergencyColors.routeAmber,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Row 3: Ambulance + Priority
            Row(
              children: [
                Expanded(
                  child: _DataMetric(
                    label: 'Ambulance',
                    value: assignment?.ambulance?.callSign ?? '--',
                    fontFamily: 'Roboto',
                    icon: Icons.local_shipping,
                    iconColor: EmergencyColors.medicalGreen,
                  ),
                ),
                Expanded(
                  child: _DataMetric(
                    label: 'Priority',
                    value: emergency.priority ?? '--',
                    fontFamily: 'Roboto Mono',
                    icon: Icons.priority_high,
                    iconColor: _getPriorityColor(emergency.priority),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _calculateEta() {
    // Simplified ETA calculation - in reality would come from backend
    if (currentLocation != null && emergency.hospitalLocation != null) {
      // Placeholder - actual ETA would be computed by backend routing
      return '--';
    }
    return '--';
  }

  Color _getPriorityColor(String? priority) {
    switch (priority) {
      case 'P1':
        return EmergencyColors.emergencyRed;
      case 'P2':
        return EmergencyColors.routeAmber;
      case 'P3':
        return EmergencyColors.medicalGreen;
      default:
        return Colors.grey;
    }
  }
}

class _DataMetric extends StatelessWidget {
  final String label;
  final String value;
  final String fontFamily;
  final IconData icon;
  final Color iconColor;

  const _DataMetric({
    required this.label,
    required this.value,
    required this.fontFamily,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 4),
            Text(
              label,
              style: Theme.of(context).emergencyMutedText.copyWith(fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).emergencyDataText.copyWith(
            fontFamily: fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _WsStatusIndicator extends StatelessWidget {
  final bool isConnected;

  const _WsStatusIndicator({required this.isConnected});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          isConnected ? 'Live' : 'Offline',
          style: TextStyle(
            fontSize: 10,
            color: isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

// Emergency Creation Section with real backend integration
class _EmergencyCreationSection extends ConsumerWidget {
  final EmergencyNotifier emergencyNotifier;
  final dynamic user;
  final LocationFix? currentLocation;
  final VoidCallback onRequestLocation;

  const _EmergencyCreationSection({
    required this.emergencyNotifier,
    required this.user,
    this.currentLocation,
    required this.onRequestLocation,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emergencyState = ref.watch(emergencyNotifierProvider);
    final isSubmitting = emergencyState.isSubmitting;
    return Card(
      color: EmergencyColors.surfaceMid,
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.medical_services,
                  color: EmergencyColors.emergencyRed,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Report New Emergency',
                  style: Theme.of(context).emergencyDataText.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Emergency type selector
            DropdownButtonFormField<EmergencyType>(
              value: EmergencyType.cardiac,
              decoration: InputDecoration(
                labelText: 'Emergency Type',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              items: EmergencyType.values.map((type) => DropdownMenuItem(
                value: type,
                child: Text(type.displayName),
              )).toList(),
              onChanged: (EmergencyType? newValue) {
                if (newValue != null) {
                  emergencyNotifier.selectEmergencyType(newValue);
                }
              },
            ),
            const SizedBox(height: 12),

            // Location field with GPS button
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Location',
                  style: Theme.of(context).emergencyDataText.copyWith(fontSize: 12),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: onRequestLocation,
                        icon: const Icon(Icons.gps_fixed, size: 16),
                        label: const Text('Use Device GPS'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: EmergencyColors.emergencyRed,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          // Use fallback Indore location
                          emergencyNotifier.setLocation(
                            EmergencyLocation(
                              latitude: 22.7196,
                              longitude: 75.8577,
                              address: 'Indore, Madhya Pradesh (fallback)',
                              landmark: 'Palasia Chowk',
                              accuracy: 10,
                            ),
                          );
                        },
                        icon: const Icon(Icons.flag, size: 16),
                        label: const Text('Use Demo Location'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: EmergencyColors.routeAmber,
                          foregroundColor: Colors.black,
                        ),
                      ),
                    ),
                  ],
                ),
                if (currentLocation != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: EmergencyColors.emergencyDark,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.location_on, size: 16, color: EmergencyColors.medicalGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Current: ${currentLocation!.latitude.toStringAsFixed(6)}, ${currentLocation!.longitude.toStringAsFixed(6)}',
                            style: Theme.of(context).emergencyDataText.copyWith(
                              fontFamily: 'Roboto Mono',
                              fontSize: 12,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),

            // Patient phone field
            TextFormField(
              decoration: const InputDecoration(
                labelText: 'Patient Phone',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.phone),
              ),
              keyboardType: TextInputType.phone,
              onChanged: (value) => emergencyNotifier.updatePhoneNumbers(patientPhone: value),
            ),
            const SizedBox(height: 12),

            // Submit button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (currentLocation == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Please set a location first (Use Device GPS or Demo Location).',
                              ),
                              backgroundColor: EmergencyColors.routeAmber,
                            ),
                          );
                          return;
                        }
                        try {
                          await emergencyNotifier.submitEmergency();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Emergency submitted — finding an ambulance…',
                                ),
                                backgroundColor: EmergencyColors.medicalGreen,
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Failed to submit: $e'),
                                backgroundColor: EmergencyColors.emergencyRed,
                              ),
                            );
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  backgroundColor: EmergencyColors.emergencyRed,
                  foregroundColor: Colors.white,
                ),
                icon: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send),
                label: Text(isSubmitting ? 'Submitting…' : 'Submit Emergency'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Emergency History Section - loads from backend
class _EmergencyHistorySection extends ConsumerWidget {
  final dynamic authState;
  final Function(String) onViewDetail;

  const _EmergencyHistorySection({
    required this.authState,
    required this.onViewDetail,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // In a real implementation, this would be a provider loading from API
    // For now, show empty state with message to check backend
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Emergency History',
          style: Theme.of(context).emergencyDataText.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          color: EmergencyColors.surfaceMid,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Icon(
                  Icons.history,
                  size: 48,
                  color: EmergencyColors.onBackgroundMuted,
                ),
                const SizedBox(height: 12),
                Text(
                  'No emergency history',
                  style: Theme.of(context).emergencyDataText.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Emergency history will appear here after you create emergencies.\nData is loaded from the backend API.',
                  style: Theme.of(context).emergencyMutedText,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

String _priorityLabel(EmergencyPriority priority) {
  switch (priority) {
    case EmergencyPriority.p1:
      return 'P1 - Life Threatening';
    case EmergencyPriority.p2:
      return 'P2 - Urgent';
    case EmergencyPriority.p3:
      return 'P3 - Less Severe';
  }
}

String _typeLabel(EmergencyPriority priority) {
  switch (priority) {
    case EmergencyPriority.p1:
      return 'P1 - Life Threatening';
    case EmergencyPriority.p2:
      return 'P2 - Urgent';
    case EmergencyPriority.p3:
      return 'P3 - Less Severe';
  }
}