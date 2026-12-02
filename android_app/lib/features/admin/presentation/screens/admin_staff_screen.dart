import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';

/// User and staff management.
///
/// Patients travel through public registration, so they are listed for
/// reference but never created here. The role picker only offers roles an
/// administrator may assign, and the backend enforces the same rule
/// independently of anything this screen does.
class AdminStaffScreen extends ConsumerStatefulWidget {
  const AdminStaffScreen({super.key});

  @override
  ConsumerState<AdminStaffScreen> createState() => _AdminStaffScreenState();
}

class _AdminStaffScreenState extends ConsumerState<AdminStaffScreen> {
  static const _roles = ['ALL', 'PATIENT', 'AMBULANCE_OPERATOR', 'AMBULANCE_PROVIDER', 'TRAFFIC_POLICE', 'ADMIN'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(adminNotifierProvider);
      if (state.users.isEmpty && !state.isLoading) {
        ref.read(adminNotifierProvider.notifier).loadUsers();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);

    // A one-shot confirmation for the last completed action.
    final feedback = state.feedback;
    if (feedback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.clearFeedback();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(feedback.message),
            backgroundColor: feedback.success
                ? const Color(0xFF2E7D32)
                : Theme.of(context).colorScheme.error,
          ),
        );
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff & accounts'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading ? null : notifier.loadUsers,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateSheet(context),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('New staff'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: DropdownButtonFormField<String>(
              value: state.userRoleFilter ?? 'ALL',
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Filter by role',
                border: OutlineInputBorder(),
              ),
              items: _roles
                  .map((r) => DropdownMenuItem(
                        value: r,
                        child: Text(r == 'ALL' ? 'All roles' : _roleLabel(r)),
                      ))
                  .toList(),
              onChanged: (v) =>
                  notifier.applyUserRoleFilter((v == null || v == 'ALL') ? null : v),
            ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, size: 16, color: Color(0xFFD32F2F)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(state.error!, style: const TextStyle(fontSize: 11))),
                ],
              ),
            ),
          Expanded(
            child: state.isLoading && state.users.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : state.users.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: 'No accounts',
                        message: 'No accounts match the current filter.',
                        action: TextButton(
                          onPressed: notifier.loadUsers,
                          child: const Text('Refresh'),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: notifier.loadUsers,
                        child: ListView.builder(
                          padding: const EdgeInsets.only(bottom: 96),
                          itemCount: state.users.length,
                          itemBuilder: (context, i) =>
                              _UserCard(user: state.users[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  void _showCreateSheet(BuildContext context) {
    final emailController = TextEditingController();
    final nameController = TextEditingController();
    final passwordController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    StaffRole role = StaffRole.provider;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
          ),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Create staff account',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Patient accounts cannot be created here — patients '
                    'register themselves.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final value = v?.trim() ?? '';
                      if (value.isEmpty) return 'Email is required';
                      if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$')
                          .hasMatch(value)) {
                        return 'Enter a valid email';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Full name',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v?.trim().isEmpty ?? true) ? 'Name is required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Temporary password',
                      helperText: 'Minimum 6 characters',
                      helperStyle: TextStyle(fontSize: 11),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final value = v ?? '';
                      if (value.isEmpty) return 'Password is required';
                      if (value.length < 6) return 'Minimum 6 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<StaffRole>(
                    value: role,
                    decoration: const InputDecoration(
                      labelText: 'Role',
                      border: OutlineInputBorder(),
                    ),
                    items: StaffRole.adminAssignable
                        .map((r) => DropdownMenuItem(
                              value: r,
                              child: Text(r.label),
                            ))
                        .toList(),
                    onChanged: (v) => setSheetState(() => role = v ?? role),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) return;

                      final created = await ref
                          .read(adminNotifierProvider.notifier)
                          .createStaff(
                        email: emailController.text.trim(),
                        name: nameController.text.trim(),
                        password: passwordController.text,
                        role: role,
                      );

                      if (created != null && sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                      }
                    },
                    child: const Text('Create account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _roleLabel(String role) {
    final parsed = StaffRole.tryFromWire(role);
    return parsed?.label ?? role;
  }
}

class _UserCard extends ConsumerWidget {
  final AdminUser user;

  const _UserCard({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(adminNotifierProvider.notifier);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: (user.isActive ? Colors.blue : Colors.grey)
                      .withValues(alpha: 0.15),
                  child: Icon(
                    user.isActive ? Icons.person : Icons.person_off_outlined,
                    size: 18,
                    color: user.isActive ? Colors.blue : Colors.grey,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        user.email,
                        style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
                _RoleChip(role: user.role),
                if (!user.isActive)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Text('Inactive',
                        style: TextStyle(fontSize: 10, color: Color(0xFFEF6C00))),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _showEditSheet(context, user, notifier),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit role'),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: user.isActive
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFF2E7D32),
                  ),
                  onPressed: () => _confirmToggle(context, user, notifier),
                  icon: Icon(
                    user.isActive ? Icons.block : Icons.check_circle_outline,
                    size: 16,
                  ),
                  label: Text(user.isActive ? 'Deactivate' : 'Reactivate'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _confirmToggle(
    BuildContext context,
    AdminUser user,
    AdminNotifier notifier,
  ) async {
    final action = user.isActive ? 'Deactivate' : 'Reactivate';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$action ${user.name}?'),
        content: Text(
          user.isActive
              ? 'A deactivated account cannot sign in. This change is recorded '
                  'in the audit trail.'
              : 'This account will be able to sign in again. This change is '
                  'recorded in the audit trail.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await notifier.updateStaff(userId: user.id, isActive: !user.isActive);
    }
  }

  void _showEditSheet(BuildContext context, AdminUser user, AdminNotifier notifier) {
    StaffRole selected = user.role;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Change role for ${user.name}',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<StaffRole>(
                value: selected,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  border: OutlineInputBorder(),
                ),
                items: StaffRole.adminAssignable
                    .map((r) => DropdownMenuItem(
                          value: r,
                          child: Text(r.label),
                        ))
                    .toList(),
                onChanged: (v) => setSheetState(() => selected = v ?? selected),
              ),
              const SizedBox(height: 12),
              const Text(
                'The server refuses changes that would remove the last active '
                'administrator, and never allows an administrator to modify '
                'their own account.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () async {
                  final updated = await notifier.updateStaff(
                    userId: user.id,
                    role: selected,
                  );

                  if (updated != null && sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                },
                child: const Text('Save role'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final StaffRole role;

  const _RoleChip({required this.role});

  @override
  Widget build(BuildContext context) {
    final color = switch (role) {
      StaffRole.admin => const Color(0xFF6A1B9A),
      StaffRole.provider => const Color(0xFF1565C0),
      StaffRole.operator => const Color(0xFF2E7D32),
      StaffRole.trafficPolice => const Color(0xFFEF6C00),
      StaffRole.patient => Colors.grey,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        role.label,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
      ),
    );
  }
}