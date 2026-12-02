import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/features/traffic_police/presentation/providers/officer_notifier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_lifecycle_observer.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_notifier.dart';
import 'package:supermed/features/traffic_police/presentation/widgets/traffic_widgets.dart';

/// Screen 1 - Traffic Operations.
///
/// Lists the clearance tasks assigned to the authenticated officer. Only tasks
/// belonging to this officer are shown; officers cannot see city-wide emergencies.
class TrafficOperationsScreen extends ConsumerStatefulWidget {
  const TrafficOperationsScreen({super.key});

  @override
  ConsumerState<TrafficOperationsScreen> createState() =>
      _TrafficOperationsScreenState();
}

class _TrafficOperationsScreenState
    extends ConsumerState<TrafficOperationsScreen> {
  RealtimeNotifier? _realtime;
  RealtimeLifecycleObserver? _lifecycle;

  @override
  void initState() {
    super.initState();
    // Load after the first frame so we can trigger refreshes safely.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(trafficTasksNotifierProvider.notifier).loadTasks();
      ref.read(officerSelfNotifierProvider.notifier).load();

      // Open the realtime session and bridge a reconnect to a throttled
      // foreground location refresh for this officer.
      final realtime = ref.read(realtimeNotifierProvider.notifier);
      _realtime = realtime;
      realtime.connect();
      realtime.onRequestLocationRefresh = () => ref
          .read(officerSelfNotifierProvider.notifier)
          .handleReconnectLocationRefresh();
      realtime.onResync = () => ref
          .read(trafficTasksNotifierProvider.notifier)
          .loadTasks(isRefresh: true);

      // Background suspends the socket; resume reconnects, resubscribes and
      // resynchronises from REST.
      final lifecycle = ref.read(realtimeLifecycleObserverProvider);
      lifecycle.onResumeHandled = () async {
        await realtime.resubscribe(const ['OFFICER']);
        await ref
            .read(trafficTasksNotifierProvider.notifier)
            .loadTasks(isRefresh: true);
      };
      lifecycle.attach();
      _lifecycle = lifecycle;
    });
  }

  @override
  void dispose() {
    // Captured in initState because `ref` is unavailable after unmount.
    _realtime?.onRequestLocationRefresh = null;
    _realtime?.onResync = null;
    _lifecycle?.onResumeHandled = null;
    _lifecycle?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trafficTasksNotifierProvider);
    final notifier = ref.read(trafficTasksNotifierProvider.notifier);

    // Refresh when a task action completed so the list reflects server state.
    ref.listen<TrafficTasksState>(trafficTasksNotifierProvider, (prev, next) {
      if (prev?.flowState == TrafficFlowState.submitting &&
          next.flowState == TrafficFlowState.loaded) {
        // Server state already applied inside the notifier; nothing extra needed.
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Traffic Operations'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: state.isRefreshing
                ? null
                : () => notifier.loadTasks(isRefresh: true),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notifier.loadTasks(isRefresh: true),
        child: _buildBody(context, state, notifier),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    TrafficTasksState state,
    TrafficTasksNotifier notifier,
  ) {
    // Treat the initial idle state as loading so the screen never flashes an
    // empty state before the first request completes.
    if (state.isLoading || state.flowState == TrafficFlowState.idle) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.flowState == TrafficFlowState.error && state.tasks.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.7,
            child: ErrorState(
              message: state.error ?? AppErrors.unknown,
              onRetry: () => notifier.loadTasks(),
            ),
          ),
        ],
      );
    }

    if (state.tasks.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // The duty panel stays visible in the empty state: an off-duty or
          // location-less officer cannot be assigned nearby junctions, so this
          // is exactly when the location action matters most.
          const _DutyLocationCard(),
          const SizedBox(height: 12),
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.7,
            child: EmptyState(
              icon: Icons.traffic_outlined,
              title: 'No Assigned Tasks',
              message: 'You have no active junction clearance tasks. New tasks will appear here when an ambulance route is activated.',
              action: ElevatedButton.icon(
                onPressed: () => notifier.loadTasks(isRefresh: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh'),
              ),
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const _DutyLocationCard(),
        const SizedBox(height: 12),
        _SummaryHeader(state: state),
        const SizedBox(height: 12),
        ...state.activeTasks.map(
          (task) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _TrafficTaskCard(task: task),
          ),
        ),
        if (state.activeTasks.isEmpty) ...[
          const SizedBox(height: 24),
          EmptyState(
            icon: Icons.check_circle_outline,
            title: 'All Caught Up',
            message: 'All your clearance tasks are completed or cancelled.',
          ),
        ],
        const SizedBox(height: 8),
        _StalenessIndicator(lastUpdatedAt: state.lastUpdatedAt),
      ],
    );
  }
}

class _SummaryHeader extends StatelessWidget {
  final TrafficTasksState state;

  const _SummaryHeader({required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = state.blockedTasks.length;

    return TrafficCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${state.activeTasks.length} active task'
                  '${state.activeTasks.length == 1 ? '' : 's'}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  blocked > 0
                      ? '$blocked reported blockage${blocked == 1 ? '' : 's'}'
                      : 'No blockages reported',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: blocked > 0
                        ? theme.colorScheme.error
                        : Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.traffic, size: 36, color: Colors.orange),
        ],
      ),
    );
  }
}

class _DutyLocationCard extends ConsumerWidget {
  const _DutyLocationCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(officerSelfNotifierProvider);
    final notifier = ref.read(officerSelfNotifierProvider.notifier);
    final theme = Theme.of(context);

