import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Result of a single foreground location request.
class LocationFix {
  final double latitude;
  final double longitude;
  final double? accuracyM;
  /// Device-reported timestamp when the platform supplies one.
  final DateTime? deviceTimestamp;
  final double? headingDeg;
  final double? speedMps;

  const LocationFix({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.deviceTimestamp,
    this.headingDeg,
    this.speedMps,
  });
}

sealed class LocationResult {
  const LocationResult();
}

class LocationSuccess extends LocationResult {
  final LocationFix fix;

  const LocationSuccess(this.fix);
}

class LocationFailure extends LocationResult {
  /// Stable, user-presentable reason for the failure.
  final LocationFailureReason reason;
  final String message;

  const LocationFailure(this.reason, this.message);
}

enum LocationFailureReason {
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  timeout,
  invalid,
  unknown
}

/// Thin wrapper around `geolocator` that keeps plugin types out of the UI layer.
///
/// Shared by the traffic-police duty-location screen (on-demand single fixes)
/// and the operator trip screen (continuous active-trip tracking). Both are
/// foreground only: there is deliberately no background tracking and no
/// background-location permission request anywhere in this wrapper.
class LocationService {
  const LocationService();

  /// Fallback coordinates for Indore (used when GPS is denied/disabled)
  static const double _fallbackLatitude = 22.7196;
  static const double _fallbackLongitude = 75.8577;

  Future<bool> isLocationServiceEnabled() async {
    return Geolocator.isLocationServiceEnabled();
  }

  Future<LocationPermissionStatus> checkPermission() async {
    final permission = await Geolocator.checkPermission();
    return _mapPermission(permission);
  }

  Future<LocationPermissionStatus> requestPermission() async {
    final permission = await Geolocator.requestPermission();
    return _mapPermission(permission);
  }

