import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import 'package:supermed/features/auth/presentation/providers/auth_notifier.dart';
import 'package:supermed/core/config/app_config.dart';
import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/core/errors/app_errors.dart';
import 'package:supermed/data/auth/datasources/auth_remote_data_source.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    final phone = _phoneController.text.trim();
    final password = _passwordController.text;

    try {
      await ref.read(authNotifierProvider.notifier).login(phone, password);

      if (mounted) {
        final authState = ref.read(authNotifierProvider);
        final role = authState.role;

        String homeRoute;
        switch (role) {
          case 'PATIENT':
            homeRoute = '/patient';
            break;
          case 'AMBULANCE_OPERATOR':
            homeRoute = '/operator';
            break;
          case 'TRAFFIC_POLICE':
            homeRoute = '/traffic';
            break;
          case 'AMBULANCE_PROVIDER':
homeRoute = '/provider';
break;
case 'ADMIN':
homeRoute = '/admin';
break;
          default:
            homeRoute = '/unauthorized';
        }
        context.go(homeRoute);
      }
    } on AuthException catch (e) {
      if (mounted) {
        AppErrors.showErrorSnackBar(context, e.message);
      }
    } catch (e, st) {
      print('LOGIN_SCREEN_CATCH: $e\n$st');
      if (mounted) {
        // Show specific error messages instead of generic "Unexpected error"
        if (e is DioException) {
          switch (e.type) {
            case DioExceptionType.connectionTimeout:
            case DioExceptionType.sendTimeout:
            case DioExceptionType.receiveTimeout:
              AppErrors.showErrorSnackBar(context, 'Connection timed out — please check your network');
              break;
            case DioExceptionType.connectionError:
              AppErrors.showErrorSnackBar(context, 'Cannot reach SuperMed server — check connection');
              break;
            case DioExceptionType.badResponse:
              if (e.response?.statusCode == 401) {
                AppErrors.showErrorSnackBar(context, 'Invalid phone or password');
              } else {
                AppErrors.showErrorSnackBar(context, 'Server error: ${e.response?.statusCode}');
              }
              break;
            default:
              AppErrors.showErrorSnackBar(context, 'An unexpected error occurred');
          }
        } else {
          AppErrors.showErrorSnackBar(context, e.toString());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final isLoading = authState.isLoading;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_hospital,
                    size: 80,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    AppConfig.appName,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign in to continue',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.grey[600],
                        ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            labelText: 'Phone',
                            hintText: 'e.g., 9000000001 (Patient), 9000000002 (Operator)',
                            prefixIcon: Icon(Icons.phone_outlined),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter your phone number';
                            }
                            if (!RegExp(r'^[\+]?[1-9][\d]{0,15}$').hasMatch(value.trim())) {
                              return 'Please enter a valid phone number';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            hintText: 'demo1234',
                            prefixIcon: const Icon(Icons.lock_outlined),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                              ),
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Please enter your password';
                            }
                            if (value.length < 6) {
                              return 'Password must be at least 6 characters';
                            }
                            return null;
                          },
                          onFieldSubmitted: (_) => _handleLogin(),
                        ),
                        const SizedBox(height: 24),
                        LoadingOverlay(
                          isLoading: isLoading,
                          child: FilledButton(
                            onPressed: isLoading ? null : _handleLogin,
                            child: const Text('Sign In'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (authState.error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      authState.error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 16),
                  // Demo role login chips at the bottom
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 4.0,
                    children: [
                      _DemoRoleChip(
                        label: 'Patient',
                        value: '9000000001',
                        role: 'PATIENT',
                        onTap: isLoading ? null : () => _handleLoginWithPhone('9000000001'),
                      ),
                      _DemoRoleChip(
                        label: 'Operator',
                        value: '9000000002',
                        role: 'AMBULANCE_OPERATOR',
                        onTap: isLoading ? null : () => _handleLoginWithPhone('9000000002'),
                      ),
                      _DemoRoleChip(
                        label: 'Traffic Police',
                        value: '9000000003',
                        role: 'TRAFFIC_POLICE',
                        onTap: isLoading ? null : () => _handleLoginWithPhone('9000000003'),
                      ),
                      _DemoRoleChip(
                        label: 'Provider',
                        value: '9000000004',
                        role: 'AMBULANCE_PROVIDER',
                        onTap: isLoading ? null : () => _handleLoginWithPhone('9000000004'),
                      ),
                      _DemoRoleChip(
                        label: 'Admin',
                        value: '9000000005',
                        role: 'ADMIN',
                        onTap: isLoading ? null : () => _handleLoginWithPhone('9000000005'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: isLoading ? null : () => context.go('/register'),
                    child: const Text("Don't have an account? Register"),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleLoginWithPhone(String phone) async {
    // Find the password field and trigger login
    _passwordController.text = 'demo1234';
    _phoneController.text = phone;
    _handleLogin();
  }
}

/// Demo role login chip shown at the bottom of the login screen.
class _DemoRoleChip extends StatelessWidget {
  final String label;
  final String value;
  final String role;
  final VoidCallback? onTap;

  const _DemoRoleChip({
    required this.label,
    required this.value,
    required this.role,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return FilterChip(
      label: Text(label),
      selected: false,
      onSelected: onTap != null ? (_) => onTap!() : null,
      elevation: 0,
      backgroundColor: color.surface,
      selectedColor: color.primaryContainer,
      checkmarkColor: color.onPrimaryContainer,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      labelStyle: TextStyle(
        color: onTap != null ? color.onSurface : color.onSurfaceVariant,
        fontSize: 12,
      ),
    );
  }
}