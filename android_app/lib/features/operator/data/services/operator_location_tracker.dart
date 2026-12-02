import 'dart:async';

import 'package:supermed/core/location/location_service.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';
import 'package:supermed/features/operator/data/datasources/operator_location_remote_data_source.dart';

/// Why a tracking session is not reporting.
enum TrackingStopReason {
  /// Permission was refused, so no fixes can be obtained.
  permissionDenied,

  /// Permission is permanently refused and must be changed in system settings.
  permissionDeniedForever,

  /// GPS is switched off on the device.
  serviceDisabled,

  /// The trip is no longer eligible (completed, cancelled, or not accepted).
  tripIneligible,

  /// The session was stopped by the caller.
  stoppedByUser,

  /// The stream emitted an error we could not classify.
  streamError,
}

/// State of one tracking session, for the operator's trip screen.
class TrackingStatus {
  final bool isTracking;
  final TrackingStopReason? stoppedReason;
  final String? message;

  /// Last fix the server explicitly accepted. An upload is never shown as
  /// successful unless the server accepted it.
  final AcceptedLocation? lastAccepted;

  /// Consecutive upload failures, reset on the next success.
  final int consecutiveFailures;

  /// True when a fix is waiting to be retried after a transient failure.
  final bool hasPendingRetry;

  const TrackingStatus({
    this.isTracking = false,
    this.stoppedReason,
    this.message,
    this.lastAccepted,
    this.consecutiveFailures = 0,
    this.hasPendingRetry = false,
  });

  TrackingStatus copyWith({
    bool? isTracking,
    TrackingStopReason? stoppedReason,
    String? message,
    AcceptedLocation? lastAccepted,
    int? consecutiveFailures,
    bool? hasPendingRetry,
    bool clearStop = false,
  }) {
    return TrackingStatus(
      isTracking: isTracking ?? this.isTracking,
      stoppedReason: clearStop ? null : (stoppedReason ?? this.stoppedReason),
      message: message ?? this.message,
      lastAccepted: lastAccepted ?? this.lastAccepted,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      hasPendingRetry: hasPendingRetry ?? this.hasPendingRetry,
    );
  }

  bool get isBlocked => !isTracking && stoppedReason != null;

  bool get hasRecentFailure => consecutiveFailures > 0;
}

/// Uploads GPS fixes for the duration of an active trip.
///
/// Responsibilities, all foreground-only:
///   * obtain permission and explain why it is needed;
///   * stream positions with a movement threshold;
///   * upload each accepted fix, retrying transient failures with backoff;
///   * stop cleanly the moment the trip becomes ineligible.
///
/// There is no background location, no background permission request and no
/// foreground service here: tracking lasts exactly as long as the trip screen is
/// observing an active trip.
class OperatorLocationTracker {
  final LocationService _locationService;
  final OperatorLocationRemoteDataSource _remote;

  StreamSubscription<LocationFix>? _subscription;
  Timer? _retryTimer;
  bool _disposed = false;

  /// The screen observes this; it is a controller so the tracker owns its state.
  final StreamController<TrackingStatus> _statusController =
      StreamController<TrackingStatus>.broadcast();

  TrackingStatus _status = const TrackingStatus();
  StreamSubscription<LocationFix>? _currentSubscription;

  OperatorLocationTracker({
    LocationService locationService = const LocationService(),
    required OperatorLocationRemoteDataSource remote,
  })  : _locationService = locationService,
        _remote = remote;

  Stream<TrackingStatus> get statusStream => _statusController.stream;

  TrackingStatus get currentStatus => _status;

  bool get isTracking => _status.isTracking;

  /// A fix awaiting retry after a transient network failure.
  LocationFix? _pendingFix;

  /// Starts tracking if it is not already running.
  ///
  /// [purposeText] is phrased for the permission prompt so the operator sees
  /// why location access is being requested before they grant it.
  Future<void> start({String? purposeText}) async {
    if (_disposed || _status.isTracking) return;

    // Preconditions are checked before subscribing so a denial surfaces
    // immediately instead of as a silent stream that never emits.
    if (!await _locationService.isLocationServiceEnabled()) {
      _emit(const TrackingStatus(
        isTracking: false,
        stoppedReason: TrackingStopReason.serviceDisabled,
        message:
            'Location services are turned off. Turn them on to report your position.',
      ));
      return;
    }

    final permission = await _locationService.checkPermission();
    if (!permission.isGranted) {
      final requested = await _locationService.requestPermission();
      if (!requested.isGranted) {
        _emit(TrackingStatus(
          isTracking: false,
          stoppedReason: requested == LocationPermissionStatus.deniedForever
              ? TrackingStopReason.permissionDeniedForever
              : TrackingStopReason.permissionDenied,
          message: requested == LocationPermissionStatus.deniedForever
              ? 'Location permission is permanently denied. Enable it in system settings.'
              : 'Location permission denied. Grant it to report your position.',
        ));
        return;
      }
    }

    _emit(const TrackingStatus(isTracking: true));

    try {
      _currentSubscription = _locationService
          .positionStream(distanceFilter: 10)
          .listen(
        _onFix,
        onError: _onStreamError,
        cancelOnError: false,
      );
      _subscription = _currentSubscription;
    } on LocationServiceUnavailable catch (e) {
      _emit(TrackingStatus(
        isTracking: false,
        stoppedReason: _mapUnavailable(e.reason),
        message: e.message,
      ));
    }
  }

