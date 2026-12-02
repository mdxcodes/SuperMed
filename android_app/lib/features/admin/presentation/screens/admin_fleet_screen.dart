import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';

/// Administrative fleet view: every ambulance with availability, equipment,
/// operator assignment and latest inspection eligibility.
///
/// Read-only. Provider-scoped ownership stays enforced on /provider and
/// /inspections; this is the separate administrative view.
class AdminFleetScreen extends ConsumerStatefulWidget {
  const AdminFleetScreen({super.key});

  @override
  ConsumerState<AdminFleetScreen> createState() => _AdminFleetScreenState();
}

class _AdminFleetScreenState extends ConsumerState<AdminFleetScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(adminNotifierProvider);
      if (state.fleet.isEmpty && state.providers.isEmpty && !state.isLoading) {
        final notifier = ref.read(adminNotifierProvider.notifier);
        notifier.loadFleet();
        notifier.loadProviders();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);

    final ready = state.fleet.where((a) => a.dispatchEligible).length;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Fleet & providers'),
          bottom: const TabBar(
            tabs: [Tab(text: 'Ambulances'), Tab(text: 'Providers')],
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: state.isLoading
                  ? null
                  : () {
                      notifier.loadFleet();
                      notifier.loadProviders();
                    },
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.local_shipping, size: 16, color: Colors.grey[600]),
                  const SizedBox(width: 6),
                  Text(
                    '${state.fleet.length} vehicles  •  $ready dispatch-ready',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, size: 16, color: Color(0xFFD32F2F)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(state.error!, style: const TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [_buildAmbulances(state, notifier), _buildProviders(state, notifier)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAmbulances(AdminState state, AdminNotifier notifier) {
    if (state.isLoading && state.fleet.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.fleet.isEmpty) {
      return EmptyState(
        icon: Icons.local_shipping_outlined,
        title: 'No ambulances',
        message: 'No ambulance has been registered on this platform.',
        action: TextButton(
          onPressed: notifier.loadFleet,
          child: const Text('Refresh'),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: notifier.loadFleet,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: state.fleet.length,
        itemBuilder: (context, i) => _AmbulanceCard(ambulance: state.fleet[i]),
      ),
    );
  }

  Widget _buildProviders(AdminState state, AdminNotifier notifier) {
    if (state.providers.isEmpty) {
      return EmptyState(
        icon: Icons.business_outlined,
        title: 'No providers',
        message: 'No ambulance provider has been onboarded yet.',
        action: TextButton(
          onPressed: notifier.loadProviders,
          child: const Text('Refresh'),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: notifier.loadProviders,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: state.providers.length,
        itemBuilder: (context, i) => _ProviderCard(provider: state.providers[i]),
      ),
    );
  }
}

class _AmbulanceCard extends StatelessWidget {
  final AdminAmbulance ambulance;

  const _AmbulanceCard({required this.ambulance});

  @override
  Widget build(BuildContext context) {
    final eligible = ambulance.dispatchEligible;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: (eligible ? const Color(0xFF2E7D32) : Colors.orange)
                      .withValues(alpha: 0.15),
                  child: Icon(
                    eligible ? Icons.check : Icons.error_outline,
                    size: 18,
                    color: eligible ? const Color(0xFF2E7D32) : Colors.orange,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ambulance.callSign,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${ambulance.type}  •  ${ambulance.providerName ?? 'No provider'}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    ambulance.status.toLowerCase().replaceAll('_', ' '),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (ambulance.capabilities.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children:
                    ambulance.capabilities.map((c) => Chip(label: Text(c), visualDensity: VisualDensity.compact)).toList(),
              ),
            ],
            const SizedBox(height: 10),
            _MiniRow(
              icon: Icons.person_outline,
              text: ambulance.operators.isEmpty
                  ? 'No operator assigned'
                  : 'Operator: ${ambulance.operators.join(', ')}',
            ),
            _MiniRow(
              icon: Icons.inventory_2_outlined,
              text: ambulance.equipment.isEmpty
                  ? 'No equipment recorded'
                  : '${ambulance.equipment.length} equipment items '
                      '(${ambulance.equipment.where((e) => e.isMandatory).length} mandatory)',
            ),
            _MiniRow(
              icon: Icons.fact_check_outlined,
              text: ambulance.latestInspection == null
                  ? 'Never inspected'
                  : 'Latest: ${ambulance.latestInspection!.label}',
            ),
            if (!eligible) ...[
              const SizedBox(height: 8),
              Text(
                'Blocking: ${ambulance.blockingReasons.join(', ')}',
                style: const TextStyle(fontSize: 11, color: Color(0xFFD32F2F)),
              ),
            ],
            if (ambulance.blockedEquipment.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Non-functional mandatory: ${ambulance.blockedEquipment.map((e) => e.name).join(', ')}',
                style: const TextStyle(fontSize: 11, color: Color(0xFFEF6C00)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MiniRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 13, color: Colors.grey[500]),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  final AdminProviderSummary provider;

  const _ProviderCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    provider.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (!provider.isActive)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('Inactive',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
            if (provider.accountEmail != null) ...[
              const SizedBox(height: 4),
              Text(
                provider.accountEmail!,
                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                _FleetPill(
                    label: '${provider.fleetTotal} vehicles', color: Colors.blue),
                const SizedBox(width: 8),
                _FleetPill(
                  label: '${provider.fleetDispatchReady} ready',
                  color: const Color(0xFF2E7D32),
                ),
                if (provider.fleetNotEligible > 0) ...[
                  const SizedBox(width: 8),
                  _FleetPill(
                    label: '${provider.fleetNotEligible} blocked',
                    color: const Color(0xFFEF6C00),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FleetPill extends StatelessWidget {
  final String label;
  final Color color;

  const _FleetPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}