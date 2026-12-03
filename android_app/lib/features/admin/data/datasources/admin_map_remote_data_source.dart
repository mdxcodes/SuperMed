import 'package:supermed/features/admin/data/models/map_models.dart';
import 'package:dio/dio.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

/// Fetches the initial map snapshot and applies realtime position events.
///
/// Separation of concerns: this class knows about HTTP and about the snapshot
/// schema. It knows nothing about MapLibre, so the map logic can be tested
/// without a native map and the data layer can be tested without a widget.
class AdminMapRemoteDataSource {
  final ApiClient _apiClient;

  AdminMapRemoteDataSource(this._apiClient);

  /// GET /admin/locations — the map's initial state.
  Future<MapSnapshot> getLocations() async {
    try {
      final response = await _apiClient.dio.get('/admin/locations');
      return MapSnapshot.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  EmergencyException _handleError(DioException e) {
    if (e.type == DioExceptionType.badResponse) {
      final statusCode = e.response?.statusCode;
      final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ??
          'Could not load ambulance locations';
      if (statusCode == 403) return EmergencyException.forbidden(message);
      if (statusCode == 404) return EmergencyException.notFound(message);
      if (statusCode == 401) return EmergencyException.unauthorized(message);
      return EmergencyException.server(message);
    }
    return EmergencyException.network();
  }
}
