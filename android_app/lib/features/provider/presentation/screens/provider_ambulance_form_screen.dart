import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/features/provider/presentation/providers/provider_notifier.dart';

/// Register / edit an ambulance in the provider's own fleet.
/// Passing an [ambulanceId] switches the screen into edit mode.
class ProviderAmbulanceFormScreen extends ConsumerStatefulWidget {
  final String? ambulanceId;

  const ProviderAmbulanceFormScreen({super.key, this.ambulanceId});

  @override
  ConsumerState<ProviderAmbulanceFormScreen> createState() =>
      _ProviderAmbulanceFormScreenState();
}

class _ProviderAmbulanceFormScreenState
    extends ConsumerState<ProviderAmbulanceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _callSignController = TextEditingController();
  final _providerNameController = TextEditingController();
  final _capabilitiesController = TextEditingController();
  final _latController = TextEditingController();
  final _lngController = TextEditingController();

  AmbulanceType _type = AmbulanceType.als;
  AmbulanceStatus _status = AmbulanceStatus.available;
  bool _isEdit = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _isEdit = widget.ambulanceId != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isEdit) {
        final selected = ref
            .read(providerNotifierProvider)
            .selectedAmbulance;
        if (selected?.id == widget.ambulanceId) {
          _populate(selected!);
        }
      }
    });
  }

  void _populate(Ambulance ambulance) {
    _callSignController.text = ambulance.callSign;
    _providerNameController.text = ambulance.providerName ?? '';
    _capabilitiesController.text = ambulance.capabilities.join(', ');
    _latController.text = ambulance.currentLat?.toString() ?? '';
    _lngController.text = ambulance.currentLng?.toString() ?? '';
    _type = ambulance.type;
    _status = ambulance.status;
    _loaded = true;
    setState(() {});
  }

  @override
  void dispose() {
    _callSignController.dispose();
    _providerNameController.dispose();
    _capabilitiesController.dispose();
    _latController.dispose();
    _lngController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final notifier = ref.read(providerNotifierProvider.notifier);

    final capabilities = _capabilitiesController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final lat = double.tryParse(_latController.text.trim());
    final lng = double.tryParse(_lngController.text.trim());

    final result = _isEdit
        ? await notifier.updateAmbulance(
            ambulanceId: widget.ambulanceId!,
            callSign: _callSignController.text.trim(),
            type: _type,
            capabilities: capabilities,
            status: _status,
          )
        : await notifier.createAmbulance(
            callSign: _callSignController.text.trim(),
            type: _type,
            capabilities: capabilities,
            providerName: _providerNameController.text.trim().isEmpty
                ? null
                : _providerNameController.text.trim(),
            currentLat: lat,
            currentLng: lng,
          );

    if (result != null && mounted) {
      // Navigate to the created / updated vehicle so the provider sees it.
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(providerNotifierProvider);

    // In edit mode, wait for the loaded ambulance before showing prefilled data.
    final selected = state.selectedAmbulance;
    if (_isEdit && !_loaded) {
      if (selected?.id == widget.ambulanceId) {
        _populate(selected!);
      } else {
        return Scaffold(
          appBar: AppBar(title: const Text('Edit ambulance')),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit ambulance' : 'Register ambulance'),
      ),
      body: LoadingOverlay(
        isLoading: state.isSubmitting,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _callSignController,
                decoration: const InputDecoration(
                  labelText: 'Call sign',
                  hintText: 'e.g. AMB-042',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  final value = v?.trim() ?? '';
                  if (value.isEmpty) return 'Call sign is required';
                  if (value.length > 20) return 'Maximum 20 characters';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<AmbulanceType>(
                value: _type,
                decoration: const InputDecoration(
                  labelText: 'Vehicle type',
                  helperText:
                      'ALS and ICU are required for P1 emergencies. A BLS unit '
                      'is never selected for a critical patient.',
                  helperStyle: TextStyle(fontSize: 11),
                  prefixIcon: Icon(Icons.medical_services_outlined),
                  border: OutlineInputBorder(),
                ),
                items: AmbulanceType.values
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.label),
                        ))
                    .toList(),
                onChanged: (t) => setState(() => _type = t ?? _type),
              ),
              if (!_isEdit) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _providerNameController,
                  decoration: const InputDecoration(
                    labelText: 'Display name (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _capabilitiesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Clinical capabilities',
                  hintText: 'CARDIAC, TRAUMA, BLS, ALS',
                  helperText: 'Comma-separated',
                  helperStyle: TextStyle(fontSize: 11),
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Last known position (optional)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _latController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        border: OutlineInputBorder(),
                      ),
                      validator: _validateLat,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _lngController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true, signed: true),
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        border: OutlineInputBorder(),
                      ),
                      validator: _validateLng,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<AmbulanceStatus>(
                value: _status,
                decoration: const InputDecoration(
                  labelText: 'Vehicle status',
                  helperText: 'Only "Available" can be selected by dispatch.',
                  helperStyle: TextStyle(fontSize: 11),
                  prefixIcon: Icon(Icons.build_circle_outlined),
                  border: OutlineInputBorder(),
                ),
                items: AmbulanceStatus.values
                    .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(s.label),
                        ))
                    .toList(),
                onChanged: (s) => setState(() => _status = s ?? _status),
              ),
              if (state.error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.error!,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: state.isSubmitting ? null : _submit,
                child: Text(
                  _isEdit ? 'Save changes' : 'Register ambulance',
                ),
              ),
              if (_isEdit) ...[
                const SizedBox(height: 8),
                Text(
                  'Deactivating the vehicle sets its status to out of service. '
                  'Use the fleet list to reactivate it.',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String? _validateLat(String? v) {
    final raw = v?.trim() ?? '';
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null) return 'Not a number';
    if (parsed < -90 || parsed > 90) return 'Must be between -90 and 90';
    return null;
  }

  String? _validateLng(String? v) {
    final raw = v?.trim() ?? '';
    if (raw.isEmpty) return null;
    final parsed = double.tryParse(raw);
    if (parsed == null) return 'Not a number';
    if (parsed < -180 || parsed > 180) return 'Must be between -180 and 180';
    return null;
  }
}
