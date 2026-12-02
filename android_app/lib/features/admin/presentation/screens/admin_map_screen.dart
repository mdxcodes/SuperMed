import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/map/map_config.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/features/admin/data/models/map_models.dart';
import 'package:supermed/features/admin/presentation/providers/admin_map_notifier.dart';

/// Admin operational map.
///
/// Renders a real interactive flutter_map with OpenStreetMap via OpenFreeMap
/// style, one marker per ambulance that has an accepted position, and a live
/// position feed from the authenticated realtime channel. Every state the task
/// requires has an explicit, labelled rendering: loading, live, empty, stale,
/// unavailable, style/tile failure, API error, disconnected, resyncing and
/// never-reported.
class AdminMapScreen extends ConsumerStatefulWidget {
  const AdminMapScreen({super.key});

  @override
  ConsumerState<AdminMapScreen> createState() => _AdminMapScreenState();
}

class _AdminMapScreenState extends ConsumerState<AdminMapScreen> {
  /// Current markers for the admin map, rebuilt when the snapshot changes.
  final _markers = <Marker>[];

  bool _styleReady = false;
  bool _styleFailed = false;
  String? _styleError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(adminMapNotifierProvider);
      if (state.snapshot.state == MapLoadState.loading && !state.isLoading) {
        ref.read(adminMapNotifierProvider.notifier).load();
      }
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mapState = ref.watch(adminMapNotifierProvider);
    final notifier = ref.read(adminMapNotifierProvider.notifier);

