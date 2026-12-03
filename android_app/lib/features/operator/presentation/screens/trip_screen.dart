import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/core/location/simulated_location_service.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/features/operator/data/datasources/operator_location_remote_data_source.dart';
import 'package:supermed/features/operator/data/services/operator_location_tracker.dart';
import 'package:supermed/features/operator/presentation/providers/operator_notifier.dart';
import 'package:supermed/features/operator/presentation/widgets/corridor_status_card.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

/// The active-trip location tracker for this screen.
///
/// Created per screen so its lifetime is exactly the screen's: streaming and
/// uploads stop when the operator leaves the trip or the trip ends.
final operatorLocationTrackerProvider = Provider<OperatorLocationTracker>((
  ref,
) {
  final apiClient = ref.watch(apiClientProvider);
  return OperatorLocationTracker(
    remote: OperatorLocationRemoteDataSource(apiClient),
    locationService: AppConfig.demoMode
        ? SimulatedLocationService()
        : const LocationService(),
  );
});

class OperatorTripScreen extends ConsumerStatefulWidget {
  final String assignmentId;

  const OperatorTripScreen({super.key, required this.assignmentId});

  @override
  ConsumerState<OperatorTripScreen> createState() => _OperatorTripScreenState();
}

class _OperatorTripScreenState extends ConsumerState<OperatorTripScreen> {
  /// Resolved once tracking begins and reused in `dispose`, where `ref` is no
  /// longer usable.
  OperatorLocationTracker? _tracker;

  TrackingStatus _trackingStatus = const TrackingStatus();
  bool _trackingStarted = false;

  @override
  void dispose() {
    // The tracker is owned by the provider, so it is not disposed here, but
    // this screen must stop reporting its position the moment it goes away.
    // Reading it through `ref` here would throw, because the element is already
    // unmounting, so the reference captured while tracking is used instead.
    _tracker?.stopByUser();
    super.dispose();
  }

