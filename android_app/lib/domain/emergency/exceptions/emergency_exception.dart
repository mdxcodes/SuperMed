class EmergencyException implements Exception {
  final String message;
  final EmergencyErrorType type;

  const EmergencyException._(this.message, this.type);

  factory EmergencyException.unauthorized(String message) =>
      EmergencyException._(message, EmergencyErrorType.unauthorized);
  factory EmergencyException.forbidden(String message) =>
      EmergencyException._(message, EmergencyErrorType.forbidden);
  factory EmergencyException.notFound(String message) =>
      EmergencyException._(message, EmergencyErrorType.notFound);
  factory EmergencyException.conflict(String message) =>
      EmergencyException._(message, EmergencyErrorType.conflict);
  factory EmergencyException.validation(String message) =>
      EmergencyException._(message, EmergencyErrorType.validation);
  factory EmergencyException.tooManyRequests(String message) =>
      EmergencyException._(message, EmergencyErrorType.tooManyRequests);
  factory EmergencyException.server(String message) =>
      EmergencyException._(message, EmergencyErrorType.server);
  factory EmergencyException.timeout() =>
      const EmergencyException._('Request timed out', EmergencyErrorType.timeout);
  factory EmergencyException.network([String? detail]) => EmergencyException._(detail != null && detail.isNotEmpty ? 'Network error: $detail' : 'Network error', EmergencyErrorType.network);
  factory EmergencyException.unknown(String message) =>
      EmergencyException._(message, EmergencyErrorType.unknown);

  @override
  String toString() => message;
}

enum EmergencyErrorType {
  unauthorized,
  forbidden,
  notFound,
  conflict,
  validation,
  tooManyRequests,
  server,
  timeout,
  network,
  unknown,
}