import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/assignment_screen.dart';

class MatchingScreen extends ConsumerStatefulWidget {
  const MatchingScreen({super.key});

  @override
  ConsumerState<MatchingScreen> createState() => _MatchingScreenState();
}

class _MatchingScreenState extends ConsumerState<MatchingScreen> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(emergencyNotifierProvider);

    // The notifier advances the step as polling resolves: assigned, no
    // ambulance, or error. Each is a terminal state for this screen, so pick
    // the matching successor and replace rather than stacking.
    ref.listen<EmergencyState>(emergencyNotifierProvider, (previous, next) {
      if (next.step == previous?.step) return;
      if (next.step != EmergencyFlowStep.assigned &&
          next.step != EmergencyFlowStep.noAmbulance &&
          next.step != EmergencyFlowStep.error) {
        return;
      }
      if (!mounted) return;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const AssignmentScreen()),
        );
      });
    });

    return _buildMatching(context, state, ref.read(emergencyNotifierProvider.notifier));
  }

  Widget _buildMatching(
    BuildContext context,
    EmergencyState state,
    EmergencyNotifier notifier,
  ) {

    return Scaffold(
      appBar: AppBar(
        title: const Text('Finding Ambulance'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(
                strokeWidth: 4,
              ),
              const SizedBox(height: 32),
              Text(
                state.matchingMessage ?? 'Finding the right ambulance...',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                'Please wait while we match you with the best available ambulance.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.grey[600],
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              if (state.pollAttempts > 0)
                Text(
                  'Attempt ${state.pollAttempts}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey[500],
                      ),
                ),
              const Spacer(),
              OutlinedButton.icon(
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancel Request'),
                onPressed: () => _showCancelDialog(context, notifier),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCancelDialog(BuildContext context, EmergencyNotifier notifier) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel Emergency Request?'),
        content: const Text('Are you sure you want to cancel this emergency request? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('No, Continue Waiting'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.of(context).pop();
              notifier.cancelEmergency();
            },
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );
  }
}