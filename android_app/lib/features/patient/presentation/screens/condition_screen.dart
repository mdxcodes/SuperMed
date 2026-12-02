import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/location_screen.dart';

class ConditionScreen extends ConsumerWidget {
  const ConditionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(emergencyNotifierProvider);
    final notifier = ref.read(emergencyNotifierProvider.notifier);

    final assessment = state.form.assessment;
    // Every field must be a real answer; `unknown` means "not yet chosen".
    final assessmentComplete = assessment != null &&
        assessment.consciousness != ConsciousnessLevel.unknown &&
        assessment.breathing != BreathingStatus.unknown &&
        assessment.bleeding != BleedingSeverity.unknown &&
        assessment.ageGroup != AgeGroup.unknown;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Patient condition'),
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
              Text(
                'How is the patient?',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.grey[600],
                    ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SectionCard(
                        title: 'Conscious?',
                        icon: Icons.psychology_outlined,
                        children: ConsciousnessLevel.values.map((level) {
                          return _SelectionChip(
                            label: level.displayName,
                            isSelected: state.form.assessment?.consciousness == level,
                            onTap: () => notifier.setAssessment(
                              (state.form.assessment ?? const PatientAssessment(
                                consciousness: ConsciousnessLevel.unknown,
                                breathing: BreathingStatus.unknown,
                                bleeding: BleedingSeverity.unknown,
                                ageGroup: AgeGroup.unknown,
                              )).copyWith(consciousness: level),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Breathing?',
                        icon: Icons.air_outlined,
                        children: BreathingStatus.values.map((status) {
                          return _SelectionChip(
                            label: status.displayName,
                            isSelected: state.form.assessment?.breathing == status,
                            onTap: () => notifier.setAssessment(
                              (state.form.assessment ?? const PatientAssessment(
                                consciousness: ConsciousnessLevel.unknown,
                                breathing: BreathingStatus.unknown,
                                bleeding: BleedingSeverity.unknown,
                                ageGroup: AgeGroup.unknown,
                              )).copyWith(breathing: status),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Severe bleeding?',
                        icon: Icons.bloodtype_outlined,
                        children: BleedingSeverity.values.map((severity) {
                          return _SelectionChip(
                            label: severity.displayName,
                            isSelected: state.form.assessment?.bleeding == severity,
                            onTap: () => notifier.setAssessment(
                              (state.form.assessment ?? const PatientAssessment(
                                consciousness: ConsciousnessLevel.unknown,
                                breathing: BreathingStatus.unknown,
                                bleeding: BleedingSeverity.unknown,
                                ageGroup: AgeGroup.unknown,
                              )).copyWith(bleeding: severity),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      _SectionCard(
                        title: 'Age group',
                        icon: Icons.person_outline,
                        children: AgeGroup.values.map((group) {
                          return _SelectionChip(
                            label: group.displayName,
                            isSelected: state.form.assessment?.ageGroup == group,
                            onTap: () => notifier.setAssessment(
                              (state.form.assessment ?? const PatientAssessment(
                                consciousness: ConsciousnessLevel.unknown,
                                breathing: BreathingStatus.unknown,
                                bleeding: BleedingSeverity.unknown,
                                ageGroup: AgeGroup.unknown,
                              )).copyWith(ageGroup: group),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: assessmentComplete
                    ? () {
                        // Records the assessment and advances the step; the
                        // location itself is gathered on the next screen.
                        notifier.setAssessment(assessment!);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocationScreen(),
                          ),
                        );
                      }
                    : null,
                child: const Text('Continue'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: children,
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _SelectionChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onTap(),
      selectedColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
      checkmarkColor: Theme.of(context).colorScheme.primary,
      labelStyle: TextStyle(
        color: isSelected ? Theme.of(context).colorScheme.primary : null,
        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
      ),
      side: BorderSide(
        color: isSelected ? Theme.of(context).colorScheme.primary : Colors.grey[300]!,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }
}