import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/features/admin/presentation/utils/short_id.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';

/// Emergency operations detail.
///
/// Shows the operational picture the backend exposes to the admin role: status,
/// priority, assignment and corridor progress. The raw clinical assessment and
/// patient contact details are intentionally not part of the admin payload.
class AdminEmergencyDetailScreen extends ConsumerStatefulWidget {
  final String emergencyId;

  const AdminEmergencyDetailScreen({super.key, required this.emergencyId});

  @override
  ConsumerState<AdminEmergencyDetailScreen> createState() =>
      _AdminEmergencyDetailScreenState();
}

class _AdminEmergencyDetailScreenState
    extends ConsumerState<AdminEmergencyDetailScreen> {
  final _reasonController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(adminNotifierProvider.notifier).openEmergency(widget.emergencyId);
    });
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _confirmCancel() async {
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A reason is required')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel this emergency?'),
        content: const Text(
          'This administratively cancels the emergency, cancels any active '
          'assignment, and records the override in the audit trail with your '
          'identity.\n\n'
          'It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep open'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancel emergency'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final done = await ref
        .read(adminNotifierProvider.notifier)
        .cancelEmergency(widget.emergencyId, reason);

    if (done && mounted) {
      _reasonController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);
    final emergency = state.selectedEmergency;

    if (emergency == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Emergency')),
        body: Center(
          child: state.isSubmitting
              ? const CircularProgressIndicator()
              : ErrorState(
                  message: state.error ?? AppErrors.serverError,
                  onRetry: () =>
                      notifier.openEmergency(widget.emergencyId),
                ),
        ),
      );
    }

    // A one-shot confirmation for the last completed action.
    final feedback = state.feedback;
    if (feedback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.clearFeedback();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(feedback.message),
            backgroundColor:
                feedback.success ? const Color(0xFF2E7D32) : Theme.of(context).colorScheme.error,
          ),
        );
      });
    }

    return Scaffold(
      appBar: AppBar(title: Text('Emergency ${shortIdEllipsis(emergency.id)}')),
      body: RefreshIndicator(
        onRefresh: () async => notifier.openEmergency(widget.emergencyId),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _PriorityPill(priority: emergency.priority),
                        const SizedBox(width: 8),
                        _StatusPill(status: emergency.status),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _InfoRow(label: 'Type', value: emergency.type),
                    _InfoRow(label: 'Reported', value: _fmt(emergency.createdAt)),
                    _InfoRow(label: 'Last updated', value: _fmt(emergency.updatedAt)),
                    if (emergency.assignedAt != null)
                      _InfoRow(label: 'Assigned', value: _fmt(emergency.assignedAt!)),
                    if (emergency.completedAt != null)
                      _InfoRow(label: 'Closed', value: _fmt(emergency.completedAt!)),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),
            _sectionTitle(context, 'Assignment', Icons.assignment_outlined),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: emergency.assignment == null
                    ? const Text(
                        'No ambulance assigned. This emergency is either still '
                        'matching or no eligible ambulance was available.',
                        style: TextStyle(fontSize: 13),
                      )
                    : Column(
                        children: [
                          _InfoRow(
                            label: 'Ambulance',
                            value: emergency.assignment!.ambulanceCallSign ?? '—',
                          ),
                          _InfoRow(
                            label: 'Vehicle type',
                            value: emergency.assignment!.ambulanceType ?? '—',
                          ),
                          _InfoRow(
                            label: 'Assignment',
                            value: emergency.assignment!.assignmentStatus,
                          ),
                          _InfoRow(
                            label: 'Trip state',
                            value: emergency.assignment!.currentTripState,
                          ),
                          _InfoRow(
                            label: 'Accepted',
                            value: emergency.assignment!.acceptedAt == null
                                ? 'Not yet'
                                : _fmt(emergency.assignment!.acceptedAt!),
                          ),
                        ],
                      ),
              ),
            ),

            const SizedBox(height: 16),
            _sectionTitle(context, 'Green corridor', Icons.route_outlined),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: emergency.corridor == null
                    ? const Text(
                        'No corridor established for this emergency yet.',
                        style: TextStyle(fontSize: 13),
                      )
                    : Column(
                        children: [
                          _InfoRow(label: 'Phase', value: emergency.corridor!.phase),
                          _InfoRow(
                            label: 'Segments cleared',
                            value:
                                '${emergency.corridor!.clearedSegments} of ${emergency.corridor!.totalSegments}',
                          ),
                          _InfoRow(
                            label: 'Segments blocked',
                            value: '${emergency.corridor!.blockedSegments}',
                          ),
                        ],
                      ),
              ),
            ),

            const SizedBox(height: 16),
            _sectionTitle(context, 'Administrative override', Icons.gavel_outlined),
            const SizedBox(height: 8),
            Card(
              color: emergency.isTerminal ? Colors.grey[100] : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (emergency.isTerminal)
                      Text(
                        'This emergency is already ${emergency.status.toLowerCase()}, '
                        'so no override is available.',
                        style: const TextStyle(fontSize: 13),
                      )
                    else ...[
                      const Text(
                        'Cancel with a recorded reason. The action is audited with '
                        'your administrator identity and is not reversible.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _reasonController,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Reason (required)',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'No override exists for assigning an ambulance. Matching '
                        'eligibility and capability rules are enforced by the '
                        'server and are not bypassable.',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.error,
                          ),
                          onPressed: state.isSubmitting ? null : _confirmCancel,
                          icon: const Icon(Icons.cancel_outlined),
                          label: Text(
                            state.isSubmitting ? 'Cancelling…' : 'Cancel emergency',
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, IconData icon) {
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

  static String _fmt(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _PriorityPill extends StatelessWidget {
  final String priority;

  const _PriorityPill({required this.priority});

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
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String status;

  const _StatusPill({required this.status});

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
        status.toLowerCase().replaceAll('_', ' '),
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
      ),
    );
  }
}