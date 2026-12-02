import 'package:supermed/data/provider/datasources/provider_remote_data_source.dart';
import 'package:supermed/data/provider/models/provider_models.dart';

/// Use cases for provider fleet management and inspection.
///
/// Thin wrappers over the remote data source, mirroring the existing auth and
/// traffic use-case structure so the provider feature is consistent with the
/// rest of the app.
class ProviderUseCases {
  final ProviderRemoteDataSource _remote;

  ProviderUseCases(this._remote);

  Future<ProviderProfile> getProfile() => _remote.getProfile();

  Future<List<Ambulance>> getAmbulances({
    String? status,
    String? type,
    String? search,
  }) =>
      _remote.getAmbulances(status: status, type: type, search: search);

  Future<Ambulance> getAmbulance(String ambulanceId) =>
      _remote.getAmbulance(ambulanceId);

  Future<Ambulance> createAmbulance({
    required String callSign,
    required AmbulanceType type,
    String? providerName,
    double? currentLat,
    double? currentLng,
    List<String> capabilities = const [],
    AmbulanceStatus status = AmbulanceStatus.available,
  }) =>
      _remote.createAmbulance(
        callSign: callSign,
        type: type,
        providerName: providerName,
        currentLat: currentLat,
        currentLng: currentLng,
        capabilities: capabilities,
        status: status,
      );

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
  }) =>
      _remote.updateAmbulance(
        ambulanceId: ambulanceId,
        callSign: callSign,
        type: type,
        providerName: providerName,
        currentLat: currentLat,
        currentLng: currentLng,
        capabilities: capabilities,
        status: status,
        isActive: isActive,
      );

  Future<void> deactivateAmbulance(String ambulanceId) =>
      _remote.deactivateAmbulance(ambulanceId);

  Future<List<Equipment>> getEquipment(String ambulanceId) =>
      _remote.getEquipment(ambulanceId);

  Future<Equipment> addEquipment({
    required String ambulanceId,
    required String name,
    required EquipmentCategory category,
    int quantity = 1,
    bool isMandatory = false,
    bool isFunctional = true,
    DateTime? expiryDate,
    String? notes,
  }) =>
      _remote.addEquipment(
        ambulanceId: ambulanceId,
        name: name,
        category: category,
        quantity: quantity,
        isMandatory: isMandatory,
        isFunctional: isFunctional,
        expiryDate: expiryDate,
        notes: notes,
      );

  Future<Equipment> updateEquipment({
    required String equipmentId,
    String? name,
    EquipmentCategory? category,
    int? quantity,
    bool? isMandatory,
    bool? isFunctional,
    DateTime? expiryDate,
    String? notes,
  }) =>
      _remote.updateEquipment(
        equipmentId: equipmentId,
        name: name,
        category: category,
        quantity: quantity,
        isMandatory: isMandatory,
        isFunctional: isFunctional,
        expiryDate: expiryDate,
        notes: notes,
      );

  Future<void> removeEquipment(String equipmentId) =>
      _remote.removeEquipment(equipmentId);

  Future<void> assignOperator({
    required String ambulanceId,
    required String operatorId,
  }) =>
      _remote.assignOperator(ambulanceId: ambulanceId, operatorId: operatorId);

  Future<void> removeOperator(String ambulanceId) =>
      _remote.removeOperator(ambulanceId);

  Future<List<AmbulanceInspection>> getInspections(String ambulanceId) =>
      _remote.getInspections(ambulanceId);

  Future<AmbulanceInspection> createInspection({
    required String ambulanceId,
    required InspectionOutcome outcome,
    required Map<String, bool> checklistItems,
    Map<String, bool>? mandatoryEquipmentChecks,
    Map<String, bool>? documentChecks,
    List<String> failedItems = const [],
    String? notes,
    DateTime? validUntil,
  }) =>
      _remote.createInspection(
        ambulanceId: ambulanceId,
        outcome: outcome,
        checklistItems: checklistItems,
        mandatoryEquipmentChecks: mandatoryEquipmentChecks,
        documentChecks: documentChecks,
        failedItems: failedItems,
        notes: notes,
        validUntil: validUntil,
      );

  Future<EligibilityReport> getEligibility(String ambulanceId) =>
      _remote.getEligibility(ambulanceId);
}
