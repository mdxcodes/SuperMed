import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/features/operator/presentation/providers/operator_notifier.dart';
import 'package:supermed/core/widgets/common_widgets.dart';

class OperatorAssignmentDetailScreen extends ConsumerWidget {
  final String assignmentId;

  const OperatorAssignmentDetailScreen({super.key, required this.assignmentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(operatorNotifierProvider);
    final notifier = ref.read(operatorNotifierProvider.notifier);
    final assignment = state.currentAssignment;

    if (assignment == null || assignment.id != assignmentId) {
      return Scaffold(
        appBar: AppBar(title: const Text('Assignment Details')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Assignment Details'),
        actions: [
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, assignment),
              const SizedBox(height: 16),
              _buildPatientInfo(context, assignment),
              const SizedBox(height: 16),
              _buildLocationInfo(context, assignment),
              const SizedBox(height: 16),
              _buildAmbulanceInfo(context, assignment),
              const SizedBox(height: 16),
              if (assignment.notes != null && assignment.notes!.isNotEmpty) ...[
                _buildNotes(context, assignment),
                const SizedBox(height: 16),
              ],
              _buildActionButtons(context, assignment, state, notifier),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, OperatorAssignment assignment) {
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
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _getPriorityColor(assignment.priority)
                        .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _getPriorityColor(assignment.priority),
                    ),
                  ),
                  child: Icon(
                    Icons.emergency_outlined,
                    color: _getPriorityColor(assignment.priority),
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assignment.emergencyType.displayName,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          PriorityIndicator(
                            priority: _priorityToInt(assignment.priority),
                          ),
                          const SizedBox(width: 8),
                          _StatusChip(status: assignment.assignmentStatus),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.badge_outlined,
              label: 'Emergency ID',
              value: assignment.emergencyId,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.assignment_outlined,
              label: 'Assignment ID',
              value: assignment.id,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.access_time_outlined,
              label: 'Assigned At',
              value: _formatDateTime(assignment.assignedAt),
            ),
            if (assignment.acceptedAt != null) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.check_circle_outline,
                label: 'Accepted At',
                value: _formatDateTime(assignment.acceptedAt!),
              ),
            ],
            if (assignment.currentTripState != null) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.directions_outlined,
                label: 'Trip State',
                value: assignment.currentTripState!.displayName,
                valueStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: _getTripStateColor(assignment.currentTripState!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPatientInfo(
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
                  'Patient Information',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.badge_outlined,
              label: 'Patient ID',
              value: assignment.patientId,
            ),
            const SizedBox(height: 12),
            if (assignment.patientPhone != null &&
                assignment.patientPhone!.isNotEmpty) ...[
              _InfoRow(
                icon: Icons.phone_outlined,
                label: 'Patient Phone',
                value: assignment.patientPhone!,
              ),
              const SizedBox(height: 12),
            ],
            if (assignment.callerPhone != null &&
                assignment.callerPhone!.isNotEmpty) ...[
              _InfoRow(
                icon: Icons.call_outlined,
                label: 'Caller Phone',
                value: assignment.callerPhone!,
              ),
              const SizedBox(height: 12),
            ],
            const Divider(height: 24),
            Text(
              'Condition Assessment',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.psychology_outlined,
              label: 'Consciousness',
              value: assignment.patientAssessment.consciousness.displayName,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.air_outlined,
              label: 'Breathing',
              value: assignment.patientAssessment.breathing.displayName,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.bloodtype_outlined,
              label: 'Bleeding',
              value: assignment.patientAssessment.bleeding.displayName,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.person_outline,
              label: 'Age Group',
              value: assignment.patientAssessment.ageGroup.displayName,
            ),
            if (assignment.patientAssessment.additionalNotes != null &&
                assignment.patientAssessment.additionalNotes!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.note_outlined,
                label: 'Additional Notes',
                value: assignment.patientAssessment.additionalNotes!,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLocationInfo(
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
                  Icons.location_on_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Locations',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.my_location,
              label: 'Pickup Address',
              value: assignment.pickupLocation.address ?? 'Unknown',
            ),
            if (assignment.pickupLocation.landmark != null &&
                assignment.pickupLocation.landmark!.isNotEmpty) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.place_outlined,
                label: 'Near',
                value: assignment.pickupLocation.landmark!,
              ),
            ],
            if (assignment.hospitalLocation != null) ...[
              const SizedBox(height: 12),
              const Divider(height: 24),
              _InfoRow(
                icon: Icons.local_hospital_outlined,
                label: 'Hospital/Destination',
                value: assignment.hospitalLocation!.address ?? 'Unknown',
              ),
              if (assignment.hospitalLocation!.landmark != null &&
                  assignment.hospitalLocation!.landmark!.isNotEmpty) ...[
                const SizedBox(height: 12),
                _InfoRow(
                  icon: Icons.place_outlined,
                  label: 'Near',
                  value: assignment.hospitalLocation!.landmark!,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAmbulanceInfo(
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
                  Icons.local_shipping_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Ambulance Details',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.confirmation_number_outlined,
              label: 'Call Sign',
              value: assignment.ambulance.callSign,
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.category_outlined,
              label: 'Type',
              value: assignment.ambulance.type.displayName,
            ),
            if (assignment.ambulance.providerName != null) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.business_outlined,
                label: 'Provider',
                value: assignment.ambulance.providerName!,
              ),
            ],
            if (assignment.ambulance.capabilities.isNotEmpty) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.verified_outlined,
                label: 'Capabilities',
                value: assignment.ambulance.capabilities.join(', '),
              ),
            ],
            if (assignment.estimatedArrivalMinutes != null) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.timer_outlined,
                label: 'Estimated Arrival',
                value: '${assignment.estimatedArrivalMinutes} minutes',
                valueStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNotes(BuildContext context, OperatorAssignment assignment) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.note_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Notes',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              assignment.notes!,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(
    BuildContext context,
    OperatorAssignment assignment,
    OperatorState state,
    OperatorNotifier notifier,
  ) {
    if (assignment.assignmentStatus == AssignmentStatus.pending) {
      return FilledButton.icon(
        icon: state.isAccepting
            ? const SizedBox(
                height: 24,
                width: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.check_circle_outline),
        label: Text(state.isAccepting ? 'Accepting...' : 'Accept Assignment'),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 18),
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        onPressed: state.isAccepting
            ? null
            : () async {
                try {
                  await notifier.acceptAssignment(assignmentId);
                  if (context.mounted) {
                    context.go('/operator/trip/$assignmentId');
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(e.toString())));
                  }
                }
              },
      );
    }

    if (assignment.currentTripState != null &&
        assignment.currentTripState!.isActive) {
      return FilledButton.icon(
        icon: const Icon(Icons.directions_car),
        label: const Text('Continue Trip'),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 18),
          backgroundColor: Theme.of(context).colorScheme.primary,
        ),
        onPressed: () {
          context.push('/operator/trip/$assignmentId');
        },
      );
    }

    if (assignment.assignmentStatus == AssignmentStatus.accepted &&
        (assignment.currentTripState == null ||
            assignment.currentTripState == TripState.accepted)) {
      return FilledButton.icon(
        icon: const Icon(Icons.directions_car_outlined),
        label: const Text('Start Trip'),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 18),
          backgroundColor: Theme.of(context).colorScheme.primary,
        ),
        onPressed: () {
          context.push('/operator/trip/$assignmentId');
        },
      );
    }

    if (assignment.assignmentStatus == AssignmentStatus.cancelled ||
        assignment.assignmentStatus == AssignmentStatus.expired ||
        assignment.assignmentStatus == AssignmentStatus.rejected) {
      return OutlinedButton.icon(
        icon: const Icon(Icons.refresh),
        label: const Text('Refresh Assignments'),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 18),
        ),
        onPressed: () => notifier.loadAssignment(),
      );
    }

    return const SizedBox.shrink();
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

  String _formatDateTime(DateTime dateTime) {
    return '${dateTime.day}/${dateTime.month}/${dateTime.year} ${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }
}

class _StatusChip extends StatelessWidget {
  final AssignmentStatus status;

  const _StatusChip({required this.status});

  Color _getColor(BuildContext context) {
    switch (status) {
      case AssignmentStatus.pending:
        return Colors.orange;
      case AssignmentStatus.accepted:
        return Colors.blue;
      case AssignmentStatus.expired:
        return Colors.grey;
      case AssignmentStatus.rejected:
        return Colors.red;
      case AssignmentStatus.cancelled:
        return Colors.red;
      case AssignmentStatus.reassigned:
        return Colors.purple;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _getColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Text(
        status.displayName,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 11,
        ),
      ),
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
