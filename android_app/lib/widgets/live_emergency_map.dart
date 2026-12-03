import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:supermed/services/websocket_manager.dart';

// Export MapController for use by other files (operator_home_screen.dart, etc.)
export 'package:flutter_map/flutter_map.dart' show MapController;

/// Color mapping for route segment statuses.
enum SegmentStatus {
  cleared, prepared, blocked, pending;

  Color get color {
    switch (this) {
      case SegmentStatus.cleared:
        return Colors.green;
      case SegmentStatus.prepared:
        return Colors.orange;
      case SegmentStatus.blocked:
        return Colors.red;
      case SegmentStatus.pending:
        return Colors.blueGrey;
    }
  }
}

extension SegmentStatusX on SegmentStatus {
  Color get color {
    switch (this) {
      case SegmentStatus.cleared:
        return Colors.green;
      case SegmentStatus.prepared:
        return Colors.orange;
      case SegmentStatus.blocked:
        return Colors.red;
      case SegmentStatus.pending:
        return Colors.blueGrey;
    }
  }
}

/// Information about a route segment with its status.
class RouteSegmentInfo {
  final LatLng start;
  final LatLng end;
  final SegmentStatus status;
  final String id;
  final String label;

  const RouteSegmentInfo({
    required this.start,
    required this.end,
    required this.status,
    required this.id,
    required this.label,
  });

  RouteSegmentInfo copyWith({
    LatLng? start,
    LatLng? end,
    SegmentStatus? status,
    String? id,
    String? label,
  }) {
    return RouteSegmentInfo(
      start: start ?? this.start,
      end: end ?? this.end,
      status: status ?? this.status,
      id: id ?? this.id,
      label: label ?? this.label,
    );
  }
}

/// The live emergency map widget that displays:
/// - Base route polyline
/// - Color-coded route segments
/// - Moving ambulance marker with heading rotation
/// - Patient pickup and hospital destination markers
/// - Camera controls and auto-fit bounds
class LiveEmergencyMap extends StatefulWidget {
  final String emergencyId;
  final List<LatLng>? routePolyline; // List of LatLng points
  final List<RouteSegmentInfo> routeSegments;
  final LatLng currentPosition; // Current ambulance GPS position
  final double currentHeading; // Current heading in degrees
  final double currentSpeed; // Current speed in m/s
  final String? ambulanceCallSign;
  final LatLng? patientPickup; // Patient pickup location
  final LatLng? hospitalDestination; // Hospital destination location
  final String? jwtToken; // For WebSocket location updates
  final VoidCallback? onCenterOnAmbulance;
  final bool embeddable; // If true, renders as embeddable widget without Scaffold

  const LiveEmergencyMap({
    super.key,
    required this.emergencyId,
    this.routePolyline,
    required this.routeSegments,
    required this.currentPosition,
    required this.currentHeading,
    required this.currentSpeed,
    this.ambulanceCallSign,
    this.patientPickup,
    this.hospitalDestination,
    this.jwtToken,
    this.onCenterOnAmbulance,
    this.embeddable = false,
  });

  @override
  State<LiveEmergencyMap> createState() => _LiveEmergencyMapState();
}

