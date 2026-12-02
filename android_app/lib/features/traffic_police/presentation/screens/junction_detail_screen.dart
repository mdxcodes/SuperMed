import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_notifier.dart';
import 'package:supermed/features/traffic_police/presentation/screens/blockage_report_screen.dart';
import 'package:supermed/features/traffic_police/presentation/widgets/traffic_widgets.dart';

/// Screen 2 - Junction Details.
///
/// Shows the assigned segment identity, emergency context, clearance state,
/// task history, and the next appropriate action.
class TrafficJunctionDetailScreen extends ConsumerStatefulWidget {
  final String taskId;

  const TrafficJunctionDetailScreen({super.key, required this.taskId});

  @override
  ConsumerState<TrafficJunctionDetailScreen> createState() =>
      _TrafficJunctionDetailScreenState();
}

class _TrafficJunctionDetailScreenState
    extends ConsumerState<TrafficJunctionDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(trafficTaskDetailNotifierProvider(widget.taskId).notifier)
          .load(widget.taskId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trafficTaskDetailNotifierProvider(widget.taskId));
    final notifier =
        ref.read(trafficTaskDetailNotifierProvider(widget.taskId).notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Junction Details'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: state.isSubmitting
                ? null
                : () => notifier.load(widget.taskId),
          ),
        ],
      ),
      body: SafeArea(
        child: _buildBody(context, state, notifier),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    TrafficTaskDetailState state,
    TrafficTaskDetailNotifier notifier,
  ) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.task == null) {
      return ErrorState(
        message: state.error ?? 'Task not found or no longer available.',
        onRetry: () => notifier.load(widget.taskId),
      );
    }

    final task = state.task!;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _JunctionHeader(task: task),
        const SizedBox(height: 16),
        // The next action is placed directly under the junction header so it is
        // immediately obvious without scrolling past supporting detail.
        _ActionSection(
          task: task,
          isSubmitting: state.isSubmitting,
          onAction: (action, {blockageReason, blockageNotes}) =>
              _handleAction(context, notifier, task, action,
                  blockageReason: blockageReason,
                  blockageNotes: blockageNotes),
        ),
        const SizedBox(height: 16),
        _TaskDetailsCard(task: task),
        const SizedBox(height: 16),
        _HistoryCard(task: task),
        if (state.error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: state.error!),
        ],
        const SizedBox(height: 16),
        _Disclaimer(),
      ],
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    TrafficTaskDetailNotifier notifier,
    ClearanceTask task,
    TaskAction action, {
    BlockageReason? blockageReason,
    String? blockageNotes,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    final request = UpdateClearanceTaskRequest(
      newState: action == TaskAction.prepare
          ? 'PREPARING'
          : action == TaskAction.clear
              ? 'CLEARED'
              : action == TaskAction.block
                  ? 'BLOCKED'
                  : 'PASSED',
      blockageReason: blockageReason,
      blockageNotes: blockageNotes,
    );

    try {
      await notifier.submitAction(task.id, request);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(_successMessage(action)),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is EmergencyException ? e.message : AppErrors.unknown,
          ),
          backgroundColor: errorColor,
        ),
      );
    }
  }

  String _successMessage(TaskAction action) {
    switch (action) {
      case TaskAction.prepare:
        return 'Marked as preparing traffic';
      case TaskAction.clear:
        return 'Segment confirmed clear';
      case TaskAction.block:
        return 'Blockage reported';
      case TaskAction.passed:
        return 'Ambulance passage recorded';
    }
  }}

class _JunctionHeader extends StatelessWidget {
  final ClearanceTask task;

  const _JunctionHeader({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TrafficCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.traffic, color: Colors.orange, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.junction?.name ?? task.roadSegmentName ?? 'Segment',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (task.sequenceNumber != null)
                      Text(
                        'Segment ${task.sequenceNumber} of route '
                        '(${task.routePhase == 'TO_HOSPITAL' ? 'to hospital' : 'to patient'})',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.grey[600],
                        ),
                      ),
                  ],
                ),
              ),
              ClearanceStatusChip(status: task.taskStatus),
            ],
          ),
          if (task.junction?.description != null) ...[
            const SizedBox(height: 8),
            Text(
              task.junction!.description!,
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
            ),
          ],
        ],
      ),
    );
  }
}

class _TaskDetailsCard extends StatelessWidget {
  final ClearanceTask task;

