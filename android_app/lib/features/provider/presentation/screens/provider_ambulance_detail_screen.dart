import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/features/provider/presentation/providers/provider_notifier.dart';

/// Ambulance detail — capabilities, equipment inventory, assigned operator and
/// dispatch eligibility for one of the provider's own vehicles.
class ProviderAmbulanceDetailScreen extends ConsumerStatefulWidget {
  final String ambulanceId;

  const ProviderAmbulanceDetailScreen({super.key, required this.ambulanceId});

  @override
  ConsumerState<ProviderAmbulanceDetailScreen> createState() =>
      _ProviderAmbulanceDetailScreenState();
}

class _ProviderAmbulanceDetailScreenState
    extends ConsumerState<ProviderAmbulanceDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(providerNotifierProvider.notifier).openAmbulance(widget.ambulanceId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(providerNotifierProvider);
    final notifier = ref.read(providerNotifierProvider.notifier);
    final ambulance = state.selectedAmbulance;

    if (state.isSubmitting && ambulance == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (ambulance == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ambulance')),
        body: ErrorState(
          message: state.error ?? AppErrors.serverError,
          onRetry: () => notifier.openAmbulance(widget.ambulanceId),
        ),
      );
    }

    // A one-shot confirmation for the last completed action.
    ref.listen<ProviderState>(providerNotifierProvider, (previous, next) {
      final action = next.lastAction;
      if (action != null && action != previous?.lastAction) {
        notifier.consumeLastAction();
        final message = switch (action) {
          'updated' => 'Ambulance updated',
          'equipment-added' => 'Equipment added',
          'equipment-updated' => 'Equipment updated',
          'equipment-removed' => 'Equipment removed',
          'operator-assigned' => 'Operator assigned',
          'operator-removed' => 'Operator removed',
          'inspected' => 'Inspection recorded',
          _ => null,
        };
        if (message != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(ambulance.callSign),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context
                .push('/provider/ambulance/${ambulance.id}/edit'),
          ),
          IconButton(
            tooltip: 'Inspection',
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () =>
                context.push('/provider/ambulance/${ambulance.id}/inspect'),
          ),
        ],
      ),
      body: LoadingOverlay(
        isLoading: state.isSubmitting,
        child: RefreshIndicator(
          onRefresh: () async =>
              notifier.openAmbulance(widget.ambulanceId),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _VehicleHeader(ambulance: ambulance),
              if (state.eligibility != null)
                _EligibilityBanner(
                  report: state.eligibility!,
                  onRefresh: () =>
                      notifier.refreshEligibility(ambulance.id),
                ),
              _SectionCard(
                title: 'Capabilities',
                icon: Icons.medical_services_outlined,
                child: ambulance.capabilities.isEmpty
                    ? _NoData(message: 'No capabilities set.')
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ambulance.capabilities
                            .map((c) => Chip(
                                  label: Text(c),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
              ),
              _SectionCard(
                title: 'Equipment inventory',
                icon: Icons.inventory_2_outlined,
                trailing: TextButton.icon(
                  onPressed: () => _showEquipmentSheet(context, ambulance),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
                child: ambulance.equipment.isEmpty
                    ? _NoData(
                        message: 'No equipment recorded yet.',
                      )
                    : Column(
                        children: ambulance.equipment
                            .map((e) => _EquipmentTile(
                                  equipment: e,
                                  onEdit: () =>
                                      _showEquipmentSheet(context, ambulance, existing: e),
                                  onToggleFunctional: (value) =>
                                      notifier.updateEquipment(
                                    equipmentId: e.id,
                                    ambulanceId: ambulance.id,
                                    isFunctional: value,
                                  ),
                                ))
                            .toList(),
                      ),
              ),
              _SectionCard(
                title: 'Assigned operator',
                icon: Icons.person_outline,
                child: _OperatorSection(
                  ambulance: ambulance,
                  onAssign: () => _showAssignOperatorDialog(context, ambulance),
                  onRemove: () async {
                    await notifier.removeOperatorFromAmbulance(ambulance.id);
                  },
                ),
              ),
              _SectionCard(
                title: 'Inspection history',
                icon: Icons.history,
                child: _InspectionSummarySection(
                  inspections: state.inspections,
                  onRecord: () => context
                      .push('/provider/ambulance/${ambulance.id}/inspect'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEquipmentSheet(
    BuildContext context,
    Ambulance ambulance, {
    Equipment? existing,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: _EquipmentForm(
          ambulanceId: ambulance.id,
          existing: existing,
        ),
      ),
    );
  }

  void _showAssignOperatorDialog(BuildContext context, Ambulance ambulance) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Assign operator'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the operator’s user ID. An operator can only be assigned '
              'to one vehicle at a time.',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Operator ID',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final id = controller.text.trim();
              if (id.isEmpty) return;
              Navigator.of(dialogContext).pop();
              await ref
                  .read(providerNotifierProvider.notifier)
                  .assignOperator(
                    ambulanceId: ambulance.id,
                    operatorId: id,
                  );
            },
            child: const Text('Assign'),
          ),
        ],
      ),
    );
  }
}

class _VehicleHeader extends StatelessWidget {
  final Ambulance ambulance;

  const _VehicleHeader({required this.ambulance});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasPosition =
        ambulance.currentLat != null && ambulance.currentLng != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
            child: Icon(Icons.local_shipping,
                color: theme.colorScheme.primary, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ambulance.callSign,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  '${ambulance.type.label}  •  ${ambulance.status.label}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: Colors.grey[600]),
                ),
                if (!ambulance.isActive)
                  const Text(
                    'Deactivated',
                    style: TextStyle(
                      color: Color(0xFFD32F2F),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (!hasPosition)
                  const Text(
                    'No last known position recorded',
                    style: TextStyle(color: Colors.orange, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EligibilityBanner extends StatelessWidget {
  final EligibilityReport report;
  final VoidCallback onRefresh;

  const _EligibilityBanner({required this.report, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final eligible = report.eligible;
    final color = eligible ? const Color(0xFF2E7D32) : const Color(0xFFD32F2F);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            eligible ? Icons.check_circle : Icons.block,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eligible ? 'Dispatch-ready' : 'Blocked from dispatch',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                if (!eligible) ...[
                  const SizedBox(height: 4),
                  Text(
                    _describe(report.reasons),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh eligibility',
            icon: const Icon(Icons.refresh, size: 18),
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }

  String _describe(List<String> reasons) {
    const labels = {
      'INACTIVE': 'Vehicle deactivated',
      'STATUS': 'Vehicle not available (maintenance or out of service)',
      'INSPECTION_FAILED': 'Failed the latest inspection',
      'INSPECTION_EXPIRED': 'Conditional pass has expired',
      'MANDATORY_EQUIPMENT': 'Mandatory equipment missing or non-functional',
      'NO_OPERATOR': 'No active operator assigned',
      'CAPABILITY': 'Does not meet the required capability for the emergency',
    };
    if (reasons.isEmpty) return 'No blocking rule reported.';
    return reasons.map((r) => labels[r] ?? r).join('\n');
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: Colors.grey[700]),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _NoData extends StatelessWidget {
  final String message;

  const _NoData({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        message,
        style: TextStyle(color: Colors.grey[500], fontSize: 13),
      ),
    );
  }
}

class _EquipmentTile extends StatelessWidget {
  final Equipment equipment;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggleFunctional;

  const _EquipmentTile({
    required this.equipment,
    required this.onEdit,
    required this.onToggleFunctional,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final expired = equipment.expiryDate != null &&
        equipment.expiryDate!.isBefore(now);
    final broken = !equipment.isFunctional;
    final blocking = equipment.blocksEligibility(now);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: blocking
            ? const Color(0xFFD32F2F).withValues(alpha: 0.15)
            : Colors.green.withValues(alpha: 0.15),
        child: Icon(
          blocking ? Icons.error_outline : Icons.check,
          size: 18,
          color: blocking ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32),
        ),
      ),
      title: Row(
        children: [
          Expanded(child: Text(equipment.name)),
          if (equipment.isMandatory)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.purple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'MANDATORY',
                style: TextStyle(
                  color: Colors.purple,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        [
          equipment.category.label,
          'Qty ${equipment.quantity}',
          if (equipment.expiryDate != null)
            'Expires ${_formatDate(equipment.expiryDate!)}',
          if (broken) 'Non-functional',
          if (expired) 'EXPIRED',
        ].join('  •  '),
        style: TextStyle(
          fontSize: 12,
          color: blocking ? const Color(0xFFD32F2F) : Colors.grey[600],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: equipment.isFunctional,
            onChanged: onToggleFunctional,
          ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _OperatorSection extends StatelessWidget {
  final Ambulance ambulance;
  final VoidCallback onAssign;
  final Future<void> Function() onRemove;

  const _OperatorSection({
    required this.ambulance,
    required this.onAssign,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final operators = ambulance.operators;

    if (operators.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'No operator assigned. An ambulance with no active operator cannot '
            'be dispatched.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onAssign,
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('Assign operator'),
          ),
        ],
      );
    }

    return Column(
      children: [
        ...operators.map((o) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 18,
                backgroundColor: o.isActive
                    ? Colors.blue.withValues(alpha: 0.15)
                    : Colors.grey.withValues(alpha: 0.15),
                child: Icon(
                  o.isActive ? Icons.person : Icons.person_off_outlined,
                  size: 18,
                  color: o.isActive ? Colors.blue : Colors.grey,
                ),
              ),
              title: Text(o.name),
              subtitle: Text(
                o.isActive ? 'Active' : 'Inactive account',
                style: TextStyle(
                  fontSize: 12,
                  color: o.isActive ? Colors.grey[600] : Colors.orange,
                ),
              ),
              trailing: IconButton(
                tooltip: 'Unassign',
                icon: const Icon(Icons.link_off, size: 18),
                onPressed: onRemove,
              ),
            )),
      ],
    );
  }
}

class _InspectionSummarySection extends StatelessWidget {
  final List<AmbulanceInspection> inspections;
  final VoidCallback onRecord;

  const _InspectionSummarySection({
    required this.inspections,
    required this.onRecord,
  });

  @override
  Widget build(BuildContext context) {
    if (inspections.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'No inspection recorded. An ambulance that has never been inspected '
            'is not covered by an inspection rule, but recording one is required '
            'for a complete compliance trail.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onRecord,
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Record inspection'),
          ),
        ],
      );
    }

    final latest = inspections.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _OutcomeChip(outcome: latest.outcome),
            const Spacer(),
            Text(
              _formatDate(latest.inspectedAt),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...inspections.take(3).skip(1).map(
              (i) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    _OutcomeChip(outcome: i.outcome, compact: true),
                    const SizedBox(width: 8),
                    Text(
                      _formatDate(i.inspectedAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        if (inspections.length > 3) ...[
          const SizedBox(height: 6),
          Text(
            '+ ${inspections.length - 3} earlier',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ],
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _OutcomeChip extends StatelessWidget {
  final InspectionOutcome outcome;
  final bool compact;

  const _OutcomeChip({required this.outcome, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final color = switch (outcome) {
      InspectionOutcome.pass => const Color(0xFF2E7D32),
      InspectionOutcome.conditionalPass => const Color(0xFFEF6C00),
      InspectionOutcome.fail => const Color(0xFFD32F2F),
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        outcome.label,
        style: TextStyle(
          color: color,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Equipment form used for both creating and editing.
class _EquipmentForm extends ConsumerStatefulWidget {
  final String ambulanceId;
  final Equipment? existing;

  const _EquipmentForm({required this.ambulanceId, this.existing});

  @override
  ConsumerState<_EquipmentForm> createState() => _EquipmentFormState();
}

class _EquipmentFormState extends ConsumerState<_EquipmentForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _qtyController;
  EquipmentCategory _category = EquipmentCategory.medical;
  bool _isMandatory = false;
  bool _isFunctional = true;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? '');
    _qtyController = TextEditingController(text: (e?.quantity ?? 1).toString());
    if (e != null) {
      _category = e.category;
      _isMandatory = e.isMandatory;
      _isFunctional = e.isFunctional;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final qty = int.tryParse(_qtyController.text.trim()) ?? 1;
    final notifier = ref.read(providerNotifierProvider.notifier);
    final existing = widget.existing;

    final Equipment? result;
    if (existing == null) {
      result = await notifier.addEquipment(
        ambulanceId: widget.ambulanceId,
        name: _nameController.text.trim(),
        category: _category,
        quantity: qty,
        isMandatory: _isMandatory,
        isFunctional: _isFunctional,
      );
    } else {
      result = await notifier.updateEquipment(
        equipmentId: existing.id,
        ambulanceId: widget.ambulanceId,
        name: _nameController.text.trim(),
        category: _category,
        quantity: qty,
        isMandatory: _isMandatory,
        isFunctional: _isFunctional,
      );
    }

    if (result != null && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'Add equipment' : 'Edit equipment',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Equipment name',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<EquipmentCategory>(
              value: _category,
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: EquipmentCategory.values
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text(c.label),
                      ))
                  .toList(),
              onChanged: (c) => setState(() => _category = c ?? _category),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _qtyController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantity',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final parsed = int.tryParse(v?.trim() ?? '');
                if (parsed == null || parsed < 1) {
                  return 'Quantity must be at least 1';
                }
                return null;
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mandatory for dispatch'),
              subtitle: const Text(
                'A mandatory item that is missing or non-functional blocks '
                'automatic matching.',
                style: TextStyle(fontSize: 12),
              ),
              value: _isMandatory,
              onChanged: (v) => setState(() => _isMandatory = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Functional'),
              value: _isFunctional,
              onChanged: (v) => setState(() => _isFunctional = v),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _submit,
              child: Text(widget.existing == null ? 'Add equipment' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