class _LiveEmergencyMapState extends State<LiveEmergencyMap>
    with SingleTickerProviderStateMixin {
  MapController? _mapController;
  WebSocketManager? _wsManager;
  Timer? _simulateTimer;
  late AnimationController _headingController;
  bool _isSimulating = false;
  late Timer _autoReconnectTimer;

  // Animation state for smooth ambulance movement
  double _animProgress = 0.0;
  LatLng? _animStartPosition;
  LatLng? _animEndPosition;

  // Local state for position that can be updated via WebSocket
  late LatLng _localPosition;
  late double _localHeading;
  double _localSpeed = 0.0;

  @override
  void initState() {
    super.initState();
    _localPosition = widget.currentPosition;
    _localHeading = widget.currentHeading;
    _headingController = AnimationController(vsync: this);
    _initWebSocket();
    _autoReconnectTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      // Periodic health check / reconnect logic
    });
  }

  void _initWebSocket() {
    if (widget.jwtToken != null && widget.jwtToken!.isNotEmpty) {
      WebSocketManager.connect(jwtToken: widget.jwtToken!).then((manager) {
        _wsManager = manager;
        if (mounted) {
          setState(() {});
        }
        _wsManager!.ambulanceLocationStream.listen((event) {
          // Update local position when WebSocket sends location updates
          if (mounted) {
            setState(() {
              _localPosition = LatLng(event.latitude, event.longitude);
              _localHeading = event.heading;
              _localSpeed = event.speed;
            });
          }
        });
      });
    }
  }

  void _startSimulation() {
    final polyline = widget.routePolyline;
    if (polyline == null || polyline.isEmpty) return;

    _isSimulating = true;
    _animProgress = 0.0;
    _animStartPosition = polyline.first;

    _simulateTimer = Timer.periodic(const Duration(milliseconds: 1500), (timer) {
      if (!_isSimulating) {
        timer.cancel();
        return;
      }

      final int pointIndex = _animProgress.toInt();
      if (pointIndex >= polyline.length - 1) {
        // Finished simulation, reset or stop
        _isSimulating = false;
        timer.cancel();
        if (mounted) {
          setState(() {});
        }
        return;
      }

      final start = polyline[pointIndex];
      final end = polyline[pointIndex + 1];

      // Compute heading between points
      final heading = _computeHeading(start, end);
      _animProgress += 1.0;

      // Send location update over WebSocket
      _wsManager?.sendLocationUpdate(
        ambulanceId: widget.ambulanceCallSign ?? 'AMBULANCE-1',
        emergencyId: widget.emergencyId,
        lat: end.latitude,
        lng: end.longitude,
        heading: heading,
        speed: 15.0,
      );

      if (mounted) {
        setState(() {
          _localPosition = end;
          _localHeading = heading;
          _localSpeed = 15.0;
        });
      }
    });
  }

  /// Compute bearing/heading from one lat/lng to another in degrees.
  double _computeHeading(LatLng start, LatLng end) {
    final lat1 = start.latitude * math.pi / 180;
    final lat2 = end.latitude * math.pi / 180;
    final deltaLng = (end.longitude - start.longitude) * math.pi / 180;

    final y = math.sin(deltaLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) *
        math.cos(lat2) * math.cos(deltaLng);

    final bearing = math.atan2(y, x);
    return (bearing * 180 / math.pi + 360) % 360;
  }

  @override
  void dispose() {
    _headingController.dispose();
    _simulateTimer?.cancel();
    _autoReconnectTimer.cancel();
    _wsManager?.dispose();
    super.dispose();
  }

  /// Build a Polyline for a list of points.
  Polyline _buildPolyline(List<LatLng> points, Color color, double width) {
    return Polyline(
      points: points,
      color: color,
      strokeWidth: width,
    );
  }

  /// Build a Marker for a point with optional child widget.
  Marker _buildMarker(LatLng point, double width, double height, Widget? child) {
    return Marker(
      point: point,
      width: width,
      height: height,
      child: child ?? const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final polylinePoints = widget.routePolyline ?? [];
    final segments = widget.routeSegments.isNotEmpty
        ? widget.routeSegments
        : [];

    // Build all markers as a list of Marker objects
    final markers = <Marker>[
      // Ambulance marker with heading rotation
      Marker(
        point: _localPosition,
        width: 40,
        height: 40,
        child: Transform.rotate(
          angle: _localHeading * math.pi / 180,
          child: const Icon(
            Icons.directions_bus,
            color: Colors.white,
            size: 40,
          ),
        ),
      ),
      // Patient pickup marker (red pin)
      if (widget.patientPickup != null)
        Marker(
          point: widget.patientPickup!,
          width: 40,
          height: 40,
          child: const Icon(
            Icons.person_pin,
            color: Colors.red,
            size: 40,
          ),
        ),
      // Hospital destination marker (green cross/hospital pin)
      if (widget.hospitalDestination != null)
        Marker(
          point: widget.hospitalDestination!,
          width: 40,
          height: 40,
          child: const Icon(
            Icons.local_hospital,
            color: Colors.green,
            size: 40,
          ),
        ),
    ];

    // Build polylines
    final polylines = <Polyline>[];

    // Base route polyline
    if (polylinePoints.length >= 2) {
      polylines.add(_buildPolyline(
          polylinePoints, Colors.blue.withValues(alpha: 0.7), 4));
    }

    // Color-coded route segments
    for (final segment in segments) {
      polylines.add(_buildPolyline(
          [segment.start, segment.end],
          _resolveSegmentColor(segment.status).withValues(alpha: 0.8),
          6));
    }

    final mapBody = Stack(
      children: [
        // The OpenStreetMap FlutterMap widget
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter:
                polylinePoints.isNotEmpty ? polylinePoints.first : _localPosition,
            initialZoom: 16.0,
          ),
          children: [
            // OSM Tile layer
            TileLayer(
              urlTemplate:
                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName:
                  'com.supermed.app',
            ),

            // Route polylines
            PolylineLayer(
              polylines: polylines,
            ),

            // Markers
            MarkerLayer(
              markers: markers,
            ),
          ],
        ),
        // Center on ambulance button (only visible in non-embeddable mode)
        if (!widget.embeddable)
          Positioned(
            top: 8,
            right: 8,
            child: FloatingActionButton(
              mini: true,
              child: const Icon(Icons.my_location, size: 20),
              tooltip: 'Center on Ambulance',
              onPressed: widget.onCenterOnAmbulance ?? _centerOnAmbulance,
            ),
          ),
      ],
    );

    if (widget.embeddable) {
      return mapBody;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Emergency Map'),
        actions: [
          // Center on ambulance button
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'Center on Ambulance',
            onPressed: widget.onCenterOnAmbulance ?? _centerOnAmbulance,
          ),
          // Simulate drive toggle for demo
          if (widget.jwtToken != null && widget.jwtToken!.isNotEmpty)
            SwitchListTile(
              title: const Text('Simulate Drive'),
              value: _isSimulating,
              onChanged: (val) {
                setState(() {
                  if (val) {
                    _startSimulation();
                  } else {
                    _isSimulating = false;
                    _simulateTimer?.cancel();
                  }
                });
              },
            ),
        ],
      ),
      body: mapBody,
    );
  }

  /// Center the map camera on the current ambulance position.
  void _centerOnAmbulance() {
    final controller = _mapController;
    if (controller == null) return;
    controller.move(_localPosition, 16.0);
  }
}

