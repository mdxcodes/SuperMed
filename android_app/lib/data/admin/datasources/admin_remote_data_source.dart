import 'package:dio/dio.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

/// Remote data source for the Admin Command Center endpoints (`/admin/*`).
///
/// All endpoints here are ADMIN-only server-side. The mobile app gating these
/// screens behind the admin route is convenience, not security: an
/// unauthenticated or non-admin call is rejected by the API itself.
class AdminRemoteDataSource {
  final ApiClient _apiClient;

  AdminRemoteDataSource(this._apiClient);

  /// GET /admin/overview — aggregate command-center summary.
  Future<AdminOverview> getOverview() async {
    try {
      final response = await _apiClient.dio.get('/admin/overview');
      return AdminOverview.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/emergencies — filtered emergency list.
  Future<List<AdminEmergency>> getEmergencies({
    String? status,
    String? priority,
    String? type,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final response = await _apiClient.dio.get(
        '/admin/emergencies',
        queryParameters: {
          if (status != null) 'status': status,
          if (priority != null) 'priority': priority,
          if (type != null) 'type': type,
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          'limit': limit,
          'offset': offset,
        },
      );

      final raw = (response.data as Map<String, dynamic>)['emergencies'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AdminEmergency.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/emergencies/:id — full operational detail.
  Future<AdminEmergency> getEmergency(String emergencyId) async {
    try {
      final response =
          await _apiClient.dio.get('/admin/emergencies/$emergencyId');
      return AdminEmergency.fromJson(
          (response.data as Map<String, dynamic>)['emergency']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /admin/emergencies/:id/cancel — administrative cancellation.
  Future<void> cancelEmergency(String emergencyId, String reason) async {
    try {
      await _apiClient.dio.post(
        '/admin/emergencies/$emergencyId/cancel',
        data: {'reason': reason},
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/fleet — platform-wide ambulance view.
  Future<List<AdminAmbulance>> getFleet() async {
    try {
      final response = await _apiClient.dio.get('/admin/fleet');
      final raw =
          (response.data as Map<String, dynamic>)['ambulances'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AdminAmbulance.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/providers — provider list with fleet summaries.
  Future<List<AdminProviderSummary>> getProviders() async {
    try {
      final response = await _apiClient.dio.get('/admin/providers');
      final raw =
          (response.data as Map<String, dynamic>)['providers'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AdminProviderSummary.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/users — staff and patient accounts.
  ///
  /// The API never returns password hashes; nothing here is capable of
  /// displaying or transmitting authentication material.
  Future<List<AdminUser>> getUsers({
    String? role,
    bool? isActive,
    String? search,
  }) async {
    try {
      final response = await _apiClient.dio.get(
        '/admin/users',
        queryParameters: {
          if (role != null) 'role': role,
          if (isActive != null) 'isActive': isActive.toString(),
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        },
      );

      final raw = (response.data as Map<String, dynamic>)['users'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AdminUser.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /admin/users — create a staff account.
  Future<AdminUser> createUser({
    required String email,
    required String password,
    required String name,
    required StaffRole role,
    String? phone,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        '/admin/users',
        data: {
          'email': email,
          'password': password,
          'name': name,
          'role': role.wireValue,
          if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
      );
      return AdminUser.fromJson(
          (response.data as Map<String, dynamic>)['user'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// PATCH /admin/users/:id — change role or active state.
  Future<AdminUser> updateUser({
    required String userId,
    StaffRole? role,
    bool? isActive,
  }) async {
    try {
      final response = await _apiClient.dio.patch(
        '/admin/users/$userId',
        data: {
          if (role != null) 'role': role.wireValue,
          if (isActive != null) 'isActive': isActive,
        },
      );
      return AdminUser.fromJson(
          (response.data as Map<String, dynamic>)['user'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /admin/audit-logs — administrative action history.
  Future<List<AdminAuditEntry>> getAuditLogs({int limit = 50}) async {
    try {
      final response = await _apiClient.dio.get(
        '/admin/audit-logs',
        queryParameters: {'limit': limit},
      );
      final raw = (response.data as Map<String, dynamic>)['logs'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AdminAuditEntry.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  EmergencyException _handleError(DioException e) {
    if (e.type == DioExceptionType.badResponse) {
      final statusCode = e.response?.statusCode;
      final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ??
          'Admin request failed';
      if (statusCode == 403) return EmergencyException.forbidden(message);
      if (statusCode == 404) return EmergencyException.notFound(message);
      if (statusCode == 409) return EmergencyException.conflict(message);
      if (statusCode == 401) return EmergencyException.unauthorized(message);
      return EmergencyException.server(message);
    }
    return EmergencyException.network();
  }
}