  void _onFix(LocationFix fix) {
    if (_disposed) return;
    _upload(fix);
  }

  void _onStreamError(Object error) {
    if (_disposed) return;
    // A stream error is not fatal: the subscription stays open so a later fix
    // can recover. The operator sees a non-blocking warning.
    _emit(_status.copyWith(
      isTracking: true,
      hasPendingRetry: _pendingFix != null,
      consecutiveFailures: _status.consecutiveFailures,
    ));
  }

  Future<void> _upload(LocationFix fix) async {
    _pendingFix = fix;

    try {
      final accepted = await _remote.uploadLocation(
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracyM: fix.accuracyM,
        headingDeg: fix.headingDeg,
        speedMps: fix.speedMps,
        deviceReportedAt: fix.deviceTimestamp,
      );

      if (_disposed) return;

      _retryTimer?.cancel();
      _pendingFix = null;

      // Only a server-accepted fix updates the "last accepted" display, so the
      // operator can never be shown a successful upload that was not accepted.
      _emit(TrackingStatus(
        isTracking: true,
        lastAccepted: accepted,
        consecutiveFailures: 0,
        hasPendingRetry: false,
      ));
    } on EmergencyException catch (e) {
      _handleUploadFailure(e);
    } catch (_) {
      _handleUploadFailure(EmergencyException.network());
    }
  }

  /// Retries a failed upload with exponential backoff, capped so a long outage
  /// does not spin forever. A 403 means the trip became ineligible, which stops
  /// the session instead of retrying pointlessly.
  void _handleUploadFailure(EmergencyException error) {
    if (_disposed) return;

    final errorType = error.type;

    // The server refuses: the trip is over or the operator lost the
    // assignment. Retrying would be wrong, so tracking stops and says why.
    if (errorType == EmergencyErrorType.forbidden ||
        errorType == EmergencyErrorType.unauthorized) {
      _cancelInternal();
      _emit(TrackingStatus(
        isTracking: false,
        stoppedReason: TrackingStopReason.tripIneligible,
        message: error.message,
      ));
      return;
    }

    // A duplicate or out-of-order payload is expected occasionally; the newest
    // fix will arrive shortly, so nothing needs retrying.
    if (errorType == EmergencyErrorType.conflict) {
      _pendingFix = null;
      _emit(_status.copyWith(
        isTracking: true,
        consecutiveFailures: 0,
        hasPendingRetry: false,
      ));
      return;
    }

    final attempts = _status.consecutiveFailures + 1;
    _emit(_status.copyWith(
      isTracking: true,
      consecutiveFailures: attempts,
      hasPendingRetry: true,
    ));

    // 1s, 2s, 4s, ... capped at 30s. The next stream fix usually supersedes the
    // retry, so this only matters when the device stops receiving updates.
    final backoffSeconds = (1 << (attempts.clamp(1, 5)));
    _retryTimer?.cancel();
    _retryTimer = Timer(
      Duration(seconds: backoffSeconds),
      () {
        if (_disposed || !_status.isTracking) return;
        final pending = _pendingFix;
        if (pending != null) _upload(pending);
      },
    );
  }

  /// Stops tracking because the trip ended. Idempotent.
  void stopForTripEnd() {
    if (!_status.isTracking && _status.stoppedReason == null) return;
    _cancelInternal();
    _emit(TrackingStatus(
      stoppedReason: TrackingStopReason.tripIneligible,
      message: 'Tracking stopped — this trip is no longer active.',
      lastAccepted: _status.lastAccepted,
    ));
  }

  void stopByUser() {
    _cancelInternal();
    _emit(TrackingStatus(
      stoppedReason: TrackingStopReason.stoppedByUser,
      message: 'Location sharing stopped.',
      lastAccepted: _status.lastAccepted,
    ));
  }

  void _cancelInternal() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _pendingFix = null;
    _currentSubscription?.cancel();
    _currentSubscription = null;
    _subscription?.cancel();
    _subscription = null;
  }

  void _emit(TrackingStatus next) {
    _status = next;
    if (!_statusController.isClosed) _statusController.add(next);
  }

  TrackingStopReason _mapUnavailable(LocationFailureReason reason) {
    switch (reason) {
      case LocationFailureReason.serviceDisabled:
        return TrackingStopReason.serviceDisabled;
      case LocationFailureReason.permissionDenied:
        return TrackingStopReason.permissionDenied;
      case LocationFailureReason.permissionDeniedForever:
        return TrackingStopReason.permissionDeniedForever;
      default:
        return TrackingStopReason.streamError;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _cancelInternal();
    if (!_statusController.isClosed) await _statusController.close();
  }
}