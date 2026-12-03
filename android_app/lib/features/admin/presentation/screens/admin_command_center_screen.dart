import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/theme/emergency_colors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/core/widgets/supermed_logo.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';

/// Command Center overview — the admin landing screen.
///
/// Every figure is fetched from `/admin/overview`; nothing here is a hardcoded
/// placeholder. The screen distinguishes loading, error, empty and loaded
/// states explicitly rather than rendering an empty grid on failure.
class AdminCommandCenterScreen extends ConsumerStatefulWidget {
  const AdminCommandCenterScreen({super.key});

  @override
  ConsumerState<AdminCommandCenterScreen> createState() =>
      _AdminCommandCenterScreenState();
}

class _AdminCommandCenterScreenState
    extends ConsumerState<AdminCommandCenterScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(adminNotifierProvider);
      if (state.flowState == AdminFlowState.idle) {
        ref.read(adminNotifierProvider.notifier).loadOverview();
      }
    });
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
  Widget build(BuildContext context) {
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const SuperMedLogo.primary(size: 32),
        actions: [
          if (AppConfig.demoMode) const DemoBadge(),
          const RoleBadge(role: 'ADMIN'),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading ? null : notifier.loadOverview,
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _showLogoutDialog(context, ref),
            tooltip: 'Logout',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => notifier.loadOverview(),
          child: _buildBody(context, state, notifier),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AdminState state,
    AdminNotifier notifier,
  ) {
    if (state.isLoading && !state.hasOverview) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!state.hasOverview) {
      if (state.flowState == AdminFlowState.error) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.of(context).size.height * 0.12),
            ErrorState(
              message: state.error ?? AppErrors.serverError,
              onRetry: notifier.loadOverview,
            ),
          ],
        );
      }
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 120),
          EmptyState(
            icon: Icons.dashboard_outlined,
            title: 'No overview loaded',
            message: 'Pull to refresh or tap refresh to load command-center data.',
          ),
        ],
      );
    }

    final o = state.overview!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _SectionTitle('Operations', icon: Icons.monitor_heart_outlined),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: 'Active emergencies',
                value: o.emergenciesActive.toString(),
                icon: Icons.emergency_outlined,
                color: const Color(0xFFD32F2F),
                onTap: () => context.go('/admin/emergencies'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'Awaiting ambulance',
                value: o.awaitingAmbulance.toString(),
                icon: Icons.hourglass_bottom,
                color: o.awaitingAmbulance > 0
                    ? const Color(0xFFEF6C00)
                    : const Color(0xFF2E7D32),
                onTap: () => context.go('/admin/emergencies'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: 'No ambulance offered',
                value: o.noAmbulanceAvailable.toString(),
                icon: Icons.warning_amber_outlined,
                color: o.noAmbulanceAvailable > 0
                    ? const Color(0xFFD32F2F)
                    : const Color(0xFF2E7D32),
                onTap: () => context.go('/admin/emergencies'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'Pending assignments',
                value: o.assignmentsPending.toString(),
                icon: Icons.assignment_outlined,
                color: o.assignmentsPending > 0
                    ? const Color(0xFFEF6C00)
                    : const Color(0xFF2E7D32),
                onTap: () => context.go('/admin/emergencies'),
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        _SectionTitle('Fleet readiness', icon: Icons.local_shipping_outlined),
        const SizedBox(height: 8),
        _ReadinessBar(
          ready: o.fleetDispatchReady,
          notReady: o.fleetNotEligible,
        ),
        const SizedBox(height: 12),
        _StatusBreakdownTile(
          title: 'Vehicle status',
          counts: o.fleetByStatus,
          onTap: () => context.go('/admin/fleet'),
        ),

        const SizedBox(height: 24),
        _SectionTitle('Service health', icon: Icons.insights_outlined),
        const SizedBox(height: 8),
        _StatusBreakdownTile(
          title: 'Emergency status',
          counts: o.emergenciesByStatus,
          onTap: () => context.go('/admin/emergencies'),
        ),
        const SizedBox(height: 8),
        _HealthRow(
          label: 'Realtime sessions connected',
          value: o.realtimeConnectedSessions.toString(),
          ok: o.realtimeStaleSessions == 0,
          detail: o.realtimeStaleSessions == 0
              ? null
              : '${o.realtimeStaleSessions} stale',
        ),
        _HealthRow(
          label: 'Event outbox unpublished',
          value: o.outboxUnpublished.toString(),
          ok: o.outboxUnpublished == 0,
          detail: o.outboxTotal == 0
              ? 'no records'
              : '${o.outboxUnpublished} of ${o.outboxTotal}',
        ),

        const SizedBox(height: 24),
        _SectionTitle('Accounts', icon: Icons.groups_outlined),
        const SizedBox(height: 8),
        _StatusBreakdownTile(
          title: 'Active accounts by role',
          counts: o.activeStaffByRole,
          onTap: () => context.go('/admin/staff'),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.business_outlined),
          title: const Text('Providers'),
          trailing: Text('${o.providersTotal}'),
          onTap: () => context.go('/admin/fleet'),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.history_outlined),
          title: const Text('Audit trail'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.go('/admin/audit-log'),
        ),

        const SizedBox(height: 16),
        Text(
          'Generated ${_formatTimestamp(o.generatedAt)}',
          style: TextStyle(fontSize: 11, color: Colors.grey[500]),
        ),

        if (state.error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(state.error!, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ],
    );
  }

  static String _formatTimestamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final IconData icon;

  const _SectionTitle(this.title, {required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.grey[700]),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const Spacer(),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadinessBar extends StatelessWidget {
  final int ready;
  final int notReady;

  const _ReadinessBar({required this.ready, required this.notReady});

  @override
  Widget build(BuildContext context) {
    final total = ready + notReady;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '$ready of $total dispatch-ready',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            if (notReady > 0)
              Text(
                '$notReady not eligible',
                style: const TextStyle(fontSize: 12, color: Color(0xFFEF6C00)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: total == 0
                ? Container(color: Colors.grey[300])
                : Row(
                    children: [
                      if (ready > 0)
                        Expanded(
                          flex: ready,
                          child: Container(color: const Color(0xFF2E7D32)),
                        ),
                      if (notReady > 0)
                        Expanded(
                          flex: notReady,
                          child: Container(color: const Color(0xFFEF6C00)),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _StatusBreakdownTile extends StatelessWidget {
  final String title;
  final Map<String, int> counts;
  final VoidCallback? onTap;

  const _StatusBreakdownTile({
    required this.title,
    required this.counts,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onTap != null)
                  const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
              ],
            ),
            const SizedBox(height: 10),
            if (counts.isEmpty)
              Text(
                'No records',
                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: counts.entries.map((e) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.grey[200],
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '${_prettyStatus(e.key)}  ${e.value}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }

  static String _prettyStatus(String raw) {
    if (raw.isEmpty) return raw;
    final lower = raw.toLowerCase().replaceAll('_', ' ');
    return lower[0].toUpperCase() + lower.substring(1);
  }
}

class _HealthRow extends StatelessWidget {
  final String label;
  final String value;
  final bool ok;
  final String? detail;

  const _HealthRow({
    required this.label,
    required this.value,
    required this.ok,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final color = ok ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_outline : Icons.error_outline, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(width: 8),
            Text(
              detail!,
              style: TextStyle(fontSize: 11, color: Colors.grey[500]),
            ),
          ],
        ],
      ),
    );
  }
}