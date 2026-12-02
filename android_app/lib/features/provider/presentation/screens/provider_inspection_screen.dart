import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/features/provider/presentation/providers/provider_notifier.dart';

/// Record an ambulance inspection.
///
/// A FAIL removes the vehicle from automatic matching until a subsequent
/// inspection passes, so the outcome is presented as the decisive field rather
/// than as an afterthought.
class ProviderInspectionScreen extends ConsumerStatefulWidget {
  final String ambulanceId;

  const ProviderInspectionScreen({super.key, required this.ambulanceId});

  @override
  ConsumerState<ProviderInspectionScreen> createState() =>
      _ProviderInspectionScreenState();
}

class _ProviderInspectionScreenState
    extends ConsumerState<ProviderInspectionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _notesController = TextEditingController();

  /// The vehicle checklist. A failed item is a hard requirement to record a
  /// failed item, and drives the suggested outcome.
  final Map<String, bool> _checklist = {
    'Brakes': true,
    'Lights': true,
    'Siren': true,
    'Tyres': true,
    'Fluid levels': true,
    'Body condition': true,
  };

  /// Medical equipment checks, keyed by the equipment's own name where possible.
  final Map<String, bool> _equipmentChecks = {};

  /// Document validity checks.
  final Map<String, bool> _documentChecks = {
    'Registration': true,
    'Insurance': true,
    'Permit': true,
  };

  InspectionOutcome _outcome = InspectionOutcome.pass;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    // The checklist is seeded from the ambulance's own equipment, so load the
    // vehicle (and its inspection history) before rendering the form.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selected = ref.read(providerNotifierProvider).selectedAmbulance;
      if (selected?.id != widget.ambulanceId) {
        ref.read(providerNotifierProvider.notifier).openAmbulance(widget.ambulanceId);
      }
    });
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  /// Seeds the equipment checks from the ambulance's own inventory so the
  /// inspector checks what the vehicle actually carries.
  void _seedEquipment(Ambulance ambulance) {
    if (_seeded) return;
    _seeded = true;
    for (final item in ambulance.equipment) {
      _equipmentChecks[item.name] = item.isFunctional;
    }
  }

  List<String> get _failedChecklist =>
      _checklist.entries.where((e) => !e.value).map((e) => e.key).toList();

  List<String> get _failedEquipment => _equipmentChecks.entries
      .where((e) => !e.value)
      .map((e) => e.key)
      .toList();

  List<String> get _failedDocuments => _documentChecks.entries
      .where((e) => !e.value)
      .map((e) => e.key)
      .toList();

  List<String> get _allFailed => [
        ..._failedChecklist,
        ..._failedEquipment,
        ..._failedDocuments,
      ];

  /// Suggests the mandated outcome from the recorded checks so the inspector is
  /// prompted, though they remain free to override it.
  InspectionOutcome get _suggestedOutcome {
    if (_failedChecklist.isNotEmpty || _failedEquipment.isNotEmpty) {
      // A failed vehicle or mandatory-equipment check means the vehicle cannot
      // be dispatched safely.
      return InspectionOutcome.fail;
    }
    if (_failedDocuments.isNotEmpty) {
      // Paperwork issues can be conditionally passed with a validity period.
      return InspectionOutcome.conditionalPass;
    }
    return InspectionOutcome.pass;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final notifier = ref.read(providerNotifierProvider.notifier);

    DateTime? validUntil;
    if (_outcome == InspectionOutcome.conditionalPass) {
      // A conditional pass must state when it lapses, otherwise it never does.
      validUntil = DateTime.now().add(const Duration(days: 30));
    }

    final inspection = await notifier.submitInspection(
      ambulanceId: widget.ambulanceId,
      outcome: _outcome,
      checklistItems: _checklist,
      mandatoryEquipmentChecks: _equipmentChecks.isEmpty ? null : _equipmentChecks,
      documentChecks: _documentChecks,
      failedItems: _allFailed,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      validUntil: validUntil,
    );

    if (inspection != null && mounted) {
      // Return to the vehicle detail screen.
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(providerNotifierProvider);
    final notifier = ref.read(providerNotifierProvider.notifier);
    final ambulance = state.selectedAmbulance ?? _findAmbulance(state);

    if (ambulance == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Record inspection')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FilledButton.icon(
              onPressed: () => notifier.openAmbulance(widget.ambulanceId),
              icon: const Icon(Icons.refresh),
              label: const Text('Load vehicle'),
            ),
          ),
        ),
      );
    }

    _seedEquipment(ambulance);

    // The suggested outcome is advisory: the inspector decides, and the sheet
    // shows where their choice differs from the checks they recorded.
    final suggested = _suggestedOutcome;
    final mismatch = _outcome != suggested;

    return Scaffold(
      appBar: AppBar(title: Text('Inspect ${ambulance.callSign}')),
      body: LoadingOverlay(
        isLoading: state.isSubmitting,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _SectionTitle('Vehicle checklist'),
              ..._checklist.entries.map((e) => CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(e.key),
                    value: e.value,
                    onChanged: (v) =>
                        setState(() => _checklist[e.key] = v ?? false),
                  )),

              if (_equipmentChecks.isNotEmpty) ...[
                const SizedBox(height: 12),
                _SectionTitle('Medical equipment'),
                ..._equipmentChecks.entries.map((e) => CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(e.key),
                      value: e.value,
                      onChanged: (v) =>
                          setState(() => _equipmentChecks[e.key] = v ?? false),
                    )),
              ],

              const SizedBox(height: 12),
              _SectionTitle('Documents'),
              ..._documentChecks.entries.map((e) => CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(e.key),
                    value: e.value,
                    onChanged: (v) =>
                        setState(() => _documentChecks[e.key] = v ?? false),
                  )),

              const SizedBox(height: 20),
              _SectionTitle('Inspection outcome'),
              ...InspectionOutcome.values.map((o) => RadioListTile<InspectionOutcome>(
                    contentPadding: EdgeInsets.zero,
                    value: o,
                    groupValue: _outcome,
                    onChanged: (v) => setState(() => _outcome = v ?? o),
                    title: Text(o.label),
                    subtitle: _subtitleFor(o) == null
                        ? null
                        : Text(_subtitleFor(o)!),
                  )),

              if (mismatch) ...[
                const SizedBox(height: 8),
                _WarningBox(
                  message:
                      'Your checks suggest "${suggested.label}". Recording '
                      '"${_outcome.label}" instead means the vehicle will be '
                      'treated accordingly by dispatch.',
                ),
              ],

              if (_outcome == InspectionOutcome.fail) ...[
                const SizedBox(height: 8),
                _WarningBox(
                  isError: true,
                  message:
                      'A FAIL removes ${ambulance.callSign} from automatic '
                      'matching until a subsequent inspection records a PASS.',
                ),
              ],

              if (_outcome == InspectionOutcome.conditionalPass) ...[
                const SizedBox(height: 8),
                _WarningBox(
                  message:
                      'A conditional pass keeps the vehicle eligible for 30 '
                      'days. It stops being dispatch-eligible after that unless '
                      'a new inspection is recorded.',
                ),
              ],

              const SizedBox(height: 20),
              TextFormField(
                controller: _notesController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Inspector notes',
                  hintText: 'Observations, maintenance issues, actions taken',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  if (_allFailed.isEmpty) return null;
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) {
                    return 'Notes are required when items failed';
                  }
                  return null;
                },
              ),
              if (_allFailed.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Failed items recorded: ${_allFailed.join(', ')}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFD32F2F),
                  ),
                ),
              ],

              if (state.error != null) ...[
                const SizedBox(height: 16),
                _InlineError(message: state.error!),
              ],

              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: state.isSubmitting ? null : _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(_outcome == InspectionOutcome.fail
                    ? 'Record FAIL'
                    : 'Record inspection'),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Ambulance? _findAmbulance(ProviderState state) {
    final id = widget.ambulanceId;
    if (state.selectedAmbulance?.id == id) return state.selectedAmbulance;
    for (final a in state.ambulances) {
      if (a.id == id) return a;
    }
    return null;
  }

  String? _subtitleFor(InspectionOutcome outcome) {
    switch (outcome) {
      case InspectionOutcome.pass:
        return 'Vehicle is dispatch-ready';
      case InspectionOutcome.conditionalPass:
        return 'Dispatch-ready for a limited period';
      case InspectionOutcome.fail:
        return 'Removed from automatic matching';
    }
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _WarningBox extends StatelessWidget {
  final String message;
  final bool isError;

  const _WarningBox({required this.message, this.isError = false});

  @override
  Widget build(BuildContext context) {
    final color = isError ? const Color(0xFFD32F2F) : const Color(0xFFEF6C00);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.warning_amber_outlined,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String message;

  const _InlineError({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline,
              size: 18, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
