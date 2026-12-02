import 'package:supermed/data/admin/datasources/admin_remote_data_source.dart';
import 'package:supermed/data/admin/models/admin_models.dart';

/// Use cases for the Admin Command Center.
///
/// Thin wrappers over the remote data source, mirroring the existing auth,
/// traffic and provider use-case structure.
class AdminUseCases {
  final AdminRemoteDataSource _remote;

  AdminUseCases(this._remote);

  Future<AdminOverview> getOverview() => _remote.getOverview();

  Future<List<AdminEmergency>> getEmergencies({
    String? status,
    String? priority,
    String? type,
    String? search,
    int limit = 50,
    int offset = 0,
  }) =>
      _remote.getEmergencies(
        status: status,
        priority: priority,
        type: type,
        search: search,
        limit: limit,
        offset: offset,
      );

  Future<AdminEmergency> getEmergency(String emergencyId) =>
      _remote.getEmergency(emergencyId);

  Future<void> cancelEmergency(String emergencyId, String reason) =>
      _remote.cancelEmergency(emergencyId, reason);

  Future<List<AdminAmbulance>> getFleet() => _remote.getFleet();

  Future<List<AdminProviderSummary>> getProviders() => _remote.getProviders();

  Future<List<AdminUser>> getUsers({
    String? role,
    bool? isActive,
    String? search,
  }) =>
      _remote.getUsers(role: role, isActive: isActive, search: search);

  Future<AdminUser> createUser({
    required String email,
    required String password,
    required String name,
    required StaffRole role,
    String? phone,
  }) =>
      _remote.createUser(
        email: email,
        password: password,
        name: name,
        role: role,
        phone: phone,
      );

  Future<AdminUser> updateUser({
    required String userId,
    StaffRole? role,
    bool? isActive,
  }) =>
      _remote.updateUser(userId: userId, role: role, isActive: isActive);

  Future<List<AdminAuditEntry>> getAuditLogs({int limit = 50}) =>
      _remote.getAuditLogs(limit: limit);
}
