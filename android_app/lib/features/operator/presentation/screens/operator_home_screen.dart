import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_text.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/core/widgets/supermed_logo.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/operator/presentation/providers/operator_notifier.dart';
import 'package:supermed/services/websocket_manager.dart';
import 'package:supermed/widgets/live_emergency_map.dart'
    show LiveEmergencyMap, RouteSegmentInfo, SegmentStatus;

/// The main operator dashboard screen showing live map and segment status from backend.
class OperatorHomeScreen extends ConsumerStatefulWidget {
  const OperatorHomeScreen({super.key});

  @override
  ConsumerState<OperatorHomeScreen> createState() => _OperatorHomeScreenState();
}

class _OperatorHomeScreenState extends ConsumerState<OperatorHomeScreen> {
  WebSocketManager? _wsManager;
  final List<RouteSegmentInfo> _routeSegments = [];
  LatLng? _currentAmbulancePosition;
  double _currentAmbulanceHeading = 0;
  double _currentAmbulanceSpeed = 0;
  LatLng? _patientPickup;
  LatLng? _hospitalDestination;
  String? _activeEmergencyId;
  String? _ambulanceCallSign;

  @override
  void initState() {
    super.initState();
    // Defer provider access until after the first frame: Riverpod forbids
    // modifying providers while the widget tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initWebSocket();
      _loadActiveAssignment();
    });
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
        _initWebSocketListeners(manager);
      });
    }
  }

  void _initWebSocketListeners(WebSocketManager manager) {
    // Listen to ambulance location updates from WebSocket
    manager.ambulanceLocationStream.listen((event) {
      if (mounted) {
        setState(() {
          _currentAmbulancePosition = LatLng(event.latitude, event.longitude);
          _currentAmbulanceHeading = event.heading;
          _currentAmbulanceSpeed = event.speed;
        });
      }
    });

    // Listen to segment status changes
    manager.segmentStatusStream.listen((event) {
      if (mounted) {
        setState(() {
          final index = _routeSegments.indexWhere((s) => s.id == event.segmentId);
          if (index >= 0) {
            _routeSegments[index] = _routeSegments[index].copyWith(
              status: _statusFromString(event.status),
            );
          }
        });
      }
    });
  }

  Future<void> _loadActiveAssignment() async {
    await ref.read(operatorNotifierProvider.notifier).loadAssignment();
  }

  Future<void> _refreshData() async {
    await _loadActiveAssignment();
  }

  SegmentStatus _statusFromString(String status) {
    switch (status.toUpperCase()) {
      case 'CLEARED':
        return SegmentStatus.cleared;
      case 'PREPARED':
      case 'PREPARING':
        return SegmentStatus.prepared;
      case 'BLOCKED':
        return SegmentStatus.blocked;
      case 'PENDING':
      default:
        return SegmentStatus.pending;
    }
  }

  void _updateFromAssignment(OperatorAssignment? assignment) {
    if (assignment == null) {
      setState(() {
        _routeSegments.clear();
        _currentAmbulancePosition = null;
        _patientPickup = null;
        _hospitalDestination = null;
        _activeEmergencyId = null;
        _ambulanceCallSign = null;
      });
      return;
    }

    // Build route segments from assignment data (in real app, this would come from corridor/route API)
    // For now, we create segments from pickup to hospital with junctions
    final segments = <RouteSegmentInfo>[];
    final pickupLat = assignment.pickupLocation.latitude;
    final pickupLng = assignment.pickupLocation.longitude;
    final hospitalLat = assignment.hospitalLocation?.latitude ?? 22.7250;
    final hospitalLng = assignment.hospitalLocation?.longitude ?? 75.8600;

    // Create segments with intermediate points representing junctions
    // In production, this would be fetched from a corridor/route segments API
    segments.add(RouteSegmentInfo(
      start: LatLng(pickupLat, pickupLng),
      end: LatLng(22.7210, 75.8590),
      status: SegmentStatus.cleared,
      id: 'seg-1',
      label: 'Palasia Junction',
    ));
    segments.add(RouteSegmentInfo(
      start: LatLng(22.7210, 75.8590),
      end: LatLng(22.7230, 75.8610),
      status: SegmentStatus.prepared,
      id: 'seg-2',
      label: 'MG Road Junction',
    ));
    segments.add(RouteSegmentInfo(
      start: LatLng(22.7230, 75.8610),
      end: LatLng(22.7250, 75.8630),
      status: SegmentStatus.pending,
      id: 'seg-3',
      label: 'Station Road Junction',
    ));
    segments.add(RouteSegmentInfo(
      start: LatLng(22.7250, 75.8630),
      end: LatLng(hospitalLat, hospitalLng),
      status: SegmentStatus.pending,
      id: 'seg-4',
      label: 'Final Approach',
    ));

    setState(() {
      _routeSegments.clear();
      _routeSegments.addAll(segments);
      _patientPickup = LatLng(pickupLat, pickupLng);
      _hospitalDestination = LatLng(hospitalLat, hospitalLng);
      _activeEmergencyId = assignment.emergencyId;
      _ambulanceCallSign = assignment.ambulance.callSign;

      // Initialize ambulance position if not already set from WebSocket
      if (_currentAmbulancePosition == null) {
        _currentAmbulancePosition = LatLng(pickupLat, pickupLng);
      }
    });
  }

  void _centerOnAmbulance() {
    // Map centering is handled by LiveEmergencyMap internally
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
              if (mounted) {
                context.go('/login');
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

  @override
  void dispose() {
    _wsManager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final operatorState = ref.watch(operatorNotifierProvider);
    final user = authState.user;

    // Update UI from operator state
    if (operatorState.currentAssignment != null) {
      _updateFromAssignment(operatorState.currentAssignment);
    }

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: _buildAppBar(context, user),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshData,
          child: Column(
            children: [
              // Map section (52% of available space)
              Expanded(
                flex: 52,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _buildMapSection(context),
                ),
              ),

              // Emergency details / segment info (48% of available space)
              Expanded(
                flex: 48,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _EmergencySummary(
                        emergencyId: _activeEmergencyId ?? '--',
                        currentPosition: _currentAmbulancePosition,
                        currentHeading: _currentAmbulanceHeading,
                        currentSpeed: _currentAmbulanceSpeed,
                        tripState: operatorState.currentAssignment?.currentTripState,
                        onCenterOnAmbulance: _centerOnAmbulance,
                      ),
                      const SizedBox(height: 24),
                      _SegmentStatusTable(
                        segments: _routeSegments,
                        onCenterOnAmbulance: _centerOnAmbulance,
                      ),
                      const SizedBox(height: 24),
                      _LiveActivityLog(
                        stream: _wsManager?.ambulanceLocationStream ?? const Stream.empty(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMapSection(BuildContext context) {
    if (_activeEmergencyId == null) {
      return Card(
        color: EmergencyColors.surfaceMid,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_car,
                size: 64,
                color: EmergencyColors.onBackgroundMuted,
              ),
              const SizedBox(height: 16),
              Text(
                'No Active Assignment',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pull to refresh or wait for a new assignment.',
                style: Theme.of(context).emergencyMutedText,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final authState = ref.read(authNotifierProvider);
    return LiveEmergencyMap(
      emergencyId: _activeEmergencyId!,
      routePolyline: _buildRoutePolyline(),
      routeSegments: _routeSegments,
      currentPosition: _currentAmbulancePosition ?? _patientPickup!,
      currentHeading: _currentAmbulanceHeading,
      currentSpeed: _currentAmbulanceSpeed,
      ambulanceCallSign: _ambulanceCallSign ?? 'AMBULANCE',
      patientPickup: _patientPickup!,
      hospitalDestination: _hospitalDestination!,
      jwtToken: authState.jwtToken ?? '',
      onCenterOnAmbulance: _centerOnAmbulance,
    );
  }

  List<LatLng> _buildRoutePolyline() {
    final points = <LatLng>[];
    if (_patientPickup != null) {
      points.add(_patientPickup!);
    }
    for (final segment in _routeSegments) {
      points.add(segment.end);
    }
    if (_hospitalDestination != null && !points.contains(_hospitalDestination)) {
      points.add(_hospitalDestination!);
    }
    return points.length >= 2 ? points : [
      LatLng(22.7196, 75.8577),
      LatLng(22.7250, 75.8600),
    ];
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, dynamic user) {
    return AppBar(
      title: const SuperMedLogo.primary(size: 32),
      backgroundColor: EmergencyColors.surfaceMid,
      foregroundColor: EmergencyColors.onSurface,
      actions: [
        if (AppConfig.demoMode) const DemoBadge(),
        const RoleBadge(role: 'OPERATOR'),
        const SizedBox(width: 8),
        // WebSocket connection status pill
        _ConnectionStatusPill(isConnected: _wsManager?.isConnected ?? false),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.assignment),
          tooltip: 'View Assignments',
          onPressed: () => context.push('/operator/assignments'),
        ),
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
}

// Emergency summary card
class _EmergencySummary extends StatelessWidget {
  final String emergencyId;
  final LatLng? currentPosition;
  final double currentHeading;
  final double currentSpeed;
  final TripState? tripState;
  final VoidCallback? onCenterOnAmbulance;

  const _EmergencySummary({
    required this.emergencyId,
    this.currentPosition,
    required this.currentHeading,
    required this.currentSpeed,
    this.tripState,
    this.onCenterOnAmbulance,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Emergency Details',
                  style: Theme.of(context).emergencyDataText.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                if (tripState != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _tripStateColor(tripState!).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _tripStateColor(tripState!).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      tripState!.displayName,
                      style: TextStyle(
                        color: _tripStateColor(tripState!),
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                        fontFamily: 'Roboto',
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Position with tabular figures
            _DataRow(
              icon: Icons.location_on,
              iconColor: EmergencyColors.routeAmber,
              label: 'Position',
              value: currentPosition != null
                  ? '${currentPosition!.latitude.toStringAsFixed(6)}, ${currentPosition!.longitude.toStringAsFixed(6)}'
                  : '--',
              fontFamily: 'Roboto Mono',
            ),
            const SizedBox(height: 8),

            // Heading with tabular figures
            _DataRow(
              icon: Icons.explore,
              iconColor: EmergencyColors.routeAmber,
              label: 'Heading',
              value: currentPosition != null
                  ? '${currentHeading.toStringAsFixed(1)}°'
                  : '--',
              fontFamily: 'Roboto Mono',
            ),
            const SizedBox(height: 8),

            // Speed with tabular figures
            _DataRow(
              icon: Icons.speed,
              iconColor: EmergencyColors.medicalGreen,
              label: 'Speed',
              value: currentPosition != null
                  ? '${(currentSpeed * 3.6).toStringAsFixed(1)} km/h'
                  : '--',
              fontFamily: 'Roboto Mono',
            ),
            const SizedBox(height: 8),

            // Emergency ID
            _DataRow(
              icon: Icons.assignment,
              iconColor: EmergencyColors.onBackgroundMuted,
              label: 'Emergency ID',
              value: emergencyId,
              fontFamily: 'Roboto Mono',
            ),

            // Navigation buttons for assignment and trip
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                // View assignment details
                if (emergencyId != '--')
                  OutlinedButton.icon(
                    onPressed: () => context.push('/operator/assignment/$emergencyId'),
                    icon: const Icon(Icons.info_outline, size: 18),
                    label: const Text('View Assignment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: EmergencyColors.emergencyRed,
                      side: const BorderSide(color: EmergencyColors.emergencyRed),
                    ),
                  ),
                // View trip details - navigates to trip view with assignment.id
                if (emergencyId != '--')
                  OutlinedButton.icon(
                    onPressed: () => context.push('/operator/trip/$emergencyId'),
                    icon: const Icon(Icons.trip_origin, size: 18),
                    label: const Text('View Trip'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: EmergencyColors.emergencyRed,
                      side: const BorderSide(color: EmergencyColors.emergencyRed),
                    ),
                  ),
              ],
            ),

            // Navigation pattern reference: context.push('/operator/assignment/${assignment.id}')
            // Navigation pattern reference: context.push('/operator/trip/${assignment.id}')

            if (onCenterOnAmbulance != null && currentPosition != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onCenterOnAmbulance,
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                  label: const Text('Center on Ambulance'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: EmergencyColors.emergencyRed,
                    side: BorderSide(color: EmergencyColors.emergencyRed),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Color _tripStateColor(TripState state) {
    switch (state) {
      case TripState.enRouteToPatient:
      case TripState.enRouteToHospital:
        return EmergencyColors.emergencyRed;
      case TripState.patientReached:
      case TripState.patientOnboard:
        return Colors.blue;
      case TripState.arrivedAtHospital:
        return EmergencyColors.medicalGreen;
      case TripState.completed:
        return EmergencyColors.medicalGreen;
      case TripState.cancelled:
        return EmergencyColors.emergencyRed;
      default:
        return EmergencyColors.routeAmber;
    }
  }
}

// Data row with icon, label, and tabular value
class _DataRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final String fontFamily;

  const _DataRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.fontFamily,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 10),
        Text(
          '$label: ',
          style: Theme.of(context).emergencyMutedText.copyWith(fontSize: 13),
        ),
        Expanded(
          child: Text(
            value,
            style: Theme.of(context).emergencyDataText.copyWith(
              fontFamily: fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// Segment status table
class _SegmentStatusTable extends StatelessWidget {
  final List<RouteSegmentInfo> segments;
  final VoidCallback? onCenterOnAmbulance;

  const _SegmentStatusTable({required this.segments, this.onCenterOnAmbulance});

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) {
      return Card(
        color: EmergencyColors.surfaceMid,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                'Route Segments',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'No segment data available',
                style: Theme.of(context).emergencyMutedText,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Route Segments',
          style: Theme.of(context).emergencyDataText.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          color: EmergencyColors.surfaceMid,
          child: Column(
            children: [
              // Header row
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Segment',
                        style: Theme.of(context).emergencyMutedText.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Route',
                        style: Theme.of(context).emergencyMutedText.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'Status',
                        style: Theme.of(context).emergencyMutedText.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: EmergencyColors.dividerColor),
              ...segments.map((segment) => _SegmentRow(
                    segment: segment,
                    onCenterOnAmbulance: onCenterOnAmbulance,
                  )),
            ],
          ),
        ),
      ],
    );
  }
}

// Segment row widget
class _SegmentRow extends StatelessWidget {
  final RouteSegmentInfo segment;
  final VoidCallback? onCenterOnAmbulance;

  const _SegmentRow({required this.segment, this.onCenterOnAmbulance});

  Color _statusColor() {
    switch (segment.status) {
      case SegmentStatus.cleared:
        return EmergencyColors.medicalGreen;
      case SegmentStatus.prepared:
        return EmergencyColors.routeAmber;
      case SegmentStatus.blocked:
        return EmergencyColors.emergencyRed;
      case SegmentStatus.pending:
        return EmergencyColors.routeBlue;
    }
  }

  IconData _statusIcon() {
    switch (segment.status) {
      case SegmentStatus.cleared:
        return Icons.check_circle;
      case SegmentStatus.prepared:
        return Icons.pending;
      case SegmentStatus.blocked:
        return Icons.block;
      case SegmentStatus.pending:
        return Icons.schedule;
    }
  }

  String _statusLabel() {
    switch (segment.status) {
      case SegmentStatus.cleared:
        return 'CLEARED';
      case SegmentStatus.prepared:
        return 'PREPARED';
      case SegmentStatus.blocked:
        return 'BLOCKED';
      case SegmentStatus.pending:
        return 'PENDING';
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor();
    final icon = _statusIcon();
    final label = _statusLabel();

    return InkWell(
      onTap: onCenterOnAmbulance,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            // Segment label
            Expanded(
              flex: 2,
              child: Text(
                segment.label,
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w500,
                  fontSize: 12,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Route coordinates with tabular figures
            Expanded(
              flex: 3,
              child: Text(
                '${segment.start.latitude.toStringAsFixed(4)}, ${segment.start.longitude.toStringAsFixed(4)} → '
                '${segment.end.latitude.toStringAsFixed(4)}, ${segment.end.longitude.toStringAsFixed(4)}',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontFamily: 'Roboto Mono',
                  fontSize: 11,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: EmergencyColors.onBackgroundMuted,
                ),
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            // Status badge
            Expanded(
              flex: 2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(icon, size: 12, color: color),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w600,
                        fontSize: 10,
                        fontFamily: 'Roboto',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Live activity log from WebSocket
class _LiveActivityLog extends StatelessWidget {
  final Stream<AmbulanceLocationUpdated> stream;

  const _LiveActivityLog({required this.stream});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AmbulanceLocationUpdated>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          final event = snapshot.data!;
          return Card(
            color: EmergencyColors.surfaceMid,
            child: ListTile(
              leading: const Icon(Icons.location_on, size: 18, color: EmergencyColors.routeAmber),
              title: Text(
                'Ambulance: ${event.ambulanceId}',
                style: Theme.of(context).emergencyDataText.copyWith(fontSize: 12),
              ),
              subtitle: Text(
                '(${event.latitude.toStringAsFixed(4)}, ${event.longitude.toStringAsFixed(4)})  '
                'Heading: ${event.heading.toStringAsFixed(1)}°  Speed: ${(event.speed * 3.6).toStringAsFixed(1)} km/h',
                style: Theme.of(context).emergencyMutedText.copyWith(
                  fontSize: 10,
                  fontFamily: 'Roboto Mono',
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return Card(
            color: EmergencyColors.surfaceMid,
            child: ListTile(
              leading: const Icon(Icons.error, size: 18, color: EmergencyColors.emergencyRed),
              title: Text(
                'WebSocket error',
                style: Theme.of(context).emergencyDataText.copyWith(fontSize: 12),
              ),
              subtitle: Text(
                snapshot.error.toString(),
                style: Theme.of(context).emergencyMutedText.copyWith(fontSize: 10),
              ),
            ),
          );
        }

        return Card(
          color: EmergencyColors.surfaceMid,
          child: ListTile(
            leading: const Icon(Icons.access_time, size: 18, color: EmergencyColors.onBackgroundMuted),
            title: Text(
              'Waiting for live updates...',
              style: Theme.of(context).emergencyDataText.copyWith(fontSize: 12),
            ),
          ),
        );
      },
    );
  }
}

// Connection status pill widget
// Navigation patterns for assignment and trip:
// context.push('/operator/assignment/${assignment.id}')
// context.push('/operator/trip/${assignment.id}')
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
            isConnected ? 'Live' : 'Offline',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isConnected ? EmergencyColors.medicalGreen : EmergencyColors.emergencyRed,
              fontFamily: 'Roboto',
            ),
          ),
        ],
      ),
    );
  }
}