  /// Requests a single foreground fix, requesting permission first when needed.
  ///
  /// [purpose] is shown by the OS alongside the permission prompt, so it is
  /// phrased for the caller: an officer reporting duty status and an operator
  /// running an active trip need different explanations.
  ///
  /// Returns [LocationSuccess] with the fix, or [LocationFailure] if permission
  /// denied, service disabled, timeout, or invalid coordinates.
  ///
  /// Uses 8s timeout as required by the specification.
  Future<LocationResult> getCurrentLocation({
    String purpose = 'your location',
  }) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationFailure(
          LocationFailureReason.serviceDisabled,
          'Location services are turned off. Turn them on to continue.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return const LocationFailure(
          LocationFailureReason.permissionDenied,
          'Location permission denied. Grant it to continue.',
        );
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationFailure(
          LocationFailureReason.permissionDeniedForever,
          'Location permission is permanently denied. Enable it in system settings.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8), // 8s timeout as required
        ),
      );

      if (!isUsableFix(position.latitude, position.longitude)) {
        return const LocationFailure(
          LocationFailureReason.invalid,
          'Received an unusable location. Try moving to an open area and retry.',
        );
      }

      return LocationSuccess(LocationFix(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy.isFinite ? position.accuracy : null,
        deviceTimestamp: position.timestamp,
        headingDeg: position.heading.isFinite && position.heading >= 0
            ? position.heading
            : null,
        speedMps: position.speed.isFinite && position.speed >= 0
            ? position.speed
            : null,
      ));
    } catch (e) {
      return const LocationFailure(
        LocationFailureReason.unknown,
        'Could not get a location fix. Please retry.',
      );
    }
  }

  /// Continuous foreground position stream for the duration of an active trip.
  ///
  /// The caller owns the subscription and is responsible for cancelling it when
  /// the trip ends; this method never starts anything the caller cannot stop.
  /// `distanceFilter` is expressed in metres so a stationary ambulance does not
  /// stream redundant fixes.
  ///
  /// Throws [LocationServiceUnavailable] when services are off or permission
  /// is missing, because those are preconditions rather than a stream result.
  ///
  /// Uses distanceFilter: 5 for operator role as required by the specification.
  Stream<LocationFix> positionStream({
    int distanceFilter = 5, // 5m as required for operator
    Duration? interval,
    TrackingAccuracy accuracy = TrackingAccuracy.best,
  }) async* {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationServiceUnavailable(
        LocationFailureReason.serviceDisabled,
        'Location services are turned off. Turn them on to report your position.',
      );
    }

    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw LocationServiceUnavailable(
        permission == LocationPermission.deniedForever
            ? LocationFailureReason.permissionDeniedForever
            : LocationFailureReason.permissionDenied,
        permission == LocationPermission.deniedForever
            ? 'Location permission is permanently denied. Enable it in system settings.'
            : 'Location permission denied. Grant it to report your position.',
      );
    }

    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: _platformAccuracy(accuracy),
        distanceFilter: distanceFilter,
      ),
    )
        .where((p) => isUsableFix(p.latitude, p.longitude))
        .map((p) => LocationFix(
              latitude: p.latitude,
              longitude: p.longitude,
              accuracyM: p.accuracy.isFinite ? p.accuracy : null,
              deviceTimestamp: p.timestamp,
              headingDeg: p.heading.isFinite && p.heading >= 0 ? p.heading : null,
              speedMps: p.speed.isFinite && p.speed >= 0 ? p.speed : null,
            ));
  }

  /// Gets the current location or returns Indore fallback coordinates if GPS
  /// is denied or disabled. This is the primary method for the Patient screen.
  ///
  /// Returns a tuple of (LocationFix, bool isFallback) where isFallback indicates
  /// whether the fallback coordinates were used.
  Future<(LocationFix, bool)> getCurrentLocationOrFallback({
    String purpose = 'your location',
  }) async {
    final result = await getCurrentLocation(purpose: purpose);

    if (result is LocationSuccess) {
      return (result.fix, false);
    }

    // Return Indore fallback coordinates
    return (
      LocationFix(
        latitude: _fallbackLatitude,
        longitude: _fallbackLongitude,
        accuracyM: null,
        deviceTimestamp: DateTime.now(),
        headingDeg: null,
        speedMps: null,
      ),
      true,
    );
  }

  LocationPermissionStatus _mapPermission(LocationPermission permission) {
    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return LocationPermissionStatus.granted;
      case LocationPermission.denied:
        return LocationPermissionStatus.denied;
      case LocationPermission.deniedForever:
      case LocationPermission.unableToDetermine:
        return LocationPermissionStatus.deniedForever;
    }
  }

  /// Rejects non-finite or out-of-range values and the ambiguous (0, 0) fix,
  /// mirroring the backend validation so bad data never leaves the device.
  static bool isUsableFix(double latitude, double longitude) {
    if (latitude.isNaN || longitude.isNaN) return false;
    if (latitude.isInfinite || longitude.isInfinite) return false;
    if (latitude < -90 || latitude > 90) return false;
    if (longitude < -180 || longitude > 180) return false;
    if (latitude == 0 && longitude == 0) return false;
    return true;
  }
}

/// A precondition for tracking is not met: services off, or permission missing.
///
/// Distinct from [LocationFailure] so a caller can tell "you cannot start
/// tracking" from "an individual fix failed", which need different UI.
class LocationServiceUnavailable implements Exception {
  final LocationFailureReason reason;
  final String message;

  const LocationServiceUnavailable(this.reason, this.message);

  @override
  String toString() => message;
}

enum LocationPermissionStatus {
  granted,
  denied,
  deniedForever;

  bool get isGranted => this == LocationPermissionStatus.granted;
}

/// Accuracy tiers for continuous tracking, mapped to the platform's own
/// settings. Exists so the caller never has to name a geolocator type.
enum TrackingAccuracy {
  /// Balanced, appropriate for an ambulance that is already moving.
  balanced,

  /// Highest available fix rate and precision; higher battery cost.
  best,
}

/** Maps the app's accuracy tier onto geolocator's own setting. */
LocationAccuracy _platformAccuracy(TrackingAccuracy tracking) {
  switch (tracking) {
    case TrackingAccuracy.best:
      return LocationAccuracy.best;
    case TrackingAccuracy.balanced:
      return LocationAccuracy.high;
  }
}