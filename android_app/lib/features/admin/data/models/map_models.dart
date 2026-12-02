import 'package:latlong2/latlong.dart';

/// A single ambulance's live position as reported by the admin snapshot.
///
/// Carries only what the map needs: identity, operational status, the accepted
/// position, and the metadata required to classify freshness. No patient
/// contact or clinical data is present anywhere in this type.
class MapAmbulance {
  final String ambulanceId;
  final String callSign;
  final String vehicleType;
  final String vehicleStatus;
  final bool dispatchEligible;

  final double? latitude;
  final double? longitude;
  final double? accuracyM;
  final String? locationUpdatedAt;
  final String? deviceReportedAt;

  /// LIVE | STALE | UNAVAILABLE.
  final String freshness;
  final int? freshnessAgeSeconds;
  final String freshnessReason;

  final bool trackingActive;
  final MapTripSummary? activeTrip;

  const MapAmbulance({
    required this.ambulanceId,
    required this.callSign,
    required this.vehicleType,
    required this.vehicleStatus,
    required this.dispatchEligible,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.locationUpdatedAt,
    this.deviceReportedAt,
    required this.freshness,
    this.freshnessAgeSeconds,
    required this.freshnessReason,
    required this.trackingActive,
    this.activeTrip,
  });

  bool get hasPosition => latitude != null && longitude != null;

  bool get isLive => freshness == 'LIVE';

  /// An ambulance is selectable only when it has a position to show.
  bool get isPlaceable => hasPosition;

  factory MapAmbulance.fromJson(Map<String, dynamic> json) {
    final position = (json['position'] as Map?)?.cast<String, dynamic>();
    final trip = (json['activeTrip'] as Map?)?.cast<String, dynamic>();

    return MapAmbulance(
      ambulanceId: json['ambulanceId'] as String? ?? '',
      callSign: json['callSign'] as String? ?? '',
      vehicleType: json['type'] as String? ?? '',
      vehicleStatus: json['vehicleStatus'] as String? ?? '',
      dispatchEligible: json['dispatchEligible'] as bool? ?? false,
      latitude: (position?['latitude'] as num?)?.toDouble(),
      longitude: (position?['longitude'] as num?)?.toDouble(),
      accuracyM: (json['accuracyM'] as num?)?.toDouble(),
      locationUpdatedAt: json['locationUpdatedAt'] as String?,
      deviceReportedAt: json['deviceReportedAt'] as String?,
      freshness: json['freshness'] as String? ?? 'UNAVAILABLE',
      freshnessAgeSeconds: (json['freshnessAgeSeconds'] as num?)?.toInt(),
      freshnessReason: json['freshnessReason'] as String? ?? '',
      trackingActive: json['trackingActive'] as bool? ?? false,
      activeTrip: trip == null ? null : MapTripSummary.fromJson(trip),
    );
  }
}

/// Condensed assignment info shown on a marker's detail sheet.
class MapTripSummary {
  final String assignmentId;
  final String assignmentStatus;
  final String currentTripState;

  const MapTripSummary({
    required this.assignmentId,
    required this.assignmentStatus,
    required this.currentTripState,
  });

  factory MapTripSummary.fromJson(Map<String, dynamic> json) =>
      MapTripSummary(
        assignmentId: json['assignmentId'] as String? ?? '',
        assignmentStatus: json['assignmentStatus'] as String? ?? '',
        currentTripState: json['currentTripState'] as String? ?? '',
      );
}

/// Map view state, so the screen can distinguish every required UI case.
enum MapLoadState { loading, ready, error }

/// The admin map's aggregate snapshot.
class MapSnapshot {
  final MapLoadState state;
  final List<MapAmbulance> ambulances;
  final int liveCount;
  final int staleCount;
  final int unavailableCount;
  final int totalCount;
  final int freshnessThresholdSeconds;
  final DateTime generatedAt;
  final String? errorMessage;

  const MapSnapshot({
    this.state = MapLoadState.loading,
    this.ambulances = const [],
    this.liveCount = 0,
    this.staleCount = 0,
    this.unavailableCount = 0,
    this.totalCount = 0,
    this.freshnessThresholdSeconds = 60,
    required this.generatedAt,
    this.errorMessage,
  });

  factory MapSnapshot.fromJson(Map<String, dynamic> json) {
    final raw = json['locations'] as List? ?? const [];
    final ambulances = raw
        .whereType<Map<String, dynamic>>()
        .map(MapAmbulance.fromJson)
        .toList(growable: false);

    final counts =
        (json['counts'] as Map?)?.cast<String, dynamic>() ?? const {};

    return MapSnapshot(
      state: MapLoadState.ready,
      ambulances: ambulances,
      liveCount: (counts['live'] as num?)?.toInt() ?? 0,
      staleCount: (counts['stale'] as num?)?.toInt() ?? 0,
      unavailableCount: (counts['unavailable'] as num?)?.toInt() ?? 0,
      totalCount: (json['total'] as num?)?.toInt() ?? ambulances.length,
      freshnessThresholdSeconds:
          (json['freshnessThresholdSeconds'] as num?)?.toInt() ?? 60,
      generatedAt: DateTime.tryParse(json['generatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  MapSnapshot copyWith({MapLoadState? state, String? errorMessage}) =>
      MapSnapshot(
        state: state ?? this.state,
        ambulances: ambulances,
        liveCount: liveCount,
        staleCount: staleCount,
        unavailableCount: unavailableCount,
        totalCount: totalCount,
        freshnessThresholdSeconds: freshnessThresholdSeconds,
        generatedAt: generatedAt,
        errorMessage: errorMessage ?? this.errorMessage,
      );

  static MapSnapshot error(String message) => MapSnapshot(
        state: MapLoadState.error,
        generatedAt: DateTime.now(),
        errorMessage: message,
      );

  /// True when nothing at all can be drawn.
  bool get isEmpty =>
      totalCount == 0 || ambulances.every((a) => !a.hasPosition);

  /// Ambulances that have a drawable position.
  List<MapAmbulance> get placeable =>
      ambulances.where((a) => a.hasPosition).toList(growable: false);
}

/// Colour for a marker, chosen so status is never conveyed by colour alone —
/// the marker label and the detail sheet both restate it in text.
abstract class MapMarkerColors {
  static const int live = 0xFF2E7D32;
  static const int stale = 0xFFEF6C00;
  static const int unavailable = 0xFF9E9E9E;

  static int forFreshness(String freshness) {
    switch (freshness) {
      case 'LIVE':
        return live;
      case 'STALE':
        return stale;
      default:
        return unavailable;
    }
  }
}

/// Human-readable freshness label, never colour-only.
String freshnessLabel(String freshness) {
  switch (freshness) {
    case 'LIVE':
      return 'Live';
    case 'STALE':
      return 'Stale';
    default:
      return 'No live position';
  }
}

/// Compact age text, e.g. "just now", "45s ago", "4m 20s ago".
String formatAge(DateTime? updatedAt, int? ageSeconds) {
  final reference = updatedAt ?? DateTime.now();
  final seconds = ageSeconds ?? DateTime.now().difference(reference).inSeconds;

  if (seconds < 5) return 'just now';
  if (seconds < 60) return '${seconds}s ago';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '${minutes}m ${seconds % 60}s ago';
  return '${minutes ~/ 60}h ${minutes % 60}m ago';
}
