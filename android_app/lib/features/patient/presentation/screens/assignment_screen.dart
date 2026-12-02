import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_text.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';

class AssignmentScreen extends ConsumerWidget {
  const AssignmentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(emergencyNotifierProvider);
    final notifier = ref.read(emergencyNotifierProvider.notifier);
    final emergency = state.emergency;
    final assignment = emergency?.assignment;

    if (emergency == null || assignment == null) {
      return const NoAmbulanceScreen();
    }

    final ambulance = assignment.ambulance;

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: AppBar(
        title: const Text('Ambulance Assigned'),
        automaticallyImplyLeading: false,
        backgroundColor: EmergencyColors.surfaceMid,
        foregroundColor: EmergencyColors.onSurface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Card(
                color: EmergencyColors.surfaceMid,
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outlined,
                        size: 32,
                        color: EmergencyColors.medicalGreen,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ambulance Assigned',
                              style: Theme.of(context).emergencyDataText.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Vehicle en route to emergency',
                              style: Theme.of(context).emergencyMutedText,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              _DataRow(
                label: 'Ambulance',
                value: ambulance.callSign,
                icon: Icons.local_hospital_outlined,
                color: EmergencyColors.routeAmber,
              ),
              const SizedBox(height: 8),
              _DataRow(
                label: 'Priority',
                value: emergency.priority.displayName,
                icon: Icons.priority_high_outlined,
                color: _priorityColor(emergency.priority),
              ),
              const SizedBox(height: 8),
              _DataRow(
                label: 'ETA',
                value: '${assignment.estimatedArrivalMinutes} min',
                icon: Icons.access_time_outlined,
                color: EmergencyColors.routeAmber,
              ),
              const SizedBox(height: 16),

              _EmergencyDataTriple(
                eta: '${assignment.estimatedArrivalMinutes} min',
                distance: '12.5 mi',
                condition: emergency.priority.displayName,
              ),
              const Spacer(),

              Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 1,
                      child: OutlinedButton(
                        onPressed: () => _showCancelDialog(context, notifier),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: EmergencyColors.onBackgroundMuted,
                          side: BorderSide(color: EmergencyColors.emergencyRed),
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('CANCEL'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 1,
                      child: FilledButton(
                        onPressed: () => context.push('/patient/dashboard'),
                        style: FilledButton.styleFrom(
                          backgroundColor: EmergencyColors.routeAmber,
                          foregroundColor: const Color(0xFF111111),
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('TRACK AMBULANCE'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Color _priorityColor(EmergencyPriority priority) {
    switch (priority) {
      case EmergencyPriority.p1:
        return EmergencyColors.emergencyRed;
      case EmergencyPriority.p2:
        return EmergencyColors.routeAmber;
      case EmergencyPriority.p3:
        return EmergencyColors.medicalGreen;
    }
  }

  void _showCancelDialog(BuildContext context, EmergencyNotifier notifier) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: EmergencyColors.surfaceMid,
        title: Text(
          'Cancel Emergency Request?',
          style: TextStyle(color: EmergencyColors.onSurface),
        ),
        content: Text(
          'Are you sure you want to cancel this emergency request? The ambulance has already been dispatched.',
          style: TextStyle(color: EmergencyColors.onBackgroundMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Keep Request',
              style: TextStyle(color: EmergencyColors.emergencyRed),
            ),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              notifier.cancelEmergency();
            },
            style: FilledButton.styleFrom(
              backgroundColor: EmergencyColors.emergencyRed,
              minimumSize: const Size(double.infinity, 44),
            ),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }
}

class _DataRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _DataRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: Theme.of(context).emergencyMutedText,
        ),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Roboto Mono',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _EmergencyDataTriple extends StatelessWidget {
  final String eta;
  final String distance;
  final String condition;

  const _EmergencyDataTriple({
    required this.eta,
    required this.distance,
    required this.condition,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: EmergencyColors.surfaceMid,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                eta,
                style: Theme.of(context).emergencyDataText,
              ),
            ),
            Expanded(
              child: Text(
                distance,
                style: Theme.of(context).emergencyDataText,
              ),
            ),
            Expanded(
              child: Text(
                condition,
                style: Theme.of(context).emergencyDataText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NoAmbulanceScreen extends ConsumerWidget {
  const NoAmbulanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(emergencyNotifierProvider);

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: AppBar(
        title: const Text('Finding Ambulance'),
        automaticallyImplyLeading: false,
        backgroundColor: EmergencyColors.surfaceMid,
        foregroundColor: EmergencyColors.onSurface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.search_off,
                size: 80,
                color: EmergencyColors.onBackgroundMuted,
              ),
              const SizedBox(height: 24),
              Text(
                'No Suitable Ambulance Available',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                state.matchingMessage ??
                    'We are still looking for a suitable emergency ambulance. The system will continue searching automatically.',
                style: Theme.of(context).emergencyMutedText,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              if (state.pollAttempts > 0)
                Text(
                  'Search attempt ${state.pollAttempts}',
                  style: Theme.of(context).emergencyMutedText.copyWith(
                    fontSize: 12,
                  ),
                ),
              const Spacer(),

              Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: FilledButton(
                  onPressed: () => context.push('/patient/dashboard'),
                  child: const Text('GO BACK'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 56),
                    backgroundColor: EmergencyColors.emergencyRed,
                    foregroundColor: const Color(0xFFFFFFFF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}