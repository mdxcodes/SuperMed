import 'package:flutter/material.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';

/// Status chip for a clearance task. Explicitly labelled so the officer can
/// always tell whether a segment is pending, preparing, cleared or blocked.
class ClearanceStatusChip extends StatelessWidget {
  final ClearanceTaskStatus status;

  const ClearanceStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = _color(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon(status), size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            status.displayName,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  IconData _icon(ClearanceTaskStatus status) {
    switch (status) {
      case ClearanceTaskStatus.pending:
        return Icons.radio_button_unchecked;
      case ClearanceTaskStatus.preparing:
        return Icons.construction;
      case ClearanceTaskStatus.cleared:
        return Icons.check_circle_outline;
      case ClearanceTaskStatus.blocked:
        return Icons.block;
      case ClearanceTaskStatus.cancelled:
        return Icons.cancel_outlined;
      case ClearanceTaskStatus.expired:
        return Icons.timer_off_outlined;
    }
  }

  Color _color(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (status) {
      case ClearanceTaskStatus.pending:
        return Colors.orange;
      case ClearanceTaskStatus.preparing:
        return Colors.blue;
      case ClearanceTaskStatus.cleared:
        return Colors.green;
      case ClearanceTaskStatus.blocked:
        return scheme.error;
      case ClearanceTaskStatus.cancelled:
      case ClearanceTaskStatus.expired:
        return Colors.grey;
    }
  }
}

/// Chip showing the emergency priority badge.
class PriorityChip extends StatelessWidget {
  final String? priority;

  const PriorityChip({super.key, this.priority});

  @override
  Widget build(BuildContext context) {
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        priority ?? '-',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }

  Color _color() {
    switch (priority) {
      case 'P1':
        return const Color(0xFFD32F2F);
      case 'P2':
        return const Color(0xFFF57C00);
      case 'P3':
        return const Color(0xFF1565C0);
      default:
        return Colors.grey;
    }
  }
}

/// Small informational row used on the junction detail screen.
class InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[600]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey[600],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card wrapper with consistent styling for traffic screens.
class TrafficCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;

  const TrafficCard({
    super.key,
    required this.child,
    this.padding,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: borderColor != null
            ? BorderSide(color: borderColor!, width: 1.5)
            : BorderSide.none,
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}
