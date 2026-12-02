import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/features/admin/presentation/utils/short_id.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/widgets/live_emergency_map.dart';

// Import map types from live_emergency_map.dart
import 'package:supermed/widgets/live_emergency_map.dart' show SegmentStatus, RouteSegmentInfo;

/// Administrative emergency operations — list, filter and drill into detail.
class AdminEmergenciesScreen extends ConsumerWidget {
  const AdminEmergenciesScreen({super.key});

  static const List<String> _statuses = ['ALL', 'ACTIVE', 'COMPLETED', 'CANCELLED', 'REPLACED'];
  static const List<String> _priorities = ['ALL', 'P1', 'P2', 'P3'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A), // Emergency dark background from EmergencyColors
      appBar: AppBar(
        title: const Text('Emergency operations'),
        backgroundColor: const Color(0xFF1E1E1E), // EmergencyColors.surfaceMid
        foregroundColor: const Color(0xFFE0E0E0), // EmergencyColors.onSurface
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
              // Header info
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  children: [
                    TextFormField(
                      decoration: const InputDecoration(
                        labelText: 'Search',
                        hintText: 'Search by type, priority, ambulance, ID',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: state.statusFilter ?? 'ALL',
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Status',
                              border: OutlineInputBorder(),
                            ),
                            items: _statuses
                                .map((s) => DropdownMenuItem(value: s, child: Text(s == 'ALL' ? 'All' : s)))
                                .toList(),
                            onChanged: (v) => notifier.applyEmergencyFilters(
                              statusFilter: (v == null || v == 'ALL') ? null : v,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: state.priorityFilter ?? 'ALL',
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Priority',
                              border: OutlineInputBorder(),
                            ),
                            items: _priorities
                                .map((p) => DropdownMenuItem(value: p, child: Text(p == 'ALL' ? 'All' : p)))
                                .toList(),
                            onChanged: (v) => notifier.applyEmergencyFilters(
                              priorityFilter: (v == null || v == 'ALL') ? null : v,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Text('${state.emergencies.length} shown',
                        style: const TextStyle(fontSize: 11, color: Colors.grey)),
                    const Spacer(),
                    Text(
                      '${state.emergencies.where((e) => e.isActive).length} active  •  '
                          '${state.emergencies.length - state.emergencies.where((e) => e.isActive).length} closed',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
              ),

              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, size: 18, color: Color(0xFFD32F2F)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(state.error!, style: const TextStyle(fontSize: 12))),
                    ],
                  ),
                ),
              _buildBody(context, state, notifier),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, AdminState state, AdminNotifier notifier) {
    if (state.isLoading && state.emergencies.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.emergencies.isEmpty) {
      return const Center(child: Text('No emergencies yet'));
    }

    return RefreshIndicator(
      onRefresh: notifier.loadEmergencies,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: state.emergencies.length,
        itemBuilder: (context, i) {
          final e = state.emergencies[i];
          return _EmergencyCard(
            emergency: e,
            onTap: () => _showEmergencyDetail(context, e),
          );
        },
      ),
    );
  }

  void _showEmergencyDetail(BuildContext context, AdminEmergency emergency) {
    // Use a default position since AdminAssignment doesn't have GPS coordinates
    final position = LatLng(22.7196, 75.8577);
    final heading = 0.0;
    final speed = 0.0;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LiveEmergencyMapWidget(
          emergencyId: emergency.id,
          jwtToken: '', // Will be provided by auth state in real usage
          currentPosition: position,
          currentHeading: heading,
          currentSpeed: speed,
          ambulanceCallSign: emergency.assignment?.ambulanceCallSign ?? 'AMBULANCE-1',
          patientPickup: LatLng(22.7197, 75.8578),
          hospitalDestination: LatLng(22.7250, 75.8600),
          routePolyline: _decodeSamplePolyline(),
          routeSegments: _buildSampleSegmentsForEmergency(emergency),
        ),
      ),
    );
  }

  List<RouteSegmentInfo> _buildSampleSegmentsForEmergency(AdminEmergency emergency) {
    // Build segments based on emergency corridor phase
    final totalSegments = emergency.corridor?.totalSegments ?? 4;
    final clearedSegments = emergency.corridor?.clearedSegments ?? 0;

    return List.generate(totalSegments, (index) {
      final statusIndex = index % 4;
      final statuses = [
        SegmentStatus.cleared,
        SegmentStatus.prepared,
        SegmentStatus.blocked,
        SegmentStatus.pending,
      ];
      final isCleared = index < clearedSegments;

      return RouteSegmentInfo(
        start: LatLng(22.7196 + index * 0.003, 75.8577),
        end: LatLng(22.7196 + (index + 1) * 0.003, 75.8577),
        status: isCleared ? SegmentStatus.cleared : statuses[statusIndex],
        id: '${emergency.id}-seg-$index',
        label: 'Segment ${index + 1}',
      );
    });
  }

  List<LatLng> _decodeSamplePolyline() {
    return [
      LatLng(22.7196, 75.8577),
      LatLng(22.7210, 75.8590),
      LatLng(22.7230, 75.8610),
      LatLng(22.7250, 75.8630),
      LatLng(22.7270, 75.8650),
    ];
  }

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(
          'Logout',
          style: TextStyle(color: const Color(0xFFE0E0E0)),
        ),
        content: Text(
          'Are you sure you want to logout?',
          style: TextStyle(color: const Color(0xFFB0B0B0)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: const Color(0xFFE74C3C)),
            ),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await ref.read(authNotifierProvider.notifier).logout();
              // Navigate to login after logout completes
              // GoRouter redirect will handle navigation if widget is disposed
              try {
                context.go('/login');
              } catch (_) {
                // Navigation failed, but redirect should handle it
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE74C3C),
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

