import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';
import '../services/safe_cleaner.dart';

class HistoryAndProtectionDialog extends StatefulWidget {
  const HistoryAndProtectionDialog({
    super.key,
    required this.initialState,
    required this.onSaveProtectedPaths,
    required this.onSaveCustomCleanupPaths,
    required this.onExportCsv,
  });

  final AppSettingsState initialState;
  final ValueChanged<List<String>> onSaveProtectedPaths;
  final ValueChanged<List<String>> onSaveCustomCleanupPaths;
  final Future<String?> Function() onExportCsv;

  @override
  State<HistoryAndProtectionDialog> createState() =>
      _HistoryAndProtectionDialogState();
}

class _HistoryAndProtectionDialogState
    extends State<HistoryAndProtectionDialog> {
  final TextEditingController _protectedController = TextEditingController();
  final TextEditingController _cleanupController = TextEditingController();
  late List<String> _customProtected;
  late List<String> _customCleanup;
  String? _cleanupError;
  String? _exportMessage;

  @override
  void initState() {
    super.initState();
    _customProtected =
        List<String>.from(widget.initialState.customProtectedPaths);
    _customCleanup = List<String>.from(widget.initialState.customCleanupPaths);
  }

  @override
  void dispose() {
    _protectedController.dispose();
    _cleanupController.dispose();
    super.dispose();
  }

  void _addProtectedPath() {
    final value = _protectedController.text.trim();
    if (value.isEmpty) return;
    if (!_customProtected.contains(value)) {
      setState(() => _customProtected.add(value));
      widget.onSaveProtectedPaths(List<String>.from(_customProtected));
    }
    _protectedController.clear();
  }

  void _removeProtectedPath(String path) {
    setState(() => _customProtected.remove(path));
    widget.onSaveProtectedPaths(List<String>.from(_customProtected));
  }

  void _addCustomCleanupPath() {
    final value = _cleanupController.text.trim();
    if (value.isEmpty) return;
    if (SafeCleaner.isProtectedPath(
      value,
      customProtectedPaths: _customProtected,
    )) {
      setState(() {
        _cleanupError = 'That path overlaps a protected folder and is blocked.';
      });
      return;
    }
    if (!_customCleanup.contains(value)) {
      setState(() {
        _cleanupError = null;
        _customCleanup.add(value);
      });
      widget.onSaveCustomCleanupPaths(List<String>.from(_customCleanup));
    }
    _cleanupController.clear();
  }

  void _removeCustomCleanupPath(String path) {
    setState(() => _customCleanup.remove(path));
    widget.onSaveCustomCleanupPaths(List<String>.from(_customCleanup));
  }

  Future<void> _exportCsv() async {
    final savedPath = await widget.onExportCsv();
    if (!mounted) return;
    setState(() {
      _exportMessage = savedPath != null
          ? 'Exported to $savedPath'
          : 'Could not export CSV file.';
    });
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.initialState.history.reversed.toList();

    return DefaultTabController(
      length: 3,
      child: AlertDialog(
        backgroundColor: const Color(0xFF0B3A45),
        titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'History & Settings',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 10),
            TabBar(
              indicatorColor: Color(0xFF42E8D1),
              labelColor: Color(0xFF42E8D1),
              unselectedLabelColor: Color(0xFFB8D3D4),
              tabs: [
                Tab(text: 'History'),
                Tab(text: 'Protected'),
                Tab(text: 'Custom targets'),
              ],
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          height: 320,
          child: TabBarView(
            children: [
              // Tab 1: History + Export CSV
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Total reclaimed: ${formatBytes(widget.initialState.totalHistoricalFreedBytes)}',
                          style: const TextStyle(
                            color: Color(0xFF42E8D1),
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: history.isEmpty ? null : _exportCsv,
                        icon: const Icon(Icons.download, size: 16),
                        label: const Text('Export CSV'),
                      ),
                    ],
                  ),
                  if (_exportMessage != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _exportMessage!,
                      style: const TextStyle(
                        color: Color(0xFFD7EAEB),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Expanded(
                    child: history.isEmpty
                        ? const Center(
                            child: Text(
                              'No cleanups recorded yet.',
                              style: TextStyle(color: Color(0xFF9EC0C2)),
                            ),
                          )
                        : ListView.builder(
                            itemCount: history.length,
                            itemBuilder: (_, index) {
                              final entry = history[index];
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  entry.movedToTrash
                                      ? Icons.delete_outline
                                      : Icons.cleaning_services_outlined,
                                  color: const Color(0xFF42E8D1),
                                  size: 20,
                                ),
                                title: Text(
                                  '${formatBytes(entry.freedBytes)} · ${entry.itemCount} item${entry.itemCount == 1 ? '' : 's'}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  '${_formatDate(entry.timestamp)} · ${entry.movedToTrash ? 'Moved to Trash' : 'Permanent'}',
                                  style: const TextStyle(
                                    color: Color(0xFF9EC0C2),
                                    fontSize: 12,
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
              // Tab 2: Protected paths
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  const Text(
                    'Add folder names or path snippets to always block from cleanup:',
                    style: TextStyle(color: Color(0xFFD7EAEB), fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _protectedController,
                          onSubmitted: (_) => _addProtectedPath(),
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            hintText: 'e.g. client-repos or Xcode/Archives',
                            hintStyle: TextStyle(color: Color(0xFF6B8E92)),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0FC5A9),
                          foregroundColor: const Color(0xFF062B35),
                        ),
                        onPressed: _addProtectedPath,
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _customProtected.isEmpty
                        ? const Center(
                            child: Text(
                              'No custom protected paths added.',
                              style: TextStyle(color: Color(0xFF9EC0C2)),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _customProtected.length,
                            itemBuilder: (_, index) {
                              final path = _customProtected[index];
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.shield_outlined,
                                  color: Color(0xFF42E8D1),
                                  size: 18,
                                ),
                                title: Text(
                                  path,
                                  style: const TextStyle(color: Colors.white),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.close,
                                    color: Color(0xFFB8D3D4),
                                    size: 18,
                                  ),
                                  onPressed: () => _removeProtectedPath(path),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
              // Tab 3: Custom cleanup targets
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  const Text(
                    'Add custom cache folder paths to scan (unchecked by default, protected paths are always blocked):',
                    style: TextStyle(color: Color(0xFFD7EAEB), fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cleanupController,
                          onSubmitted: (_) => _addCustomCleanupPath(),
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            hintText: 'e.g. /Users/you/Library/Caches/SomeApp',
                            hintStyle: TextStyle(color: Color(0xFF6B8E92)),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0FC5A9),
                          foregroundColor: const Color(0xFF062B35),
                        ),
                        onPressed: _addCustomCleanupPath,
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  if (_cleanupError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _cleanupError!,
                      style: const TextStyle(
                        color: Color(0xFFFFD166),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Expanded(
                    child: _customCleanup.isEmpty
                        ? const Center(
                            child: Text(
                              'No custom cleanup folders added.',
                              style: TextStyle(color: Color(0xFF9EC0C2)),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _customCleanup.length,
                            itemBuilder: (_, index) {
                              final path = _customCleanup[index];
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.folder_outlined,
                                  color: Color(0xFF42E8D1),
                                  size: 18,
                                ),
                                title: Text(
                                  path,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(
                                    Icons.close,
                                    color: Color(0xFFB8D3D4),
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      _removeCustomCleanupPath(path),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
