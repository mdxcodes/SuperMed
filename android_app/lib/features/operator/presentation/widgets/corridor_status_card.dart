import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';
import 'package:supermed/features/traffic_police/presentation/providers/traffic_notifier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_notifier.dart';
import 'package:supermed/features/realtime/presentation/providers/realtime_lifecycle_observer.dart';

/// Operator-facing panel showing the next actionable corridor information.
///
/// Displays only the next useful piece: the next junction, its police
/// clearance status and the ETA when the backend provides one. When a segment
/// is blocked it states the obstruction and that dispatch/control coordination
/// is required - it never fabricates a replacement route.
class CorridorStatusCard extends ConsumerStatefulWidget {
  const CorridorStatusCard({super.key});

  @override
  ConsumerState<CorridorStatusCard> createState() => _CorridorStatusCardState();
}

class _CorridorStatusCardState extends ConsumerState<CorridorStatusCard> {
  RealtimeNotifier? _realtime;
  RealtimeLifecycleObserver? _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(operatorCorridorNotifierProvider.notifier).load();

      // Open the realtime session for this trip. Corridor events reach the
      // corridor notifier directly; only reconnection triggers a resync.
      final realtime = ref.read(realtimeNotifierProvider.notifier);
      _realtime = realtime;
      realtime.connect();
      realtime.onResync = () =>
          ref.read(operatorCorridorNotifierProvider.notifier)
              .load(isRefresh: true);

      // Background suspends the socket; resume reconnects, resubscribes and
      // resynchronises the corridor from REST.
      final lifecycle = ref.read(realtimeLifecycleObserverProvider);
      lifecycle.onResumeHandled = () async {
        await realtime.resubscribe(const ['OPERATOR']);
        await ref
            .read(operatorCorridorNotifierProvider.notifier)
            .load(isRefresh: true);
      };
      lifecycle.attach();
      _lifecycle = lifecycle;
    });
  }

  @override
  void dispose() {
    // Captured in initState because `ref` is unavailable after unmount.
    _realtime?.onResync = null;
    _lifecycle?.onResumeHandled = null;
    _lifecycle?.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(operatorCorridorNotifierProvider);
    final notifier = ref.read(operatorCorridorNotifierProvider.notifier);

    if (state.flowState == CorridorFlowState.loading && state.status == null) {
      return _CorridorShell(
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final status = state.status;

    if (status == null || !status.hasCorridor) {
      return const SizedBox.shrink();
    }

    if (status.hasBlockedSegments) {
      return _CorridorShell(
        borderColor: Theme.of(context).colorScheme.error,
        onRefresh: state.isRefreshing ? null : () => notifier.load(isRefresh: true),
        child: _BlockedContent(
          status: status,
          isRefreshing: state.isRefreshing,
        ),
      );
    }

    final next = status.nextSegment;
    if (next == null) {
      return _CorridorShell(
        onRefresh: state.isRefreshing ? null : () => notifier.load(isRefresh: true),
        child: _ClearedContent(
          status: status,
          isRefreshing: state.isRefreshing,
        ),
      );
    }

    return _CorridorShell(
      onRefresh: state.isRefreshing ? null : () => notifier.load(isRefresh: true),
      child: _NextSegmentContent(
        segment: next,
        phase: status.phase,
        isRefreshing: state.isRefreshing,
      ),
    );
  }
}

class _CorridorShell extends StatelessWidget {
  final Widget child;
  final Color? borderColor;
  final VoidCallback? onRefresh;

  const _CorridorShell({
    required this.child,
    this.borderColor,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: borderColor != null
            ? BorderSide(color: borderColor!, width: 1.5)
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.route_outlined, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Green Corridor',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (onRefresh != null)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      iconSize: 16,
                      tooltip: 'Refresh corridor status',
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _NextSegmentContent extends StatelessWidget {
  final RouteSegmentSummary segment;
  final RoutePhase? phase;
  final bool isRefreshing;

  const _NextSegmentContent({
    required this.segment,
    required this.phase,
    required this.isRefreshing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clearanceLabel = _clearanceLabel(segment.clearanceState);
    final clearanceColor = _clearanceColor(context, segment.clearanceState);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'NEXT JUNCTION',
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.grey[600],
            letterSpacing: 0.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          segment.displayName,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (phase != null || segment.approachDirection != null) ...[
          const SizedBox(height: 4),
          Text(
            [
              if (phase != null) phase!.displayName,
              if (segment.approachDirection != null)
                'Approach: ${segment.approachDirection}',
            ].join(' • '),
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
          ),
        ],
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'POLICE STATUS',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.grey[600],
                      letterSpacing: 0.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    clearanceLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: clearanceColor,
                    ),
                  ),
                ],
              ),
            ),
            if (segment.ambulanceEtaMinutes != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'ETA',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.grey[600],
                      letterSpacing: 0.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${segment.ambulanceEtaMinutes} min',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _ClearedContent extends StatelessWidget {
  final OperatorCorridorStatus status;
  final bool isRefreshing;

  const _ClearedContent({required this.status, required this.isRefreshing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        const Icon(Icons.check_circle, color: Colors.green, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'All junctions cleared',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'No pending clearance tasks on this phase.',
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BlockedContent extends StatelessWidget {
  final OperatorCorridorStatus status;
  final bool isRefreshing;

  const _BlockedContent({required this.status, required this.isRefreshing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blocked = status.blockedSegments;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                color: theme.colorScheme.error, size: 20),
            const SizedBox(width: 8),
            Text(
              'Route Obstruction',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...blocked.map(
          (segment) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                const Icon(Icons.block, size: 16, color: Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    segment.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Dispatch/control coordination is required. An updated route will be '
          'shown here only once provided by the system.',
          style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
        ),
      ],
    );
  }
}

String _clearanceLabel(String state) {
  switch (state.toUpperCase()) {
    case 'PENDING':
      return 'Pending';
    case 'PREPARING':
      return 'Preparing';
    case 'CLEARED':
      return 'Cleared';
    case 'BLOCKED':
      return 'Blocked';
    case 'PASSED':
      return 'Passed';
    case 'CANCELLED':
      return 'Cancelled';
    case 'EXPIRED':
      return 'Expired';
    default:
      return state;
  }
}

Color _clearanceColor(BuildContext context, String state) {
  switch (state.toUpperCase()) {
    case 'PENDING':
      return Colors.orange;
    case 'PREPARING':
      return Colors.blue;
    case 'CLEARED':
      return Colors.green;
    case 'BLOCKED':
      return Theme.of(context).colorScheme.error;
    default:
      return Colors.grey;
  }
}
