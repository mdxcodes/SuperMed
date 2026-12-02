import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supermed/core/network/api_client.dart';
import 'package:supermed/data/provider/datasources/provider_remote_data_source.dart';
import 'package:supermed/domain/provider/usecases/provider_usecases.dart';
import 'package:supermed/features/auth/presentation/providers/auth_providers.dart';

/// Reuses the authenticated `ApiClient` so provider calls carry the JWT and
/// share the app's single HTTP configuration.
final providerApiClientProvider = Provider<ApiClient>((ref) {
  return ref.watch(apiClientProvider);
});

final providerRemoteDataSourceProvider = Provider<ProviderRemoteDataSource>((ref) {
  final apiClient = ref.watch(providerApiClientProvider);
  return ProviderRemoteDataSource(apiClient);
});

final providerUseCasesProvider = Provider<ProviderUseCases>((ref) {
  final remote = ref.watch(providerRemoteDataSourceProvider);
  return ProviderUseCases(remote);
});