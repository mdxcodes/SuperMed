import 'package:dio/dio.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/provider/models/provider_models.dart';
import 'package:supermed/domain/emergency/exceptions/emergency_exception.dart';

/// Remote data source for the Ambulance Provider fleet and inspection endpoints.
///
/// Every write returns the server-confirmed record: the provider never trusts an
/// optimistic local guess for anything that affects dispatch eligibility.
class ProviderRemoteDataSource {
  final ApiClient _apiClient;

  ProviderRemoteDataSource(this._apiClient);

  /// GET /provider/profile - the provider's own fleet summary.
  Future<ProviderProfile> getProfile() async {
    try {
      final response = await _apiClient.dio.get('/provider/profile');
      return ProviderProfile.fromJson(
          (response.data as Map<String, dynamic>)['provider']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /provider/ambulances - the provider's fleet with optional filtering.
  Future<List<Ambulance>> getAmbulances({
    String? status,
    String? type,
    String? search,
  }) async {
    try {
      final query = <String, dynamic>{};
      if (status != null) query['status'] = status;
      if (type != null) query['type'] = type;
      if (search != null && search.trim().isNotEmpty) query['search'] = search.trim();

      final response = await _apiClient.dio.get(
        '/provider/ambulances',
        queryParameters: query.isEmpty ? null : query,
      );

      final raw = (response.data as Map<String, dynamic>)['ambulances'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(Ambulance.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /provider/ambulances/:id - one ambulance with full detail.
  Future<Ambulance> getAmbulance(String ambulanceId) async {
    try {
      final response = await _apiClient.dio.get('/provider/ambulances/$ambulanceId');
      return Ambulance.fromJson(
          (response.data as Map<String, dynamic>)['ambulance']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /provider/ambulances - register a new ambulance.
  Future<Ambulance> createAmbulance({
    required String callSign,
    required AmbulanceType type,
    String? providerName,
    double? currentLat,
    double? currentLng,
    List<String> capabilities = const [],
    AmbulanceStatus status = AmbulanceStatus.available,
  }) async {
    try {
      final data = <String, dynamic>{
        'callSign': callSign,
        'type': type.wireValue,
        if (providerName != null) 'providerName': providerName,
        if (currentLat != null) 'currentLat': currentLat,
        if (currentLng != null) 'currentLng': currentLng,
        if (capabilities.isNotEmpty) 'capabilities': capabilities.join(','),
        'status': status.wireValue,
      };
      final response = await _apiClient.dio.post(
        '/provider/ambulances',
        data: data,
      );
      return Ambulance.fromJson(
          (response.data as Map<String, dynamic>)['ambulance']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// PATCH /provider/ambulances/:id - edit an existing ambulance.
  Future<Ambulance> updateAmbulance({
    required String ambulanceId,
    String? callSign,
    AmbulanceType? type,
    String? providerName,
    double? currentLat,
    double? currentLng,
    List<String>? capabilities,
    AmbulanceStatus? status,
    bool? isActive,
  }) async {
    try {
      final data = <String, dynamic>{};
      if (callSign != null) data['callSign'] = callSign;
      if (type != null) data['type'] = type.wireValue;
      if (providerName != null) data['providerName'] = providerName;
      if (currentLat != null) data['currentLat'] = currentLat;
      if (currentLng != null) data['currentLng'] = currentLng;
      if (capabilities != null) data['capabilities'] = capabilities.join(',');
      if (status != null) data['status'] = status.wireValue;
      if (isActive != null) data['isActive'] = isActive;
      final response = await _apiClient.dio.patch(
        '/provider/ambulances/$ambulanceId',
        data: data,
      );
      return Ambulance.fromJson(
          (response.data as Map<String, dynamic>)['ambulance']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// DELETE /provider/ambulances/:id - deactivate the vehicle.
  Future<void> deactivateAmbulance(String ambulanceId) async {
    try {
      await _apiClient.dio.delete('/provider/ambulances/$ambulanceId');
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /provider/ambulances/:id/equipment - the vehicle's equipment.
  Future<List<Equipment>> getEquipment(String ambulanceId) async {
    try {
      final response = await _apiClient.dio
          .get('/provider/ambulances/$ambulanceId/equipment');
      final raw = (response.data as Map<String, dynamic>)['equipment'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(Equipment.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /provider/ambulances/:ambulanceId/equipment - add equipment.
  Future<Equipment> addEquipment({
    required String ambulanceId,
    required String name,
    required EquipmentCategory category,
    int quantity = 1,
    bool isMandatory = false,
    bool isFunctional = true,
    DateTime? expiryDate,
    String? notes,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        '/provider/ambulances/$ambulanceId/equipment',
        data: {
          'name': name,
          'category': category.wireValue,
          'quantity': quantity,
          'isMandatory': isMandatory,
          'isFunctional': isFunctional,
          if (expiryDate != null) 'expiryDate': expiryDate.toUtc().toIso8601String(),
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      );
      return Equipment.fromJson(
          (response.data as Map<String, dynamic>)['equipment']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// PATCH /provider/equipment/:id - edit equipment.
  Future<Equipment> updateEquipment({
    required String equipmentId,
    String? name,
    EquipmentCategory? category,
    int? quantity,
    bool? isMandatory,
    bool? isFunctional,
    DateTime? expiryDate,
    String? notes,
  }) async {
    try {
      final data = <String, dynamic>{};
      if (name != null) data['name'] = name;
      if (category != null) data['category'] = category.wireValue;
      if (quantity != null) data['quantity'] = quantity;
      if (isMandatory != null) data['isMandatory'] = isMandatory;
      if (isFunctional != null) data['isFunctional'] = isFunctional;
      if (expiryDate != null) data['expiryDate'] = expiryDate.toUtc().toIso8601String();
      if (notes != null) data['notes'] = notes;
      final response = await _apiClient.dio.patch(
        '/provider/equipment/$equipmentId',
        data: data,
      );
      return Equipment.fromJson(
          (response.data as Map<String, dynamic>)['equipment']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// DELETE /provider/equipment/:id - remove equipment.
  Future<void> removeEquipment(String equipmentId) async {
    try {
      await _apiClient.dio.delete('/provider/equipment/$equipmentId');
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /provider/ambulances/:ambulanceId/operators - assign an operator.
  Future<void> assignOperator({
    required String ambulanceId,
    required String operatorId,
  }) async {
    try {
      await _apiClient.dio.post(
        '/provider/ambulances/$ambulanceId/operators',
        data: {'operatorId': operatorId},
      );
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// DELETE /provider/ambulances/:ambulanceId/operators - unassign.
  Future<void> removeOperator(String ambulanceId) async {
    try {
      await _apiClient.dio.delete('/provider/ambulances/$ambulanceId/operators');
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /inspections/ambulance/:ambulanceId - inspection history.
  Future<List<AmbulanceInspection>> getInspections(String ambulanceId) async {
    try {
      final response =
          await _apiClient.dio.get('/inspections/ambulance/$ambulanceId');
      final raw = (response.data as Map<String, dynamic>)['inspections'] as List? ?? [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AmbulanceInspection.fromJson)
          .toList(growable: false);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// POST /inspections/ambulance/:ambulanceId - record an inspection.
  Future<AmbulanceInspection> createInspection({
    required String ambulanceId,
    required InspectionOutcome outcome,
    required Map<String, bool> checklistItems,
    Map<String, bool>? mandatoryEquipmentChecks,
    Map<String, bool>? documentChecks,
    List<String> failedItems = const [],
    String? notes,
    DateTime? validUntil,
  }) async {
    try {
      final data = <String, dynamic>{
        'outcome': outcome.wireValue,
        'checklistItems': checklistItems,
        if (mandatoryEquipmentChecks != null) 'mandatoryEquipmentChecks': mandatoryEquipmentChecks,
        if (documentChecks != null) 'documentChecks': documentChecks,
        if (failedItems.isNotEmpty) 'failedItems': failedItems,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        if (validUntil != null) 'validUntil': validUntil.toUtc().toIso8601String(),
      };
      final response = await _apiClient.dio.post(
        '/inspections/ambulance/$ambulanceId',
        data: data,
      );
      return AmbulanceInspection.fromJson(
          (response.data as Map<String, dynamic>)['inspection']
              as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  /// GET /inspections/ambulance/:ambulanceId/eligibility - current eligibility.
  Future<EligibilityReport> getEligibility(String ambulanceId) async {
    try {
      final response = await _apiClient.dio
          .get('/inspections/ambulance/$ambulanceId/eligibility');
      return EligibilityReport.fromJson(
          response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _handleError(e);
    }
  }

  EmergencyException _handleError(DioException e) {
    if (e.type == DioExceptionType.badResponse) {
      final statusCode = e.response?.statusCode;
      final message = (e.response?.data is Map<String, dynamic> ? (e.response!.data as Map<String, dynamic>)['message']?.toString() : e.response?.data?.toString()) ??
          'Fleet request failed';
      if (statusCode == 403) {
        return EmergencyException.forbidden(message);
      } else if (statusCode == 404) {
        return EmergencyException.notFound(message);
      } else if (statusCode == 409) {
        return EmergencyException.conflict(message);
      } else if (statusCode == 401) {
        return EmergencyException.unauthorized(message);
      }
      return EmergencyException.server(message);
    }
    return EmergencyException.network();
  }
}