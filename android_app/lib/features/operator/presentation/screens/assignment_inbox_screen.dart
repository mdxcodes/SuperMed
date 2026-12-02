import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/operator_models.dart';
import 'package:supermed/features/operator/presentation/providers/operator_notifier.dart';
import 'package:supermed/core/widgets/common_widgets.dart';

class OperatorAssignmentInboxScreen extends ConsumerWidget {
  const OperatorAssignmentInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(operatorNotifierProvider);
    final notifier = ref.read(operatorNotifierProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Assignments'),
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
        child: RefreshIndicator(
          onRefresh: () => notifier.loadAssignment(isRefresh: true),
          child: _buildBody(context, state, notifier),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    OperatorState state,
    OperatorNotifier notifier,
  ) {
    if (state.isLoading && state.currentAssignment == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null && state.currentAssignment == null) {
      return ErrorState(
        message: state.error!,
        onRetry: () => notifier.loadAssignment(),
      );
    }

    if (state.currentAssignment == null) {
      return EmptyState(
        icon: Icons.assignment_outlined,
        title: 'No Assignment',
        message: 'You have no active or pending assignments at this time.',
        action: FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh'),
          onPressed: () => notifier.loadAssignment(),
        ),
      );
    }

    final assignment = state.currentAssignment!;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AssignmentCard(assignment: assignment),
          const SizedBox(height: 16),
          if (assignment.assignmentStatus == AssignmentStatus.pending) ...[
            FilledButton.icon(
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('View & Accept Assignment'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: Theme.of(context).colorScheme.primary,
              ),
              onPressed: state.isAccepting
                  ? null
                  : () {
                      context.push('/operator/assignment/${assignment.id}');
                    },
            ),
            const SizedBox(height: 12),
          ] else if (assignment.currentTripState != null &&
              assignment.currentTripState!.isActive) ...[
            FilledButton.icon(
              icon: const Icon(Icons.directions_car),
              label: const Text('Active Trip'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: Theme.of(context).colorScheme.primary,
              ),
              onPressed: () {
                context.push('/operator/trip/${assignment.id}');
              },
            ),
            const SizedBox(height: 12),
          ],
          if (assignment.assignmentStatus == AssignmentStatus.accepted &&
              (assignment.currentTripState == null ||
                  assignment.currentTripState == TripState.accepted)) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.directions_car_outlined),
              label: const Text('Start Trip'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              onPressed: () {
                context.push('/operator/trip/${assignment.id}');
              },
            ),
            const SizedBox(height: 12),
          ],
          if (state.isRefreshing)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  final OperatorAssignment assignment;

  const _AssignmentCard({required this.assignment});

  @override
  Widget build(BuildContext context) {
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
            const SizedBox(height: 20),
            _InfoRow(
              icon: Icons.location_on_outlined,
              label: 'Pickup Location',
              value: assignment.pickupLocation.address ?? 'Unknown location',
            ),
            const SizedBox(height: 12),
            if (assignment.hospitalLocation != null) ...[
              _InfoRow(
                icon: Icons.local_hospital_outlined,
                label: 'Destination',
                value:
                    assignment.hospitalLocation!.address ?? 'Unknown hospital',
              ),
              const SizedBox(height: 12),
            ],
            _InfoRow(
              icon: Icons.access_time_outlined,
              label: 'Assigned',
              value: _formatDateTime(assignment.assignedAt),
            ),
            const SizedBox(height: 12),
            if (assignment.estimatedArrivalMinutes != null) ...[
              _InfoRow(
                icon: Icons.timer_outlined,
                label: 'Estimated Arrival',
                value: '${assignment.estimatedArrivalMinutes} min',
                valueStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 12),
            ],
            _InfoRow(
              icon: Icons.local_shipping_outlined,
              label: 'Ambulance',
              value:
                  '${assignment.ambulance.callSign} (${assignment.ambulance.type.displayName})',
            ),
            if (assignment.ambulance.providerName != null) ...[
              const SizedBox(height: 12),
              _InfoRow(
                icon: Icons.business_outlined,
                label: 'Provider',
                value: assignment.ambulance.providerName!,
              ),
            ],
          ],
        ),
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
