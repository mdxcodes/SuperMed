import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

class AppErrors {
  static const String networkUnavailable = 'No internet connection. Please check your network.';
  static const String timeout = 'Request timed out. Please try again.';
  static const String unauthorized = 'Session expired. Please log in again.';
  static const String forbidden = 'You do not have permission to perform this action.';
  static const String notFound = 'The requested resource was not found.';
  static const String conflict = 'A conflict occurred. Please try again.';
  static const String validationError = 'Invalid input. Please check your entries.';
  static const String tooManyRequests = 'Too many requests. Please wait a moment.';
  static const String serverError = 'Server error. Please try again later.';
  static const String malformedResponse = 'Unexpected response from server.';
  static const String unknown = 'An unexpected error occurred.';

  static String fromDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return timeout;
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;
        if (statusCode == 401) return unauthorized;
        if (statusCode == 403) return forbidden;
        if (statusCode == 404) return notFound;
        if (statusCode == 409) return conflict;
        if (statusCode == 422) return validationError;
        if (statusCode == 429) return tooManyRequests;
        if (statusCode != null && statusCode >= 500) return serverError;
        return unknown;
      case DioExceptionType.cancel:
        return 'Request was cancelled.';
      case DioExceptionType.connectionError:
        return networkUnavailable;
      case DioExceptionType.unknown:
      default:
        if (error.message?.contains('SocketException') == true) {
          return networkUnavailable;
        }
        return unknown;
    }
  }

  static void showErrorSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}