    // Do not render anything until the officer state is known so the panel does
    // not flash a misleading "off duty" label.
    if (state.flowState == OfficerSelfUiFlowState.idle ||
        state.flowState == OfficerSelfUiFlowState.loading) {
      return const TrafficCard(
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 12),
            Text('Checking duty status...'),
          ],
        ),
      );
    }

    final officer = state.officer;
    final isOnDuty = officer?.isOnDuty ?? false;
    final dutyColor = isOnDuty ? Colors.green : Colors.grey;

    return TrafficCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: dutyColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isOnDuty ? Icons.verified_user : Icons.person_off,
                  color: dutyColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isOnDuty ? 'On Duty' : 'Off Duty',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: dutyColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      officer?.locationSummary ?? 'No location reported yet',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: dutyColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (officer?.hasBaseLocation == true)
                Tooltip(
                  message:
                      'A designated base location is available as fallback',
                  child: Icon(
                    Icons.home_work_outlined,
                    size: 18,
                    color: Colors.grey[600],
                  ),
                ),
            ],
          ),
          if (state.error != null) ...[
            const SizedBox(height: 10),
            _InlineError(message: state.error!),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: state.isSubmittingLocation
                      ? null
                      : () => notifier.reportLocation(setOnDuty: false),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Update Location'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: state.isSubmittingLocation
                      ? null
                      : () {
                          if (isOnDuty) {
                            notifier.setDutyStatus('OFF_DUTY');
                          } else {
                            notifier.reportLocation(setOnDuty: true);
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: isOnDuty ? Colors.grey : Colors.green,
                  ),
                  icon: state.isSubmittingLocation
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.power_settings_new, size: 18),
                  label: Text(isOnDuty ? 'Go Off Duty' : 'Go On Duty'),
                ),
              ),
            ],
          ),
          if (state.permissionPhase == DutyLocationPermissionPhase.denied ||
              state.permissionPhase ==
                  DutyLocationPermissionPhase.deniedForever) ...[
            const SizedBox(height: 8),
            Text(
              state.permissionPhase == DutyLocationPermissionPhase.deniedForever
                  ? 'Location permission is permanently denied. Enable it in system settings to receive nearby assignments.'
                  : 'Location permission denied. Assignments need your duty location.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'On-duty officers are assigned tasks by proximity to each junction.',
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String message;

  const _InlineError({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _TrafficTaskCard extends ConsumerWidget {
  final ClearanceTask task;

  const _TrafficTaskCard({required this.task});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return TrafficCard(
      borderColor: task.taskStatus.isBlocked
          ? theme.colorScheme.error
          : (task.taskStatus == ClearanceTaskStatus.cleared
                ? Colors.green
                : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.displayName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      task.secondaryLabel,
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
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PriorityChip(priority: task.priority),
              _AssignmentSourceChip(task: task),
              if (task.approachDirection != null)
                _InfoPill(
                  icon: Icons.navigation_outlined,
                  label: 'Approach: ${task.approachDirection}',
                ),
              if (task.ambulanceEtaMinutes != null)
                _InfoPill(
                  icon: Icons.schedule,
                  label: 'ETA ${task.ambulanceEtaMinutes} min',
                ),
              if (task.ambulanceCallSign != null)
                _InfoPill(
                  icon: Icons.local_shipping_outlined,
                  label: task.ambulanceCallSign!,
                ),
            ],
          ),
          if (task.taskStatus.isBlocked) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.blockageReasonLabel ?? 'Blockage reported',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (task.blockageNotes != null &&
                      task.blockageNotes!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(task.blockageNotes!, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    context.push('/traffic/junction/${task.id}');
                  },
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    task.taskStatus.isTerminal ? 'View Details' : 'Manage Task',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Small chip explaining how the task was assigned, so the officer can tell an
/// automatic proximity assignment from an admin manual assignment.
class _AssignmentSourceChip extends StatelessWidget {
  final ClearanceTask task;

  const _AssignmentSourceChip({required this.task});

  @override
  Widget build(BuildContext context) {
    final method = task.assignmentMethod;
    if (method == null) return const SizedBox.shrink();

    final label = switch (method) {
      AssignmentMethod.currentLocation => 'Auto: current location',
      AssignmentMethod.baseLocation => 'Auto: base location',
      AssignmentMethod.manual => 'Manual: Admin',
      AssignmentMethod.unassigned => 'Awaiting assignment',
    };

    final color = switch (method) {
      AssignmentMethod.currentLocation => Colors.blue,
      AssignmentMethod.baseLocation => Colors.orange,
      AssignmentMethod.manual => Colors.purple,
      AssignmentMethod.unassigned => Colors.grey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: Colors.grey[700]),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _StalenessIndicator extends StatelessWidget {
  final DateTime? lastUpdatedAt;

  const _StalenessIndicator({this.lastUpdatedAt});

  @override
  Widget build(BuildContext context) {
    if (lastUpdatedAt == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final diff = DateTime.now().difference(lastUpdatedAt!);

    String label;
    if (diff.inSeconds < 60) {
      label = 'Updated just now';
    } else if (diff.inMinutes < 60) {
      label = 'Updated ${diff.inMinutes} min ago';
    } else {
      label = 'Updated ${diff.inHours} h ago';
    }

    return Center(
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[500]),
      ),
    );
  }
}