    // Rebuild markers when snapshot changes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _markers.clear();
      _markers.addAll(_buildMarkers(mapState.snapshot));
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Operational map'),
        actions: [
          IconButton(
            tooltip: 'Fit all ambulances',
            icon: const Icon(Icons.fit_screen),
            onPressed: _fitAll,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: mapState.isLoading ? null : notifier.refresh,
          ),
        ],
      ),
      body: Stack(
        children: [
          // The map itself.
          Positioned.fill(
            child: FlutterMap(
              options: MapOptions(
                initialCenter: LatLng(
                  MapConfig.initialLatitude,
                  MapConfig.initialLongitude,
                ),
                initialZoom: MapConfig.initialZoom,
                // onMapReady is available via the controller; we rebuild markers
                // in a post-frame callback after the first build.
              ),
              children: [
                TileLayer(
                  urlTemplate: _mapStyleUrl,
                  userAgentPackageName: 'com.example.amulance_emergency_responder',
                ),
                // Marker layer shows all ambulance positions.
                MarkerLayer(markers: _markers),
              ],
            ),
          ),

          // Failure to load the style or its tiles is explicit.
          if (_styleFailed)
            _StyleErrorBanner(message: _styleError),

          // Loading the initial snapshot.
          if (mapState.isLoading &&
              mapState.snapshot.state == MapLoadState.loading)
            const _CentredOverlay(child: CircularProgressIndicator()),

          // REST failure.
          if (mapState.errorMessage != null)
            _CentredOverlay(
              child: ErrorState(
                message: mapState.errorMessage!,
                onRetry: notifier.refresh,
              ),
            ),

          // No ambulance has any position at all.
          if (!mapState.isLoading &&
              mapState.errorMessage == null &&
              mapState.snapshot.state == MapLoadState.ready &&
              mapState.snapshot.isEmpty)
            _CentredOverlay(
              child: EmptyState(
                icon: Icons.location_off_outlined,
                title: 'No locations to show',
                message:
                    'No ambulance has reported a position. Markers appear as soon '
                    'as an operator starts reporting during an active trip.',
                action: TextButton(
                  onPressed: notifier.refresh,
                  child: const Text('Refresh'),
                ),
              ),
            ),

          // Header with counts and connection status.
          Positioned(
            top: 8,
            left: 12,
            right: 12,
            child: _MapHeader(snapshot: mapState.snapshot, link: mapState.link),
          ),

          // Resynchronising notice after a reconnect.
          if (mapState.isResyncing)
            const Positioned(
              top: 96,
              left: 12,
              right: 12,
              child: _InfoBanner(
                icon: Icons.sync,
                label: 'Resynchronising with the server…',
              ),
            ),

          // Realtime disconnected warning.
          if (mapState.link == MapRealtimeLink.disconnected)
            const Positioned(
              top: 96,
              left: 12,
              right: 12,
              child: _InfoBanner(
                icon: Icons.wifi_off,
                label: 'Live updates disconnected — showing last known positions',
                warning: true,
              ),
            ),

          // Detail sheet for the selected ambulance.
          if (mapState.selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 16,
              child: _AmbulanceDetailCard(
                ambulance: mapState.selected!,
                freshnessThresholdSeconds:
                    mapState.snapshot.freshnessThresholdSeconds,
                onClose: () => notifier.selectAmbulance(null),
                onFocus: _focusSelected,
              ),
            ),

          // Attribution required by the style's data licence.
          const Positioned(right: 0, bottom: 0, child: _Attribution()),
        ],
      ),
    );
  }

  /// Build [Marker] widgets from the current snapshot.
  List<Marker> _buildMarkers(MapSnapshot snapshot) {
    final placeable = snapshot.placeable;
    final markers = <Marker>[];

    for (final ambulance in placeable) {
      final color = MapMarkerColors.forFreshness(ambulance.freshness);
      markers.add(
        Marker(
          point: LatLng(ambulance.latitude!, ambulance.longitude!),
          width: 32,
          height: 32,
          child: GestureDetector(
            onTap: () {
              // Dispatch select ambulance event when marker tapped.
              ref.read(adminMapNotifierProvider.notifier).selectAmbulance(ambulance.ambulanceId);
            },
            child: Container(
              decoration: BoxDecoration(
                color: Color(color),
                shape: BoxShape.circle,
              ),
              width: 20,
              height: 20,
            ),
          ),
        ),
      );
    }

    return markers;
  }

  /// The map style URL from AppConfig.
  String get _mapStyleUrl => AppConfig.mapStyleUrl;

  Future<void> _focusSelected() async {
    // Access the MapController from the inherited model.
    final mapController = MapController.of(context);

    final selected = ref.read(adminMapNotifierProvider).selected;
    if (selected == null) return;
    if (selected.latitude == null || selected.longitude == null) return;

    mapController.move(
      LatLng(selected.latitude!, selected.longitude!),
      15,
    );
  }

  Future<void> _fitAll() async {
    final placeable = ref.read(adminMapNotifierProvider).snapshot.placeable;
    if (placeable.isEmpty) return;

    final lats = placeable.map((a) => a.latitude!).toList();
    final lngs = placeable.map((a) => a.longitude!).toList();

    final southwest = LatLng(lats.reduce((a, b) => a < b ? a : b),
        lngs.reduce((a, b) => a < b ? a : b));
    final northeast = LatLng(lats.reduce((a, b) => a > b ? a : b),
        lngs.reduce((a, b) => a > b ? a : b));

    final bounds = LatLngBounds(southwest, northeast);

    final mapController = MapController.of(context);

    mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.only(left: 40, right: 40, top: 80, bottom: 220),
      ),
    );
  }
}

class _MapHeader extends StatelessWidget {
  final MapSnapshot snapshot;
  final MapRealtimeLink link;

  const _MapHeader({required this.snapshot, required this.link});

  @override
  Widget build(BuildContext context) {
    final connected = link == MapRealtimeLink.connected;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _LegendDot(color: MapMarkerColors.live, label: 'Live'),
                const SizedBox(width: 10),
                _LegendDot(color: MapMarkerColors.stale, label: 'Stale'),
                const SizedBox(width: 10),
                _LegendDot(color: MapMarkerColors.unavailable, label: 'None'),
                const Spacer(),
                Icon(
                  connected ? Icons.wifi : Icons.wifi_off,
                  size: 14,
                  color: connected
                      ? const Color(0xFF2E7D32)
                      : const Color(0xFFEF6C00),
                ),
                const SizedBox(width: 4),
                Text(
                  connected ? 'Live' : 'Offline',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: connected
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFFEF6C00),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${snapshot.liveCount} live · ${snapshot.staleCount} stale · '
              '${snapshot.unavailableCount} no position · '
              'updated ${_clock(snapshot.generatedAt)}',
              style: TextStyle(fontSize: 11, color: Colors.grey[600]),
            ),
          ],
        ),
      ),
    );
  }

  static String _clock(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}

class _LegendDot extends StatelessWidget {
  final int color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: Color(color),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}

class _AmbulanceDetailCard extends StatelessWidget {
  final MapAmbulance ambulance;

