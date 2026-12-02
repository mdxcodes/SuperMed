import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/matching_screen.dart';

class ReviewScreen extends ConsumerWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(emergencyNotifierProvider);
    final notifier = ref.read(emergencyNotifierProvider.notifier);
    final form = state.form;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Review Emergency'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => notifier.goBack(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ReviewSection(
                        title: 'Emergency Type',
                        icon: Icons.emergency_outlined,
                        value: form.selectedType?.displayName ?? 'Not selected',
                      ),
                      const SizedBox(height: 12),
                      _ReviewSection(
                        title: 'Patient Condition',
                        icon: Icons.medical_information_outlined,
                        children: _buildConditionRows(form),
                      ),
                      const SizedBox(height: 12),
                      _ReviewSection(
                        title: 'Location',
                        icon: Icons.location_on_outlined,
                        children: _buildLocationRows(form),
                      ),
                      if (form.patientPhone != null && form.patientPhone!.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _ReviewSection(
                          title: 'Contact',
                          icon: Icons.phone_outlined,
                          children: _buildContactRows(form),
                        ),
                      ],
                      if (form.notes != null && form.notes!.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _ReviewSection(
                          title: 'Additional Notes',
                          icon: Icons.note_outlined,
                          value: form.notes!,
                        ),
                      ],
                      const SizedBox(height: 24),
                      Card(
                        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.05),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.priority_high,
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Priority determined by emergency system',
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                          color: Theme.of(context).colorScheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'The emergency backend will calculate the priority based on the information provided.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Colors.grey[600],
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    state.error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ),
              FilledButton(
                onPressed: state.isSubmitting
                    ? null
                    : () async {
                        // ~null because the notifier reports failure through
                        // its own error state, which the screen renders above.
                        await notifier.submitEmergency();
                        if (!context.mounted) return;

                        // Only advance on success; the notifier leaves the step
                        // on error otherwise.
                        if (ref.read(emergencyNotifierProvider).step ==
                            EmergencyFlowStep.matching) {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const MatchingScreen(),
                            ),
                          );
                        }
                      },
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                child: state.isSubmitting
                    ? const SizedBox(
                        height: 24,
                        width: 24,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('REQUEST AMBULANCE'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildConditionRows(EmergencyFormState form) {
    final rows = <Widget>[];
    if (form.assessment != null) {
      rows.add(_ReviewRow(label: 'Conscious', value: form.assessment!.consciousness.displayName));
      rows.add(_ReviewRow(label: 'Breathing', value: form.assessment!.breathing.displayName));
      rows.add(_ReviewRow(label: 'Bleeding', value: form.assessment!.bleeding.displayName));
      rows.add(_ReviewRow(label: 'Age Group', value: form.assessment!.ageGroup.displayName));
    } else {
      rows.add(_ReviewRow(label: 'Conscious', value: 'Not set'));
      rows.add(_ReviewRow(label: 'Breathing', value: 'Not set'));
      rows.add(_ReviewRow(label: 'Bleeding', value: 'Not set'));
      rows.add(_ReviewRow(label: 'Age Group', value: 'Not set'));
    }
    return rows;
  }

  List<Widget> _buildLocationRows(EmergencyFormState form) {
    final rows = <Widget>[];
    rows.add(_ReviewRow(label: 'Address', value: form.location?.address ?? 'Not set'));
    if (form.location?.landmark != null && form.location!.landmark!.isNotEmpty) {
      rows.add(_ReviewRow(label: 'Near', value: form.location!.landmark!));
    }
    return rows;
  }

  List<Widget> _buildContactRows(EmergencyFormState form) {
    final rows = <Widget>[];
    if (form.patientPhone != null && form.patientPhone!.isNotEmpty) {
      rows.add(_ReviewRow(label: 'Patient', value: form.patientPhone!));
    }
    if (form.callerPhone != null && form.callerPhone!.isNotEmpty) {
      rows.add(_ReviewRow(label: 'Caller', value: form.callerPhone!));
    }
    return rows;
  }
}

class _ReviewSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final String? value;
  final List<Widget>? children;

  const _ReviewSection({
    required this.title,
    required this.icon,
    this.value,
    this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (value != null)
              Text(
                value!,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            if (children?.isNotEmpty == true) ...children!,
          ],
        ),
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  final String label;
  final String value;

  const _ReviewRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey[600],
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}