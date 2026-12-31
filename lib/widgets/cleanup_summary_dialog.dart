import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';

class CleanupSummaryDialog extends StatelessWidget {
  const CleanupSummaryDialog({super.key, required this.report});

  final CleanupReport report;

  @override
  Widget build(BuildContext context) {
    final failures = report.results.where((r) => !r.succeeded).toList();
    final actionVerb = report.movedToTrash
        ? 'Moved to Trash/Recycle Bin:'
        : 'Permanently freed:';

    return AlertDialog(
      backgroundColor: const Color(0xFF0B3A45),
      title: const Text(
        'Cleanup summary',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$actionVerb ${formatBytes(report.totalFreedBytes)} across '
              '${report.succeededCount} item${report.succeededCount == 1 ? '' : 's'}.',
              style: const TextStyle(
                color: Color(0xFF42E8D1),
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            if (report.movedToTrash) ...[
              const SizedBox(height: 6),
              const Text(
                'Empty your Trash / Recycle Bin to reclaim disk space permanently.',
                style: TextStyle(color: Color(0xFFB8D3D4), fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'Protected development folders (Android SDK, ADB, Flutter, Gradle, .android, and project folders) were untouched.',
              style: TextStyle(color: Color(0xFFD7EAEB), fontSize: 13),
            ),
            if (failures.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                '${failures.length} item${failures.length == 1 ? '' : 's'} could not be fully removed (close open apps and try again):',
                style: const TextStyle(
                  color: Color(0xFFFFD166),
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: failures.length,
                  itemBuilder: (_, index) {
                    final item = failures[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• ${item.target.label}: ${item.errorMessage ?? 'Permission denied or in use'}',
                        style: const TextStyle(
                          color: Color(0xFFD7EAEB),
                          fontSize: 12.5,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0FC5A9),
            foregroundColor: const Color(0xFF062B35),
          ),
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
