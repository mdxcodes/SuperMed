import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:supermed/core/widgets/common_widgets.dart';
import 'package:supermed/features/admin/presentation/utils/short_id.dart';
import 'package:supermed/data/admin/models/admin_models.dart';
import 'package:supermed/features/admin/presentation/providers/admin_notifier.dart';

/// Administrative audit trail.
///
/// Shows who did what to which target, and when. No credentials, tokens or
/// patient clinical detail are part of this payload — the backend only ever
/// stores sanitised metadata.
class AdminAuditLogScreen extends ConsumerStatefulWidget {
  const AdminAuditLogScreen({super.key});

  @override
  ConsumerState<AdminAuditLogScreen> createState() => _AdminAuditLogScreenState();
}

class _AdminAuditLogScreenState extends ConsumerState<AdminAuditLogScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(adminNotifierProvider);
      if (state.auditLogs.isEmpty && !state.isLoading) {
        ref.read(adminNotifierProvider.notifier).loadAuditLogs();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(adminNotifierProvider);
    final notifier = ref.read(adminNotifierProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Audit trail'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading ? null : notifier.loadAuditLogs,
          ),
        ],
      ),
      body: _buildBody(context, state, notifier),
    );
  }

  Widget _buildBody(BuildContext context, AdminState state, AdminNotifier notifier) {
    if (state.isLoading && state.auditLogs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.auditLogs.isEmpty) {
      return EmptyState(
        icon: Icons.history_outlined,
        title: 'No administrative actions',
        message:
            'Staff changes, emergency overrides and other sensitive actions '
            'appear here once they occur.',
        action: TextButton(
          onPressed: notifier.loadAuditLogs,
          child: const Text('Refresh'),
        ),
      );
    }

    if (state.error != null) {
      return ErrorState(
        message: state.error!,
        onRetry: notifier.loadAuditLogs,
      );
    }

    return RefreshIndicator(
      onRefresh: notifier.loadAuditLogs,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: state.auditLogs.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) => _AuditTile(entry: state.auditLogs[i]),
      ),
    );
  }
}

class _AuditTile extends StatelessWidget {
  final AdminAuditEntry entry;

  const _AuditTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: _actionColor().withValues(alpha: 0.15),
        child: Icon(_actionIcon(), size: 18, color: _actionColor()),
      ),
      title: Text(
        entry.actionLabel,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${entry.actorName} (${entry.actorRole.isEmpty ? 'unknown' : entry.actorRole})',
            style: TextStyle(fontSize: 11, color: Colors.grey[600]),
          ),
          Text(
            'Target: ${entry.targetType}${entry.targetId != null ? ' ${shortIdEllipsis(entry.targetId!)}' : ''}',
            style: TextStyle(fontSize: 11, color: Colors.grey[600]),
          ),
          Text(
            _fmt(entry.createdAt),
            style: TextStyle(fontSize: 11, color: Colors.grey[500]),
          ),
          if (entry.metadata != null && entry.metadata!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: entry.metadata!.entries.map((e) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${_prettyKey(e.key)}: ${_prettyValue(e.value)}',
                    style: const TextStyle(fontSize: 10),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
      isThreeLine: true,
    );
  }

  Color _actionColor() {
    if (entry.action.contains('CANCEL')) return const Color(0xFFD32F2F);
    if (entry.action.contains('UPDATED')) return const Color(0xFFEF6C00);
    return const Color(0xFF1565C0);
  }

  IconData _actionIcon() {
    if (entry.action.contains('CANCEL')) return Icons.cancel_outlined;
    if (entry.action.contains('UPDATED')) return Icons.edit_outlined;
    return Icons.person_add_alt_1;
  }

  static String _prettyKey(String key) {
    final lower = key.toLowerCase().replaceAll('_', ' ');
    return lower[0].toUpperCase() + lower.substring(1);
  }

  /// Renders nested values compactly without dumping raw JSON into the row.
  static String _prettyValue(dynamic value) {
    if (value is Map) {
      return value.entries
          .map((e) => '${_prettyKey(e.key.toString())}: ${_prettyValue(e.value)}')
          .join(', ');
    }
    return value.toString();
  }

  static String _fmt(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}