  /// Starts location reporting once, for an actively running trip.
  ///
  /// Guarded on the trip being live so navigating to a completed or cancelled
  /// trip never begins a GPS session.
  void _ensureTracking(TripState tripState, bool isCompleted) {
    if (_trackingStarted || isCompleted) return;
    _trackingStarted = true;

    final tracker = ref.read(operatorLocationTrackerProvider);
    _tracker = tracker;
    tracker.statusStream.listen((status) {
      if (!mounted) return;
      setState(() => _trackingStatus = status);
    });
    tracker.start(
      purposeText:
          'Your position is shared while this trip is active so dispatch and '
          'administrators can see the ambulance move. It stops when the trip ends.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(operatorNotifierProvider);
    final notifier = ref.read(operatorNotifierProvider.notifier);
    final assignment = state.currentAssignment;

    if (assignment == null || assignment.id != widget.assignmentId) {
      return Scaffold(
        appBar: AppBar(title: const Text('Active Trip')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final tripState = assignment.currentTripState ?? TripState.accepted;
    final nextState = tripState.nextState;
    final isCompleted = tripState.isCompletedOrCancelled;

    _ensureTracking(tripState, isCompleted);

    return Scaffold(
      appBar: AppBar(
        title: Text('Trip: ${assignment.ambulance.callSign}'),
        automaticallyImplyLeading: !isCompleted,
        actions: [
         TextButton.icon(
           onPressed: () {
             setState(() {
               AppConfig.demoMode = !AppConfig.demoMode;
               _tracker?.stopByUser();
               _trackingStarted = false;
             });
             ref.invalidate(operatorLocationTrackerProvider);
             ScaffoldMessenger.of(context).showSnackBar(
               SnackBar(
                 content: Text(
                   AppConfig.demoMode
                       ? "Simulate Drive ON (moving along Indore route)"
                       : "Live Phone GPS ON",
                 ),
                 duration: const Duration(seconds: 2),
               ),
             );
           },
           icon: Icon(
             AppConfig.demoMode ? Icons.play_circle_fill : Icons.gps_fixed,
             color: AppConfig.demoMode ? Colors.greenAccent : Colors.orangeAccent,
             size: 18,
           ),
           label: Text(
             AppConfig.demoMode ? "Simulate Drive" : "Live GPS",
             style: TextStyle(
               color: AppConfig.demoMode ? Colors.greenAccent : Colors.orangeAccent,
               fontWeight: FontWeight.bold,
               fontSize: 12,
             ),
           ),
         ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading
                ? null
                : () => notifier.loadAssignment(isRefresh: true),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: SafeArea(
        // Scrollable because the trip body now carries the header, the tracking
        // status, patient card, location card, corridor card and the action
        // buttons, which together exceed a phone viewport.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, assignment, tripState),
              const SizedBox(height: 16),
              _buildTrackingCard(context, _trackingStatus),
              const SizedBox(height: 16),
              _buildPatientCard(context, assignment),
              const SizedBox(height: 16),
              _buildLocationCard(context, assignment, tripState),
              if (!isCompleted) ...[
                const SizedBox(height: 16),
                const CorridorStatusCard(),
              ],
              const SizedBox(height: 24),
              if (!isCompleted) ...[
                _buildPrimaryAction(
                  context,
                  assignment,
                  tripState,
                  nextState,
                  state,
                  notifier,
                ),
                const SizedBox(height: 12),
              ],
              _buildSecondaryActions(
                context,
                assignment,
                tripState,
                state,
                notifier,
              ),
              if (state.isLoading || state.isUpdatingTrip)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Visible status for active-trip location reporting.
  ///
  /// Every state the tracker can report has an explicit, worded rendering, so
  /// the operator is never left guessing whether their position is being sent:
  /// tracking, blocked (permission), GPS off, retrying after a failure, or
  /// stopped because the trip ended. Colour is never the only signal.
  Widget _buildTrackingCard(BuildContext context, TrackingStatus status) {
    final theme = Theme.of(context);

    final (IconData icon, int accent, String headline, String? detail) =
        _describeTracking(status);

    if (headline.isEmpty) return const SizedBox.shrink();

    return Card(
      color: Color(accent).withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Color(accent).withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: Color(accent)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headline,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: Color(accent),
                    ),
                  ),
                ),
                if (status.isTracking && _trackingStarted)
                  Text(
                    status.lastAccepted != null ? 'Sending' : 'Starting',
                    style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                  ),
              ],
            ),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(detail, style: theme.textTheme.bodySmall),
            ],
            if (status.lastAccepted != null) ...[
              const SizedBox(height: 6),
              Text(
                'Position accepted · ${_formatClock(_parseTimestamp(status.lastAccepted!.locationUpdatedAt))}',
                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Maps tracker state onto presentable words.
  ///
  /// Returns an empty headline when there is nothing meaningful to say, so the
  /// card collapses rather than showing an empty box.
  (IconData, int, String, String?) _describeTracking(TrackingStatus status) {
    if (status.isTracking) {
      if (status.hasRecentFailure) {
        return (
          Icons.cloud_off_outlined,
          0xFFEF6C00,
          'Position upload failing',
          'Retrying automatically. Your position will be sent when the '
              'connection returns.${status.hasPendingRetry ? ' A fix is waiting.' : ''}',
        );
      }
      return (
        Icons.location_on_outlined,
        0xFF2E7D32,
        'Sharing your position',
        'Dispatch and administrators can see this ambulance move while the trip '
            'is active. It stops when the trip ends.',
      );
    }

    switch (status.stoppedReason) {
      case TrackingStopReason.permissionDenied:
        return (
          Icons.location_disabled_outlined,
          0xFFD32F2F,
          'Location permission denied',
          'Grant location access so dispatch can see this ambulance. Your trip '
              'continues without it.',
        );
      case TrackingStopReason.permissionDeniedForever:
        return (
          Icons.location_disabled_outlined,
          0xFFD32F2F,
          'Location permission permanently denied',
          'Enable location access in system settings to report your position.',
        );
      case TrackingStopReason.serviceDisabled:
        return (
          Icons.location_disabled_outlined,
          0xFFD32F2F,
          'Device location is turned off',
          'Turn on location services to report your position.',
        );
      case TrackingStopReason.tripIneligible:
        return (
          Icons.pause_circle_outline,
          0xFF9E9E9E,
          'Position sharing stopped',
          'This trip is no longer active, so location reporting has ended.',
        );
      case TrackingStopReason.stoppedByUser:
        return (
          Icons.pause_circle_outline,
          0xFF9E9E9E,
          'Position sharing stopped',
          null,
        );
      case TrackingStopReason.streamError:
      case null:
        break;
    }

    // Default when tracking has not yet reported a state worth showing.
    return (
      Icons.location_on_outlined,
      0xFF2E7D32,
      'Sharing your position',
      'Starting location reporting…',
    );
  }

  static DateTime _parseTimestamp(String? iso) {
    final parsed = iso == null ? null : DateTime.tryParse(iso);
    return parsed?.toLocal() ?? DateTime.now();
  }

  static String _formatClock(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}';
  }

  Widget _buildHeader(
    BuildContext context,
    OperatorAssignment assignment,
    TripState tripState,
  ) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _getTripStateColor(tripState).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _getTripStateColor(tripState)),
                  ),
                  child: Icon(
                    _getTripStateIcon(tripState),
                    color: _getTripStateColor(tripState),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tripState.displayName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: _getTripStateColor(tripState),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        assignment.emergencyType.displayName,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
                PriorityIndicator(
                  priority: _priorityToInt(assignment.priority),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _InfoStat(
                    icon: Icons.local_shipping_outlined,
                    label: 'Ambulance',
                    value: assignment.ambulance.callSign,
                  ),
                ),
                Container(height: 60, width: 1, color: Colors.grey[300]),
                Expanded(
                  child: _InfoStat(
                    icon: Icons.timer_outlined,
                    label: 'ETA',
                    value: assignment.estimatedArrivalMinutes != null
                        ? '${assignment.estimatedArrivalMinutes} min'
                        : '--',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPatientCard(
    BuildContext context,
    OperatorAssignment assignment,
  ) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.person_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Patient',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _ConditionChip(
                    icon: Icons.psychology_outlined,
                    label: 'Conscious',
                    value:
                        assignment.patientAssessment.consciousness.displayName,
                    color: _getConditionColor(
                      assignment.patientAssessment.consciousness,
                    ),
                  ),
                ),
                Expanded(
                  child: _ConditionChip(
                    icon: Icons.air_outlined,
                    label: 'Breathing',
                    value: assignment.patientAssessment.breathing.displayName,
                    color: _getConditionColor(
                      assignment.patientAssessment.breathing,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _ConditionChip(
                    icon: Icons.bloodtype_outlined,
                    label: 'Bleeding',
                    value: assignment.patientAssessment.bleeding.displayName,
                    color: _getConditionColor(
                      assignment.patientAssessment.bleeding,
                    ),
                  ),
                ),
                Expanded(
                  child: _ConditionChip(
                    icon: Icons.person_outline,
                    label: 'Age',
                    value: assignment.patientAssessment.ageGroup.displayName,
                    color: Colors.blue,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationCard(
    BuildContext context,
    OperatorAssignment assignment,
    TripState tripState,
  ) {
    final showPickup =
        tripState == TripState.accepted ||
        tripState == TripState.enRouteToPatient ||
        tripState == TripState.patientReached;

    final location = showPickup
        ? assignment.pickupLocation
        : assignment.hospitalLocation;
    final label = showPickup ? 'Pickup Location' : 'Hospital Destination';

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  showPickup
                      ? Icons.my_location
                      : Icons.local_hospital_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.location_on_outlined,
              label: 'Address',
              value: location?.address ?? 'Unknown',
            ),
            if (location?.landmark != null &&
                location!.landmark!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.place_outlined,
                label: 'Near',
                value: location.landmark!,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryAction(
    BuildContext context,
    OperatorAssignment assignment,
    TripState currentState,
    TripState? nextState,
    OperatorState state,
    OperatorNotifier notifier,
  ) {
    if (nextState == null) return const SizedBox.shrink();

    final actionLabel = currentState.actionLabel;

    return FilledButton.icon(
      icon: state.isUpdatingTrip
          ? const SizedBox(
              height: 24,
              width: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(_getTripStateIcon(nextState)),
      label: Text(state.isUpdatingTrip ? 'Processing...' : actionLabel),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 18),
        backgroundColor: _getActionColor(currentState),
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      onPressed: state.isUpdatingTrip
          ? null
          : () async {
              try {
                await notifier.updateTripState(widget.assignmentId, nextState);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
    );
  }

  Widget _buildSecondaryActions(
    BuildContext context,
    OperatorAssignment assignment,
    TripState tripState,
    OperatorState state,
    OperatorNotifier notifier,
  ) {
    if (tripState == TripState.assigned) {
      return OutlinedButton.icon(
        icon: const Icon(Icons.cancel_outlined),
        label: const Text('Cancel Assignment'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          foregroundColor: Colors.red,
          side: const BorderSide(color: Colors.red),
        ),
        onPressed: () =>
            _showCancelDialog(context, notifier, widget.assignmentId),
      );
    }

    return OutlinedButton.icon(
      icon: const Icon(Icons.cancel_outlined),
      label: const Text('Cancel Trip'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        foregroundColor: Colors.red,
        side: const BorderSide(color: Colors.red),
      ),
      onPressed: () =>
          _showCancelDialog(context, notifier, widget.assignmentId),
    );
  }

  void _showCancelDialog(
    BuildContext context,
    OperatorNotifier notifier,
    String assignmentId,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel Trip?'),
        content: const Text(
          'Are you sure you want to cancel this trip? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('No, Continue'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.of(context).pop();
              try {
                await notifier.updateTripState(
                  widget.assignmentId,
                  TripState.cancelled,
                );
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );
  }

  Color _getPriorityColor(EmergencyPriority priority) {
    switch (priority) {
      case EmergencyPriority.p1:
        return const Color(0xFFD32F2F);
      case EmergencyPriority.p2:
        return const Color(0xFFF57C00);
      case EmergencyPriority.p3:
        return const Color(0xFF1565C0);
    }
  }

  int _priorityToInt(EmergencyPriority priority) {
    switch (priority) {
      case EmergencyPriority.p1:
        return 1;
      case EmergencyPriority.p2:
        return 2;
      case EmergencyPriority.p3:
        return 3;
    }
  }

  Color _getTripStateColor(TripState state) {
    switch (state) {
      case TripState.assigned:
      case TripState.accepted:
        return Colors.blue;
      case TripState.enRouteToPatient:
      case TripState.patientReached:
      case TripState.patientOnboard:
      case TripState.enRouteToHospital:
        return Colors.orange;
      case TripState.arrivedAtHospital:
        return Colors.green;
      case TripState.completed:
        return Colors.green;
      case TripState.cancelled:
        return Colors.red;
    }
  }

  IconData _getTripStateIcon(TripState state) {
    switch (state) {
      case TripState.assigned:
      case TripState.accepted:
        return Icons.assignment_outlined;
      case TripState.enRouteToPatient:
        return Icons.directions_car_outlined;
      case TripState.patientReached:
        return Icons.location_on_outlined;
      case TripState.patientOnboard:
        return Icons.person_add_outlined;
      case TripState.enRouteToHospital:
        return Icons.local_hospital_outlined;
      case TripState.arrivedAtHospital:
        return Icons.check_circle_outline;
      case TripState.completed:
        return Icons.check_circle;
      case TripState.cancelled:
        return Icons.cancel_outlined;
    }
  }

  Color _getConditionColor(dynamic value) {
    if (value is ConsciousnessLevel) {
      switch (value) {
        case ConsciousnessLevel.yes:
          return Colors.green;
        case ConsciousnessLevel.no:
          return Colors.red;
        case ConsciousnessLevel.unknown:
          return Colors.orange;
      }
    }
    if (value is BreathingStatus) {
      switch (value) {
        case BreathingStatus.normal:
          return Colors.green;
        case BreathingStatus.difficulty:
          return Colors.orange;
        case BreathingStatus.notBreathing:
          return Colors.red;
        case BreathingStatus.unknown:
          return Colors.orange;
      }
    }
    if (value is BleedingSeverity) {
      switch (value) {
        case BleedingSeverity.none:
          return Colors.green;
        case BleedingSeverity.minor:
          return Colors.orange;
        case BleedingSeverity.severe:
          return Colors.red;
        case BleedingSeverity.unknown:
          return Colors.orange;
      }
    }
    return Colors.blue;
  }

  Color _getActionColor(TripState state) {
    switch (state) {
      case TripState.assigned:
        return Colors.green;
      case TripState.accepted:
      case TripState.enRouteToPatient:
      case TripState.patientReached:
      case TripState.patientOnboard:
      case TripState.enRouteToHospital:
        return Colors.blue;
      case TripState.arrivedAtHospital:
        return Colors.green;
      case TripState.completed:
      case TripState.cancelled:
        return Colors.grey;
    }
  }
}

class _ConditionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _ConditionChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: Colors.grey[600]),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600, color: color),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _InfoStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoStat({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, size: 24, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Colors.grey[600]),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final TextStyle? valueStyle;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueStyle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Colors.grey[600]),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: Colors.grey[600]),
              ),
              Text(
                value,
                style:
                    valueStyle ??
                    Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
