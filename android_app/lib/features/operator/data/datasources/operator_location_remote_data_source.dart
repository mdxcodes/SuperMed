import 'package:dio/dio.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

/// Server-confirmed position record for the operator's ambulance.
class AcceptedLocation {
  final String ambulanceId;
  final String callSign;
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String? locationUpdatedAt;
  /// LIVE | STALE | UNAVAILABLE, classified by the server at ingest.
  final String freshness;
  final String? freshnessReason;
  /// True when the server accepted this fix and broadcast it to admins.
  final bool broadcast;

  const AcceptedLocation({
    required this.ambulanceId,
    required this.callSign,
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.locationUpdatedAt,
    required this.freshness,
    this.freshnessReason,
    required this.broadcast,
  });

  factory AcceptedLocation.fromJson(Map<String, dynamic> json) {
    final ambulance = (json['ambulance'] as Map?)?.cast<String, dynamic>() ?? const {};
    final freshness = (json['freshness'] as Map?)?.cast<String, dynamic>() ?? const {};

    return AcceptedLocation(
      ambulanceId: ambulance['id'] as String? ?? '',
      callSign: ambulance['callSign'] as String? ?? '',
      latitude: (ambulance['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (ambulance['longitude'] as num?)?.toDouble() ?? 0,
      accuracyM: (ambulance['accuracyM'] as num?)?.toDouble(),
      locationUpdatedAt: ambulance['locationUpdatedAt'] as String?,
      freshness: freshness['freshness'] as String? ?? 'UNAVAILABLE',
      freshnessReason: freshness['reason'] as String?,
      broadcast: json['broadcast'] as bool? ?? false,
    );
  }
}

/// Uploads the operator's own GPS position to the backend.
///
/// The ambulance is never sent: the server derives it from the caller's active
/// assignment, so this payload cannot be pointed at another operator's vehicle.
class OperatorLocationRemoteDataSource {
  final ApiClient _apiClient;

  OperatorLocationRemoteDataSource(this._apiClient);

  /// POST /operator/me/location
  Future<AcceptedLocation> uploadLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    double? headingDeg,
    double? speedMps,
    DateTime? deviceReportedAt,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        '/operator/me/location',
        data: {
          'latitude': latitude,
          'longitude': longitude,
          if (accuracyM != null) 'accuracyM': accuracyM,
          if (headingDeg != null) 'headingDeg': headingDeg,
          if (speedMps != null) 'speedMps': speedMps,
          if (deviceReportedAt != null)
            'deviceReportedAt': deviceReportedAt.toUtc().toIso8601String(),
        },
      );
      return AcceptedLocation.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  EmergencyException _handleError(DioException e) {
    if (e.type == DioExceptionType.badResponse) {
      final statusCode = e.response?.statusCode;
      final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ??
          'Location upload failed';
      if (statusCode == 403) return EmergencyException.forbidden(message);
      if (statusCode == 404) return EmergencyException.notFound(message);
      if (statusCode == 409) return EmergencyException.conflict(message);
      if (statusCode == 401) return EmergencyException.unauthorized(message);
      return EmergencyException.server(message);
    }
    return EmergencyException.network();
  }
}