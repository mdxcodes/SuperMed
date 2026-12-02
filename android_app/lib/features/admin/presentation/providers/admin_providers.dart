import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/admin/datasources/admin_remote_data_source.dart';
import 'package:supermed/domain/admin/usecases/admin_usecases.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

/// Reuses the authenticated `ApiClient`, so admin calls carry the JWT and
/// share the app's single HTTP configuration and refresh handling.
final adminApiClientProvider = Provider<ApiClient>((ref) {
  return ref.watch(apiClientProvider);
});

final adminRemoteDataSourceProvider = Provider<AdminRemoteDataSource>((ref) {
  return AdminRemoteDataSource(ref.watch(adminApiClientProvider));
});

final adminUseCasesProvider = Provider<AdminUseCases>((ref) {
  return AdminUseCases(ref.watch(adminRemoteDataSourceProvider));
});
