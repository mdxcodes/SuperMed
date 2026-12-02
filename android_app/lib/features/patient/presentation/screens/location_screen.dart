import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/data/emergency/models/emergency_models.dart';
import 'package:supermed/features/patient/presentation/providers/emergency_notifier.dart';
import 'package:supermed/features/patient/presentation/screens/review_screen.dart';

class LocationScreen extends ConsumerStatefulWidget {
  const LocationScreen({super.key});

  @override
  ConsumerState<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends ConsumerState<LocationScreen> {
  final LocationService _locationService = const LocationService();

  bool _isLocating = false;
  String? _locateError;

  /// Requests a real GPS fix and feeds it into the form.
  ///
  /// Previously this stored a hardcoded Bangalore coordinate, which meant every
  /// emergency was dispatched to the wrong city regardless of where the patient
  /// actually was.
  Future<void> _useCurrentLocation() async {
    setState(() {
      _isLocating = true;
      _locateError = null;
    });

    final result = await _locationService.getCurrentLocation(
      purpose: 'your emergency location',
    );

    if (!mounted) return;

    switch (result) {
      case LocationSuccess(:final fix):
        ref.read(emergencyNotifierProvider.notifier).setLocation(EmergencyLocation(
              latitude: fix.latitude,
              longitude: fix.longitude,
              address: 'Detected from device GPS',
            ));
        setState(() {
          _isLocating = false;
        });
      case LocationFailure(:final message):
        setState(() {
          _isLocating = false;
          _locateError = message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(emergencyNotifierProvider);
    final notifier = ref.read(emergencyNotifierProvider.notifier);
    final location = state.form.location;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Confirm location'),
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
                'Where is the emergency?',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.grey[600],
                    ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.my_location,
                            color: Theme.of(context).colorScheme.primary,
                            size: 24,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Detected Location',
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: Colors.grey[600],
                                      ),
                                ),
                                Text(
                                  location?.address ?? 'Getting current location...',
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (location?.landmark != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(
                              Icons.place_outlined,
                              color: Colors.grey[600],
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Near: ${location!.landmark}',
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                      color: Colors.grey[600],
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        icon: _isLocating
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.gps_fixed),
                        label: Text(
                          _isLocating ? 'Getting location...' : 'Use Current Location',
                        ),
                        onPressed: _isLocating ? null : _useCurrentLocation,
                      ),
                      if (_locateError != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(Icons.location_off,
                                size: 18,
                                color: Theme.of(context).colorScheme.error),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _locateError!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: location != null
                    ? () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ReviewScreen(),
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