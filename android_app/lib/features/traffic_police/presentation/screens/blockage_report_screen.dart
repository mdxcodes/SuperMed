import 'package:flutter/material.dart';
import 'package:supermed/data/traffic/models/traffic_models.dart';

/// Result returned by [BlockageReportScreen].
class BlockageReportResult {
  final BlockageReason reason;
  final String? notes;

  const BlockageReportResult({required this.reason, this.notes});
}

/// Screen 4 - Blockage Reporting.
///
/// Lets an officer report an obstruction with a backend-supported reason and an
/// optional short note. Submission is handled by the caller so the parent can
/// perform the request through the shared notifier.
class BlockageReportScreen extends StatefulWidget {
  final String taskId;

  const BlockageReportScreen({super.key, required this.taskId});

  @override
  State<BlockageReportScreen> createState() => _BlockageReportScreenState();
}

class _BlockageReportScreenState extends State<BlockageReportScreen> {
  final _notesController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  BlockageReason _selectedReason = BlockageReason.roadBlocked;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Report Blockage'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: theme.colorScheme.error),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Blockage reports remain visible until resolved or superseded. '
                      'The route will not be marked clear automatically.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Reason',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            RadioGroup<BlockageReason>(
              groupValue: _selectedReason,
              onChanged: (BlockageReason? value) {
                if (value == null || _isSubmitting) return;
                setState(() => _selectedReason = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: BlockageReason.values
                    .map((reason) => RadioListTile<BlockageReason>(
                          value: reason,
                          title: Text(reason.displayName),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                        ))
                    .toList(),
              ),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _notesController,
              enabled: !_isSubmitting,
              maxLines: 4,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Short note (optional)',
                hintText: 'e.g. Debris across two lanes, northbound closed',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                ),
                onPressed: _isSubmitting ? null : _submit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send, size: 18),
                label: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _isSubmitting ? 'Submitting...' : 'Submit Blockage Report',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _submit() {
    setState(() {
      _isSubmitting = true;
    });

    // Return the collected inputs; the parent performs the backend call so the
    // displayed task only changes once the server confirms success.
    Navigator.of(context).pop(
      BlockageReportResult(
        reason: _selectedReason,
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
      ),
    );
  }
}