/// Live emergency map widget for display (wraps LiveEmergencyMap)
class LiveEmergencyMapWidget extends StatelessWidget {
  final String emergencyId;
  final List<LatLng>? routePolyline;
  final List<RouteSegmentInfo> routeSegments;
  final LatLng currentPosition;
  final double currentHeading;
  final double currentSpeed;
  final String? ambulanceCallSign;
  final LatLng? patientPickup;
  final LatLng? hospitalDestination;
  final String? jwtToken;
  final VoidCallback? onCenterOnAmbulance;

  const LiveEmergencyMapWidget({
    super.key,
    required this.emergencyId,
    this.routePolyline,
    required this.routeSegments,
    required this.currentPosition,
    required this.currentHeading,
    required this.currentSpeed,
    this.ambulanceCallSign,
    this.patientPickup,
    this.hospitalDestination,
    this.jwtToken,
    this.onCenterOnAmbulance,
  });

  @override
  Widget build(BuildContext context) {
    return LiveEmergencyMap(
      emergencyId: emergencyId,
      routePolyline: routePolyline,
      routeSegments: routeSegments,
      currentPosition: currentPosition,
      currentHeading: currentHeading,
      currentSpeed: currentSpeed,
      ambulanceCallSign: ambulanceCallSign,
      patientPickup: patientPickup,
      hospitalDestination: hospitalDestination,
      jwtToken: jwtToken,
      onCenterOnAmbulance: onCenterOnAmbulance,
    );
  }
}
Color _resolveSegmentColor(dynamic status) {
  final v = status?.toString().toLowerCase() ?? "";
  if (v.contains("clear")) return Colors.green;
  if (v.contains("prepar")) return Colors.orange;
  if (v.contains("block")) return Colors.red;
  return Colors.blueGrey;
}
