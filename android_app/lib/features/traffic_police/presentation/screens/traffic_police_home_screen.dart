import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:dio/dio.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_text.dart';
import 'package:supermed/core/widgets/common_widgets.dart'
    show DemoBadge, RoleBadge;
import 'package:supermed/core/widgets/supermed_logo.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_notifier.dart';
import 'package:supermed/services/websocket_manager.dart';
import 'package:supermed/widgets/live_emergency_map.dart'
    show LiveEmergencyMap, RouteSegmentInfo, SegmentStatus;

/// The main traffic police dashboard screen showing clearance tasks and segment status from backend.
class TrafficPoliceHomeScreen extends ConsumerStatefulWidget {
  const TrafficPoliceHomeScreen({super.key});

  @override
  ConsumerState<TrafficPoliceHomeScreen> createState() => _TrafficPoliceHomeScreenState();
}

class _TrafficPoliceHomeScreenState extends ConsumerState<TrafficPoliceHomeScreen> {
  WebSocketManager? _wsManager;
  StreamSubscription<RealtimeEvent>? _eventSubscription;
  StreamSubscription<bool>? _connectionSub;
  bool _wsConnected = false;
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
    // modifying providers while the widget tree is building, and
    // trafficTasksNotifierProvider.load() sets state synchronously.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initWebSocket();
      _loadTasks();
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
        _connectionSub = manager.connectionStateStream.listen((connected) {
          if (mounted) {
            setState(() {
              _wsConnected = connected;
            });
          }
        });
        _eventSubscription = manager.realtimeEventsStream.listen((event) {
          if (mounted) {
            ref.read(trafficTasksNotifierProvider.notifier).refreshFromWebSocket(event);
            _handleWebSocketEvent(event);
          }
        });
      });
    }
  }

  void _handleWebSocketEvent(RealtimeEvent event) {
    // Update route segments from segment status events
    if (event.payload.routeSegmentId != null || event.payload.clearanceTaskId != null) {
      final segmentId = event.payload.routeSegmentId ?? event.payload.clearanceTaskId;
      final status = event.payload.taskStatus ?? event.payload.clearanceState ?? 'UNKNOWN';

      setState(() {
        final index = _routeSegments.indexWhere((s) => s.id == segmentId);
        if (index >= 0) {
          _routeSegments[index] = _routeSegments[index].copyWith(
            status: _statusFromString(status),
          );
        }
      });
    }

    // Update ambulance position from location events
    if (event.eventType == RealtimeEventType.ambulanceLocationUpdated) {
      final lat = event.payload.latitude ?? 0.0;
      final lng = event.payload.longitude ?? 0.0;
      if (lat != 0.0 && lng != 0.0) {
        setState(() {
          _currentAmbulancePosition = LatLng(lat, lng);
        });
      }
    }
  }

  Future<void> _loadTasks() async {
    await ref.read(trafficTasksNotifierProvider.notifier).load();
    _updateRouteSegmentsFromTasks();
  }

  Future<void> _refreshData() async {
    await _loadTasks();
  }

  void _updateRouteSegmentsFromTasks() {
    final trafficState = ref.read(trafficTasksNotifierProvider);
    final tasks = trafficState.tasks;

    if (tasks.isEmpty) {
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

    final segments = <RouteSegmentInfo>[];

    for (int i = 0; i < tasks.length; i++) {
      final task = tasks[i];
      LatLng? start;
      LatLng? end;

      if (task.junction != null && task.junction!.hasCoordinates) {
        end = LatLng(task.junction!.latitude!, task.junction!.longitude!);
      }

      if (i > 0) {
        final prevTask = tasks[i - 1];
        if (prevTask.junction != null && prevTask.junction!.hasCoordinates) {
          start = LatLng(prevTask.junction!.latitude!, prevTask.junction!.longitude!);
        }
      }

      // If we still don't have start, use a reasonable default
      start ??= LatLng(22.7196 + i * 0.002, 75.8577 + i * 0.002);
      end ??= LatLng(22.7196 + (i + 1) * 0.002, 75.8577 + (i + 1) * 0.002);

      segments.add(RouteSegmentInfo(
        start: start!,
        end: end!,
        status: _taskStatusToSegmentStatus(task.taskStatus),
        id: task.id,
        label: task.roadSegmentName ?? task.junction?.name ?? 'Segment ${task.sequenceNumber}',
      ));
    }

    // Set patient pickup and hospital from first/last tasks
    LatLng? pickup;
    LatLng? hospital;
    if (tasks.first.junction != null && tasks.first.junction!.hasCoordinates) {
      pickup = LatLng(tasks.first.junction!.latitude!, tasks.first.junction!.longitude!);
    }
    if (tasks.last.junction != null && tasks.last.junction!.hasCoordinates) {
      hospital = LatLng(tasks.last.junction!.latitude!, tasks.last.junction!.longitude!);
    }

    setState(() {
      _routeSegments.clear();
      _routeSegments.addAll(segments);
      _patientPickup = pickup ?? LatLng(22.7196, 75.8577);
      _hospitalDestination = hospital ?? LatLng(22.7250, 75.8600);
      _activeEmergencyId = tasks.first.emergencyId;
      _ambulanceCallSign = 'AMB-${tasks.first.sequenceNumber}';

      if (_currentAmbulancePosition == null && pickup != null) {
        _currentAmbulancePosition = pickup;
      }
    });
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

  SegmentStatus _taskStatusToSegmentStatus(ClearanceTaskStatus status) {
    switch (status) {
      case ClearanceTaskStatus.cleared:
        return SegmentStatus.cleared;
      case ClearanceTaskStatus.preparing:
        return SegmentStatus.prepared;
      case ClearanceTaskStatus.blocked:
        return SegmentStatus.blocked;
      case ClearanceTaskStatus.pending:
      default:
        return SegmentStatus.pending;
    }
  }

  Future<void> _onPrepareTask(String taskId) async {
    try {
      await ref.read(trafficTasksNotifierProvider.notifier).prepareSegment(taskId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Segment marked as preparing')),
        );
      }
    } on EmergencyException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _onClearTask(String taskId) async {
    try {
      await ref.read(trafficTasksNotifierProvider.notifier).clearSegment(taskId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Corridor cleared')),
        );
      }
    } on EmergencyException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _onBlockTask(String taskId) async {
    // This is now handled by _showBlockDialog which calls _onBlockTaskWithReason
  }

  Future<void> _showBlockDialog(String taskId) async {
    String selectedReason = 'ROAD_BLOCKED';
    final notesController = TextEditingController();
    const reasons = <MapEntry<String, String>>[
      MapEntry('ROAD_BLOCKED', 'Road Blocked'),
      MapEntry('ACCIDENT_AHEAD', 'Accident Ahead'),
      MapEntry('HEAVY_CONGESTION', 'Heavy Congestion'),
      MapEntry('EMERGENCY_VEHICLE_OBSTRUCTION', 'Emergency Vehicle Obstruction'),
      MapEntry('UNSAFE_CONDITIONS', 'Unsafe Conditions'),
      MapEntry('OTHER', 'Other'),
    ];

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: EmergencyColors.surfaceMid,
        title: Text(
          'Block Segment',
          style: TextStyle(color: EmergencyColors.onSurface),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: selectedReason,
              dropdownColor: EmergencyColors.surfaceMid,
              style: TextStyle(color: EmergencyColors.onSurface),
              decoration: InputDecoration(
                labelText: 'Reason',
                border: const OutlineInputBorder(),
                labelStyle: TextStyle(color: EmergencyColors.onBackgroundMuted),
              ),
              items: reasons
                  .map((r) => DropdownMenuItem(value: r.key, child: Text(r.value)))
                  .toList(),
              onChanged: (v) {
                if (v != null) selectedReason = v;
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
                labelStyle: TextStyle(color: EmergencyColors.onBackgroundMuted),
              ),
              style: TextStyle(color: EmergencyColors.onSurface),
              maxLines: 2,
            ),
          ],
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
            onPressed: () {
              Navigator.of(context).pop();
              _onBlockTaskWithReason(taskId, selectedReason, notesController.text);
            },
            style: FilledButton.styleFrom(
              backgroundColor: EmergencyColors.emergencyRed,
            ),
            child: const Text(
              'Block',
              style: TextStyle(color: Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onBlockTaskWithReason(String taskId, String reason, String notes) async {
    try {
      await ref.read(trafficTasksNotifierProvider.notifier).blockSegment(
        taskId,
        reason: reason,
        notes: notes,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Segment blocked')),
        );
      }
    } on EmergencyException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Options _authOptions(String token) {
    return Options(headers: {'Authorization': 'Bearer $token'});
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
    _eventSubscription?.cancel();
    _connectionSub?.cancel();
    _wsManager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final trafficState = ref.watch(trafficTasksNotifierProvider);
    final user = authState.user;

    _updateRouteSegmentsFromTasks();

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

              // Task list section (48% of available space)
              Expanded(
                flex: 48,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ActiveTaskSummary(
                        emergencyId: _activeEmergencyId ?? '--',
                        currentPosition: _currentAmbulancePosition,
                        currentHeading: _currentAmbulanceHeading,
                        currentSpeed: _currentAmbulanceSpeed,
                        taskCount: trafficState.tasks.length,
                      ),
                      const SizedBox(height: 16),
                      _TaskListSection(
                        tasks: trafficState.tasks,
                        isLoading: trafficState.isLoading,
                        error: trafficState.flowState == TrafficFlowState.error
                            ? trafficState.error
                            : null,
                        onRetry: _refreshData,
                        onPrepare: _onPrepareTask,
                        onClear: _onClearTask,
                        onBlock: _showBlockDialog,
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
                Icons.traffic,
                size: 64,
                color: EmergencyColors.onBackgroundMuted,
              ),
              const SizedBox(height: 16),
              Text(
                'No Active Corridor',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pull to refresh or wait for a new clearance assignment.',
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
      onCenterOnAmbulance: () {},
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
        const RoleBadge(role: 'TRAFFIC'),
        const SizedBox(width: 8),
        // WebSocket connection status pill
        _ConnectionStatusPill(isConnected: _wsConnected),
        const SizedBox(width: 8),
        IconButton(
          icon: const Icon(Icons.list),
          tooltip: 'View My Tasks',
          onPressed: () => context.push('/traffic/operations'),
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

// Active task summary card
class _ActiveTaskSummary extends StatelessWidget {
  final String emergencyId;
  final LatLng? currentPosition;
  final double currentHeading;
  final double currentSpeed;
  final int taskCount;

  const _ActiveTaskSummary({
    required this.emergencyId,
    this.currentPosition,
    required this.currentHeading,
    required this.currentSpeed,
    required this.taskCount,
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
                  'Active Corridor',
                  style: Theme.of(context).emergencyDataText.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: EmergencyColors.routeAmber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: EmergencyColors.routeAmber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '$taskCount Tasks',
                    style: TextStyle(
                      color: EmergencyColors.routeAmber,
                      fontWeight: FontWeight.w600,
                      fontSize: 11,
                      fontFamily: 'Roboto',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            _DataRow(
              icon: Icons.assignment,
              iconColor: EmergencyColors.onBackgroundMuted,
              label: 'Emergency ID',
              value: emergencyId,
              fontFamily: 'Roboto Mono',
            ),
            const SizedBox(height: 8),

            _DataRow(
              icon: Icons.location_on,
              iconColor: EmergencyColors.routeAmber,
              label: 'Ambulance Position',
              value: currentPosition != null
                  ? '${currentPosition!.latitude.toStringAsFixed(6)}, ${currentPosition!.longitude.toStringAsFixed(6)}'
                  : '--',
              fontFamily: 'Roboto Mono',
            ),
            const SizedBox(height: 8),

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

            _DataRow(
              icon: Icons.speed,
              iconColor: EmergencyColors.medicalGreen,
              label: 'Speed',
              value: currentPosition != null
                  ? '${(currentSpeed * 3.6).toStringAsFixed(1)} km/h'
                  : '--',
              fontFamily: 'Roboto Mono',
            ),
          ],
        ),
      ),
    );
  }
}

// Task list section
class _TaskListSection extends StatelessWidget {
  final List<ClearanceTask> tasks;
  final bool isLoading;
  final String? error;
  final Future<void> Function() onRetry;
  final Future<void> Function(String) onPrepare;
  final Future<void> Function(String) onClear;
  final Future<void> Function(String) onBlock;

  const _TaskListSection({
    required this.tasks,
    required this.isLoading,
    this.error,
    required this.onRetry,
    required this.onPrepare,
    required this.onClear,
    required this.onBlock,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Clearance Tasks',
          style: Theme.of(context).emergencyDataText.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 8),

        if (isLoading)
          const Center(child: CircularProgressIndicator())
        else if (error != null)
          _ErrorState(
            message: error!,
            onRetry: onRetry,
          )
        else if (tasks.isEmpty)
          _EmptyState(
            icon: Icons.list_alt,
            title: 'No Active Tasks',
            message:
                'Traffic tasks will appear here when ambulances are assigned '
                'and route segments need clearance.',
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tasks.length,
            itemBuilder: (context, index) {
              final task = tasks[index];
              return _TaskCard(
                task: task,
                onPrepare: () => onPrepare(task.id),
                onClear: () => onClear(task.id),
                onBlock: () => onBlock(task.id),
              );
            },
          ),
      ],
    );
  }
}

// Task card
class _TaskCard extends StatelessWidget {
  final ClearanceTask task;
  final VoidCallback? onPrepare;
  final VoidCallback? onClear;
  final VoidCallback? onBlock;

  const _TaskCard({
    required this.task,
    this.onPrepare,
    this.onClear,
    this.onBlock,
  });

  String get _taskTitle {
    return task.roadSegmentName ?? task.junction?.name ?? 'Segment ${task.sequenceNumber}';
  }

  Color _statusColor(BuildContext context) {
    switch (task.taskStatus) {
      case ClearanceTaskStatus.pending:
        return EmergencyColors.routeAmber;
      case ClearanceTaskStatus.preparing:
        return EmergencyColors.routeAmber;
      case ClearanceTaskStatus.cleared:
        return EmergencyColors.medicalGreen;
      case ClearanceTaskStatus.blocked:
        return EmergencyColors.emergencyRed;
      case ClearanceTaskStatus.cancelled:
      case ClearanceTaskStatus.expired:
        return Colors.grey;
    }
  }

  IconData _statusIcon() {
    switch (task.taskStatus) {
      case ClearanceTaskStatus.pending:
        return Icons.radio_button_unchecked;
      case ClearanceTaskStatus.preparing:
        return Icons.construction;
      case ClearanceTaskStatus.cleared:
        return Icons.check_circle_outline;
      case ClearanceTaskStatus.blocked:
        return Icons.block;
      case ClearanceTaskStatus.cancelled:
      case ClearanceTaskStatus.expired:
        return Icons.timer_off_outlined;
    }
  }

  String _statusLabel() {
    switch (task.taskStatus) {
      case ClearanceTaskStatus.pending:
        return 'PENDING';
      case ClearanceTaskStatus.preparing:
        return 'PREPARING';
      case ClearanceTaskStatus.cleared:
        return 'CLEARED';
      case ClearanceTaskStatus.blocked:
        return 'BLOCKED';
      case ClearanceTaskStatus.cancelled:
        return 'CANCELLED';
      case ClearanceTaskStatus.expired:
        return 'EXPIRED';
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(context);
    final validActions = task.validActions;

    return Card(
      color: EmergencyColors.surfaceMid,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _taskTitle,
                    style: Theme.of(context).emergencyDataText.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_statusIcon(), size: 12, color: color),
                      const SizedBox(width: 4),
                      Text(
                        _statusLabel(),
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
              ],
            ),
            const SizedBox(height: 8),

            // Segment coordinates with tabular figures (from junction)
            Row(
              children: [
                Expanded(
                  child: _CoordinateDisplay(
                    label: 'Start',
                    latitude: task.junction?.latitude,
                    longitude: task.junction?.longitude,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CoordinateDisplay(
                    label: 'End',
                    // Use same junction for end coordinates as the segment may represent a junction approach
                    latitude: task.junction?.latitude,
                    longitude: task.junction?.longitude,
                  ),
                ),
              ],
            ),

            if (task.ambulanceEtaMinutes != null) ...[
              const SizedBox(height: 8),
              _DataRow(
                icon: Icons.timer,
                iconColor: EmergencyColors.routeAmber,
                label: 'Ambulance ETA',
                value: '${task.ambulanceEtaMinutes} min',
                fontFamily: 'Roboto Mono',
              ),
            ],

            const SizedBox(height: 12),

            // Action buttons
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (validActions.contains(TaskAction.prepare))
                  _ActionButton(
                    icon: Icons.check_circle,
                    label: 'Prepare',
                    color: EmergencyColors.routeAmber,
                    onPressed: onPrepare,
                  ),
                if (validActions.contains(TaskAction.clear))
                  _ActionButton(
                    icon: Icons.check,
                    label: 'Clear',
                    color: EmergencyColors.medicalGreen,
                    onPressed: onClear,
                  ),
                if (validActions.contains(TaskAction.block))
                  _ActionButton(
                    icon: Icons.block,
                    label: 'Block',
                    color: EmergencyColors.emergencyRed,
                    onPressed: onBlock,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Coordinate display with tabular figures
class _CoordinateDisplay extends StatelessWidget {
  final String label;
  final double? latitude;
  final double? longitude;

  const _CoordinateDisplay({
    required this.label,
    this.latitude,
    this.longitude,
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
          latitude != null && longitude != null
              ? '${latitude!.toStringAsFixed(4)}, ${longitude!.toStringAsFixed(4)}'
              : '--',
          style: Theme.of(context).emergencyDataText.copyWith(
            fontFamily: 'Roboto Mono',
            fontSize: 11,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: EmergencyColors.onBackgroundMuted,
          ),
        ),
      ],
    );
  }
}

// Action button
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.1),
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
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

// Error state
class _ErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.error_outline, size: 48, color: EmergencyColors.emergencyRed),
            const SizedBox(height: 12),
            Text(
              'Failed to load tasks',
              style: Theme.of(context).emergencyDataText.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: Theme.of(context).emergencyMutedText,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              style: FilledButton.styleFrom(
                backgroundColor: EmergencyColors.emergencyRed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Empty state
class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(icon, size: 48, color: EmergencyColors.onBackgroundMuted),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).emergencyDataText.copyWith(
                fontWeight: FontWeight.w500,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              style: Theme.of(context).emergencyMutedText,
              textAlign: TextAlign.center,
            ),
          ],
        ),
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