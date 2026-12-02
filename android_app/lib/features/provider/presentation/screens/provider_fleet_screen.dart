import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_colors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/core/widgets/supermed_logo.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/features/provider/presentation/providers/provider_notifier.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/services/websocket_manager.dart';
import 'package:supermed/data/realtime/models/realtime_event.dart';

/// Provider fleet list — the entry point of the Provider Fleet Management
/// workflow. Shows only the signed-in provider's own vehicles.
class ProviderFleetScreen extends ConsumerStatefulWidget {
  const ProviderFleetScreen({super.key});

  @override
  ConsumerState<ProviderFleetScreen> createState() => _ProviderFleetScreenState();
}

class _ProviderFleetScreenState extends ConsumerState<ProviderFleetScreen> {
  WebSocketManager? _wsManager;
  StreamSubscription<RealtimeEvent>? _eventSubscription;

  @override
  void initState() {
    super.initState();
    _initWebSocket();
    // Load provider fleet data from API
    Future.microtask(() {
      if (mounted) {
        ref.read(providerNotifierProvider.notifier).loadFleet();
      }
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
        _setupWebSocketListeners(manager);
      }).catchError((e) {
        // WebSocket connection failed - fleet will operate offline
        if (mounted) {
          setState(() {});
        }
      });
    }
  }

  void _setupWebSocketListeners(WebSocketManager manager) {
    _eventSubscription = manager.realtimeEventsStream.listen((event) {
      // WebSocket updates received - may trigger UI updates if needed
      // Location updates are typically tracked by server-side matching
    });
  }

  @override
  void dispose() {
    _eventSubscription?.cancel();
    _wsManager?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final providerState = ref.watch(providerNotifierProvider);
    final notifier = ref.read(providerNotifierProvider.notifier);

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: AppBar(
        title: const SuperMedLogo.primary(size: 32),
        backgroundColor: EmergencyColors.surfaceMid,
        foregroundColor: EmergencyColors.onSurface,
        actions: [
          if (AppConfig.demoMode) const DemoBadge(),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _showLogoutDialog(context, ref),
            tooltip: 'Logout',
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Provider info card
              Card(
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
                        authState.user?.name ?? 'Provider',
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: EmergencyColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        authState.user?.email ?? 'provider@example.com',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 12,
                          color: EmergencyColors.onBackgroundMuted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const RoleBadge(role: 'PROVIDER'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Fleet Summary with live indicator
              _FleetSummaryWithLive(
                state: providerState,
                wsManager: _wsManager,
              ),
              const SizedBox(height: 20),

              // Ambulance list
              _AmbulanceList(
                state: providerState,
                notifier: notifier,
                wsManager: _wsManager,
              ),
              const SizedBox(height: 20),

              // Action FAB
              FloatingActionButton.extended(
                onPressed: () => context.push('/provider/ambulance/new'),
                icon: const Icon(Icons.add),
                label: const Text('Register ambulance'),
                backgroundColor: EmergencyColors.emergencyRed,
                foregroundColor: Colors.white,
              ),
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
    );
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
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

// Fleet summary with live indicator
class _FleetSummaryWithLive extends StatelessWidget {
  final ProviderState state;
  final WebSocketManager? wsManager;

  const _FleetSummaryWithLive({
    required this.state,
    required this.wsManager,
  });

  @override
  Widget build(BuildContext context) {
    final eligibleCount = state.eligibleCount;
    final total = state.ambulances.length;
    final unavailable = total - eligibleCount;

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
                  Icons.local_shipping,
                  color: EmergencyColors.medicalGreen,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Fleet Overview',
                    style: TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: EmergencyColors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _SummaryPill(
                  icon: Icons.local_shipping,
                  label: '$total ambulances',
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                _SummaryPill(
                  icon: Icons.check_circle_outline,
                  label: '$eligibleCount dispatch-ready',
                  color: const Color(0xFF2E7D32),
                ),
                if (unavailable > 0) ...[
                  const SizedBox(width: 12),
                  _SummaryPill(
                    icon: Icons.warning_amber_outlined,
                    label: '$unavailable not eligible',
                    color: const Color(0xFFEF6C00),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            // Live indicator
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: wsManager?.isConnected ?? false ? Colors.green : Colors.grey,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  wsManager?.isConnected ?? false ? 'Live tracking active' : 'Offline mode',
                  style: TextStyle(
                    fontSize: 10,
                    color: wsManager?.isConnected ?? false ? Colors.green : Colors.grey,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Ambulance list card
class _AmbulanceList extends ConsumerWidget {
  final ProviderState state;
  final ProviderNotifier notifier;
  final WebSocketManager? wsManager;

  const _AmbulanceList({
    required this.state,
    required this.notifier,
    required this.wsManager,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.isLoading && state.ambulances.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.flowState == ProviderFlowState.error && state.ambulances.isEmpty) {
      return ErrorState(
        message: state.error ?? 'Server error',
        onRetry: notifier.loadFleet,
      );
    }

    if (state.ambulances.isEmpty) {
      return EmptyState(
        icon: Icons.local_shipping_outlined,
        title: 'No ambulances yet',
        message:
            'Register your first ambulance to start receiving dispatches and track live locations.',
        action: FilledButton.icon(
          onPressed: () => context.push('/provider/ambulance/new'),
          icon: const Icon(Icons.add),
          label: const Text('Register ambulance'),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: notifier.loadFleet,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: state.ambulances.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _FleetSummary(
              total: state.ambulances.length,
              eligible: state.eligibleCount,
            );
          }
          final ambulance = state.ambulances[index - 1];
          return _AmbulanceCard(
            ambulance: ambulance,
            onTap: () => context.push('/provider/ambulance/${ambulance.id}'),
            wsManager: wsManager,
          );
        },
      ),
    );
  }
}

// Fleet summary pill
class _FleetSummary extends StatelessWidget {
  final int total;
  final int eligible;

  const _FleetSummary({required this.total, required this.eligible});

  @override
  Widget build(BuildContext context) {
    final unavailable = total - eligible;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          _SummaryPill(
            icon: Icons.local_shipping,
            label: '$total vehicles',
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 12),
          _SummaryPill(
            icon: Icons.check_circle_outline,
            label: '$eligible dispatch-ready',
            color: const Color(0xFF2E7D32),
          ),
          if (unavailable > 0) ...[
            const SizedBox(width: 12),
            _SummaryPill(
              icon: Icons.warning_amber_outlined,
              label: '$unavailable not eligible',
              color: const Color(0xFFEF6C00),
            ),
          ],
        ],
      ),
    );
  }
}

// Summary pill widget
class _SummaryPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SummaryPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

// Ambulance card with live tracking
class _AmbulanceCard extends ConsumerWidget {
  final Ambulance ambulance;
  final VoidCallback onTap;
  final WebSocketManager? wsManager;

  const _AmbulanceCard({
    required this.ambulance,
    required this.onTap,
    required this.wsManager,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final eligible = ambulance.isDispatchEligible(now);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: eligible
                        ? const Color(0xFF2E7D32).withValues(alpha: 0.15)
                        : Colors.orange.withValues(alpha: 0.15),
                    child: Icon(
                      Icons.local_shipping,
                      color: eligible ? const Color(0xFF2E7D32) : Colors.orange,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ambulance.callSign,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${ambulance.type.label}  •  ${ambulance.status.label}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _StatusChip(ambulance: ambulance),
                ],
              ),
              if (ambulance.capabilities.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ambulance.capabilities
                      .map((c) => Chip(
                            label: Text(c),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ))
                      .toList(),
                ),
              ],
              const SizedBox(height: 12),
              _EligibilityRow(ambulance: ambulance),
              const SizedBox(height: 8),
              // Live location indicator
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: wsManager?.isConnected ?? false ? Colors.green : Colors.grey,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    wsManager?.isConnected ?? false ? 'Live GPS' : 'No GPS',
                    style: TextStyle(
                      fontSize: 10,
                      color: wsManager?.isConnected ?? false ? Colors.green : Colors.grey,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Status chip widget
class _StatusChip extends StatelessWidget {
  final Ambulance ambulance;

  const _StatusChip({required this.ambulance});

  @override
  Widget build(BuildContext context) {
    if (!ambulance.isActive) {
      return _chip('Inactive', Colors.grey);
    }
    switch (ambulance.status) {
      case AmbulanceStatus.available:
        return _chip('Available', const Color(0xFF2E7D32));
      case AmbulanceStatus.maintenance:
        return _chip('Maintenance', Colors.orange);
      case AmbulanceStatus.outOfService:
        return _chip('Out of service', const Color(0xFFD32F2F));
    }
  }

  Widget _chip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 11,
        ),
      ),
    );
  }
}

// Eligibility row widget
class _EligibilityRow extends StatelessWidget {
  final Ambulance ambulance;

  const _EligibilityRow({required this.ambulance});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final reasons = <String>[];

    if (!ambulance.isActive) reasons.add('Inactive');
    if (ambulance.status != AmbulanceStatus.available) {
      reasons.add(ambulance.status.label);
    }
    if (!ambulance.hasActiveOperator) reasons.add('No active operator');
    if (ambulance.equipment.any((e) => e.blocksEligibility(now))) {
      reasons.add('Mandatory equipment unavailable');
    }
    final inspection = ambulance.latestInspection;
    if (inspection != null && !inspection.isStillValid(now)) {
      reasons.add(
        inspection.outcome == InspectionOutcome.fail
            ? 'Failed last inspection'
            : 'Conditional pass expired',
      );
    }

    if (reasons.isEmpty) {
      return Row(
        children: [
          const Icon(Icons.check_circle, size: 16, color: Color(0xFF2E7D32)),
          const SizedBox(width: 6),
          Text(
            'Dispatch-ready',
            style: theme.textTheme.bodySmall?.copyWith(
              color: const Color(0xFF2E7D32),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.block, size: 16, color: Color(0xFFEF6C00)),
            const SizedBox(width: 6),
            Text(
              'Blocked from dispatch:',
              style: theme.textTheme.bodySmall?.copyWith(
                color: const Color(0xFFEF6C00),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          reasons.join(' • '),
          style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey[700]),
        ),
      ],
    );
  }
}