  const _TaskDetailsCard({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TrafficCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Assignment Details',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          InfoRow(
            icon: Icons.warning_amber_rounded,
            label: 'Emergency priority',
            value: task.priority ?? 'Unknown',
          ),
          if (task.junction?.approachDirections.isNotEmpty == true)
            InfoRow(
              icon: Icons.navigation_outlined,
              label: 'Approach directions',
              value: task.junction!.approachDirections.join(', '),
            ),
          if (task.ambulanceEtaMinutes != null)
            InfoRow(
              icon: Icons.schedule,
              label: 'Ambulance ETA',
              value: '${task.ambulanceEtaMinutes} minutes',
            ),
          if (task.ambulanceCallSign != null)
            InfoRow(
              icon: Icons.local_shipping_outlined,
              label: 'Ambulance',
              value: task.ambulanceCallSign!,
            ),
          InfoRow(
            icon: Icons.traffic,
            label: 'Signal state (simulated)',
            value: task.junction?.signalState ?? 'Unknown',
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final ClearanceTask task;

  const _HistoryCard({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final events = task.events ?? const [];

    return TrafficCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Task History',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (events.isEmpty)
            Text(
              'No actions recorded yet.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.grey[600],
              ),
            )
          else
            ...events.map(
              (e) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 5),
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Colors.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.eventType.replaceAll('_', ' '),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${e.actorName} • ${e.createdAt}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.error),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

class _ActionSection extends StatelessWidget {
  final ClearanceTask task;
  final bool isSubmitting;
  final Future<void> Function(
    TaskAction action, {
    BlockageReason? blockageReason,
    String? blockageNotes,
  }) onAction;

  const _ActionSection({
    required this.task,
    required this.isSubmitting,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = task.validActions;

    if (actions.isEmpty) {
      return _TerminalNotice(task: task);
    }

    return TrafficCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Next Action',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _nextActionGuidance(task),
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
          ),
          const SizedBox(height: 12),
          if (actions.contains(TaskAction.prepare))
            _ActionButton(
              icon: Icons.construction,
              label: TaskAction.prepare.label,
              color: Colors.blue,
              isSubmitting: isSubmitting,
              onPressed: () => _confirmAction(
                context,
                action: TaskAction.prepare,
                confirmation: TaskAction.prepare.confirmation,
              ),
            ),
          if (actions.contains(TaskAction.clear))
            _ActionButton(
              icon: Icons.check_circle_outline,
              label: TaskAction.clear.label,
              color: Colors.green,
              isSubmitting: isSubmitting,
              onPressed: () => _confirmAction(
                context,
                action: TaskAction.clear,
                confirmation: TaskAction.clear.confirmation,
              ),
            ),
          if (actions.contains(TaskAction.passed))
            _ActionButton(
              icon: Icons.arrow_forward,
              label: TaskAction.passed.label,
              color: Colors.teal,
              isSubmitting: isSubmitting,
              onPressed: () => _confirmAction(
                context,
                action: TaskAction.passed,
                confirmation: TaskAction.passed.confirmation,
              ),
            ),
          if (actions.contains(TaskAction.block))
            _ActionButton(
              icon: Icons.block,
              label: TaskAction.block.label,
              color: theme.colorScheme.error,
              isSubmitting: isSubmitting,
              isOutlined: true,
              onPressed: () => _openBlockageReport(context),
            ),
        ],
      ),
    );
  }

  String _nextActionGuidance(ClearanceTask task) {
    switch (task.taskStatus) {
      case ClearanceTaskStatus.pending:
        return 'Prepare the junction for the approaching ambulance.';
      case ClearanceTaskStatus.preparing:
        return 'When the segment is ready, confirm that it is clear.';
      case ClearanceTaskStatus.cleared:
        return 'Confirmed clear. Record passage once the ambulance has passed.';
      case ClearanceTaskStatus.blocked:
        return 'Reported blocked. Re-prepare once the obstruction is resolved.';
      case ClearanceTaskStatus.cancelled:
      case ClearanceTaskStatus.expired:
        return 'This task is closed. No further action is available.';
    }
  }

  void _confirmAction(
    BuildContext context, {
    required TaskAction action,
    required String confirmation,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(action.label),
        content: Text(confirmation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              onAction(action);
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBlockageReport(BuildContext context) async {
    final result = await Navigator.of(context).push<BlockageReportResult>(
      MaterialPageRoute(
        builder: (_) => BlockageReportScreen(taskId: task.id),
      ),
    );

    if (result != null) {
      await onAction(
        TaskAction.block,
        blockageReason: result.reason,
        blockageNotes: result.notes,
      );
    }
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool isSubmitting;
  final bool isOutlined;
  final VoidCallback onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.isSubmitting,
    required this.onPressed,
    this.isOutlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: double.infinity,
      child: isOutlined
          ? OutlinedButton.icon(
              onPressed: isSubmitting ? null : onPressed,
              icon: const Icon(Icons.block, size: 18),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(label),
              ),
            )
          : FilledButton.icon(
              onPressed: isSubmitting ? null : onPressed,
              style: FilledButton.styleFrom(backgroundColor: color),
              icon: Icon(icon, size: 18),
              label: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(label),
              ),
            ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: child,
    );
  }
}

class _TerminalNotice extends StatelessWidget {
  final ClearanceTask task;

  const _TerminalNotice({required this.task});

  @override
  Widget build(BuildContext context) {
    return TrafficCard(
      padding: const EdgeInsets.all(12),
      borderColor: Colors.grey,
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.grey),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              task.taskStatus == ClearanceTaskStatus.cancelled
                  ? 'This task was cancelled and cannot be reopened.'
                  : 'This task has expired and cannot be reopened.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _Disclaimer extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Text(
      'Signal states are simulated for demonstration. This app does not control '
      'real traffic infrastructure.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Colors.grey[500],
            fontStyle: FontStyle.italic,
          ),
    );
  }
}
