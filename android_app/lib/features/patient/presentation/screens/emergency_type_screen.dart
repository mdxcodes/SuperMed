import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/theme/app_theme.dart';
import 'package:supermed/core/theme/emergency_text.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/emergency/models/emergency_enums.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

class EmergencyTypeScreen extends ConsumerWidget {
  const EmergencyTypeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emergencySeverities = [
      {'key': 'p1', 'label': 'P1 - Life Threatening', 'description': 'Unconscious, breathing difficulty, severe bleeding'},
      {'key': 'p2', 'label': 'P2 - Urgent', 'description': 'Chest pain, trauma, cardiac'},
      {'key': 'p3', 'label': 'P3 - Less Severe', 'description': 'Lower severity conditions'},
    ];

    return Scaffold(
      backgroundColor: EmergencyColors.emergencyDark,
      appBar: AppBar(
        title: const Text('Emergency Severity'),
        backgroundColor: EmergencyColors.surfaceMid,
        foregroundColor: EmergencyColors.onSurface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Select Emergency Severity',
                style: Theme.of(context).emergencyDataText.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),

              // Exactly 3 severity buttons - each with reserved color
              ...emergencySeverities.map((severity) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: FilledButton(
                  onPressed: () {
                    // Determine which screen to navigate based on severity
                    String? nextRoute;
                    switch (severity['key']) {
                      case 'p1':
                        nextRoute = '/patient/emergency/matching';
                        break;
                      case 'p2':
                        nextRoute = '/patient/emergency/matching';
                        break;
                      case 'p3':
                        nextRoute = '/patient/emergency/matching';
                        break;
                    }
                    if (nextRoute != null) {
                      context.push(nextRoute);
                    }
                  },
                  child: Text(
                    severity['label']!,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 56),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    backgroundColor: _severityColor(severity['key']!),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              )).toList(),

              const Spacer(),

              // Demo mode note
              if (AppConfig.demoMode) ...[
                Container(
                  margin: const EdgeInsets.only(top: 20),
                  padding: const EdgeInsets.all(16),
                  color: EmergencyColors.routeAmber.withValues(alpha: 0.2),
                  child: const Row(
                    children: [
                      Icon(Icons.flash_on, color: EmergencyColors.routeAmber, size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'DEMO MODE: All priorities lead to matching screen',
                          style: TextStyle(
                            color: EmergencyColors.routeAmber,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _severityColor(String key) {
    switch (key) {
      case 'p1':
        return EmergencyColors.emergencyRed;
      case 'p2':
        return EmergencyColors.routeAmber;
      case 'p3':
        return EmergencyColors.medicalGreen;
      default:
        return EmergencyColors.surfaceMid;
    }
  }
}