// Emergency card widget with live map integration
class _EmergencyCard extends StatelessWidget {
  final AdminEmergency emergency;
  final VoidCallback onTap;

  const _EmergencyCard({required this.emergency, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _PriorityChip(priority: emergency.priority),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      emergency.type,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  _StatusChip(status: emergency.status),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'ID ${shortIdEllipsis(emergency.id)}',
                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
              ),
              if (emergency.assignment != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.local_shipping, size: 14, color: Colors.grey),
                    const SizedBox(width: 6),
                    Text(
                      emergency.assignment!.ambulanceCallSign ?? 'Unassigned',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(width: 12),
                    const Icon(Icons.timeline, size: 14, color: Colors.grey),
                    const SizedBox(width: 6),
                    Text(
                      _prettyTrip(emergency.assignment!.currentTripState),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'No ambulance assigned',
                    style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                  ),
                ),
              if (emergency.corridor != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Corridor ${_prettyTrip(emergency.corridor!.phase)}  •  '
                      '${emergency.corridor!.clearedSegments}/${emergency.corridor!.totalSegments} segments cleared',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _prettyTrip(String raw) {
    if (raw.isEmpty) return raw;
    final lower = raw.toLowerCase().replaceAll('_', ' ');
    return lower[0].toUpperCase() + lower.substring(1);
  }
}

// Priority chip widget
class _PriorityChip extends StatelessWidget {
  final String priority;

  const _PriorityChip({required this.priority});

  @override
  Widget build(BuildContext context) {
    final color = switch (priority) {
      'P1' => const Color(0xFFD32F2F),
      'P2' => const Color(0xFFEF6C00),
      'P3' => const Color(0xFF1565C0),
      _ => Colors.grey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        priority,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// Status chip widget
class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'COMPLETED' => const Color(0xFF2E7D32),
      'CANCELLED' => Colors.grey,
      'NO_AMBULANCE_AVAILABLE' => const Color(0xFFD32F2F),
      'AMBULANCE_MATCHING' => const Color(0xFFEF6C00),
      _ => const Color(0xFF1565C0),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _pretty(status),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  static String _pretty(String raw) {
    final lower = raw.toLowerCase().replaceAll('_', ' ');
    return lower[0].toUpperCase() + lower.substring(1);
  }
}