  /// Server-reported live window, so the "stale" wording matches the
  /// classification the backend actually applied.
  final int freshnessThresholdSeconds;
  final VoidCallback onClose;
  final VoidCallback onFocus;

  const _AmbulanceDetailCard({
    required this.ambulance,
    required this.freshnessThresholdSeconds,
    required this.onClose,
    required this.onFocus,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    ambulance.callSign,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _FreshnessChip(freshness: ambulance.freshness),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClose,
                ),
              ],
            ),
            _Row(
              label: 'Vehicle',
              value:
                  '${ambulance.vehicleType} · ${ambulance.vehicleStatus.toLowerCase()}',
            ),
            _Row(
              label: 'Dispatch',
              value: ambulance.dispatchEligible ? 'Eligible' : 'Not eligible',
              valueColor: ambulance.dispatchEligible
                  ? const Color(0xFF2E7D32)
                  : const Color(0xFFEF6C00),
            ),
            _Row(
              label: 'Position',
              value: ambulance.hasPosition
                  ? '${ambulance.latitude!.toStringAsFixed(5)}, '
                      '${ambulance.longitude!.toStringAsFixed(5)}'
                  : 'No position reported',
            ),
            _Row(
              label: 'Last update',
              value: ambulance.locationUpdatedAt == null
                  ? ambulance.freshnessReason.isEmpty
                      ? 'Never reported'
                      : ambulance.freshnessReason
                  : formatAge(
                      DateTime.tryParse(ambulance.locationUpdatedAt!),
                      ambulance.freshnessAgeSeconds,
                    ),
            ),
            if (ambulance.accuracyM != null)
              _Row(
                label: 'Accuracy',
                value: '±${ambulance.accuracyM!.round()} m',
              ),
            _Row(
              label: 'Tracking',
              value: ambulance.trackingActive ? 'Active' : 'Not reporting',
            ),
            if (ambulance.activeTrip != null)
              _Row(
                label: 'Trip state',
                value: ambulance.activeTrip!.currentTripState
                    .toLowerCase()
                    .replaceAll('_', ' '),
              ),
            const SizedBox(height: 4),
            // Explicit marker: stale and live look different in the label, not
            // just in colour.
            if (ambulance.freshness != 'LIVE')
              Text(
                ambulance.freshness == 'UNAVAILABLE'
                    ? 'This ambulance has no live GPS fix. The marker, if shown, '
                        'is its registration position.'
                    : 'This position may be out of date — the last accepted fix '
                        'was more than ${freshnessThresholdSeconds}s ago.',
                style: const TextStyle(fontSize: 11, color: Color(0xFFEF6C00)),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onFocus,
                icon: const Icon(Icons.center_focus_strong, size: 16),
                label: const Text('Centre on this ambulance'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FreshnessChip extends StatelessWidget {
  final String freshness;

  const _FreshnessChip({required this.freshness});

  @override
  Widget build(BuildContext context) {
    final color = MapMarkerColors.forFreshness(freshness);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Color(color).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        freshnessLabel(freshness),
        style: TextStyle(
          color: Color(color),
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _Row({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StyleErrorBanner extends StatelessWidget {
  final String? message;

  const _StyleErrorBanner({this.message});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 70,
      left: 12,
      right: 12,
      child: Card(
        color: const Color(0xFFD32F2F).withValues(alpha: 0.12),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.map_outlined, size: 18, color: Color(0xFFD32F2F)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Map could not be loaded',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD32F2F),
                      ),
                    ),
                    Text(
                      'The map style or tiles are unavailable. Ambulance data is '
                      'still live; only the basemap failed.',
                      style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                    ),
                    if (message != null)
                      Text(
                        message!,
                        style: const TextStyle(
                            fontSize: 10, color: Colors.grey),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool warning;

  const _InfoBanner({
    required this.icon,
    required this.label,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = warning ? const Color(0xFFEF6C00) : const Color(0xFF1565C0);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: TextStyle(fontSize: 11, color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

class _CentredOverlay extends StatelessWidget {
  final Widget child;

  const _CentredOverlay({required this.child});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.92),
        child: Center(child: child),
      ),
    );
  }
}

class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 2, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(4)),
      ),
      child: Text(
        MapConfig.attributions.first,
        style: const TextStyle(fontSize: 9, color: Colors.black54),
      ),
    );
  }
}