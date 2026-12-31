import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';
import '../services/storage_explorer.dart';

class StorageExplorerView extends StatefulWidget {
  const StorageExplorerView({
    super.key,
    required this.customProtectedPaths,
  });

  final List<String> customProtectedPaths;

  @override
  State<StorageExplorerView> createState() => _StorageExplorerViewState();
}

class _StorageExplorerViewState extends State<StorageExplorerView> {
  final StorageExplorerService _service = StorageExplorerService();

  bool _loading = true;
  bool _showLargeFiles = false;
  bool _needsFda = false;
  int _minLargeFileMb = 100;
  List<StorageRoot> _roots = const [];
  DiskSpaceInfo _disk = const DiskSpaceInfo(
    totalBytes: 0,
    usedBytes: 0,
    freeBytes: 0,
  );
  late String _currentPath;
  List<StorageEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _currentPath = _service.homePath;
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final roots = await _service.listAvailableRoots();
    final needsFda = _service.needsFullDiskAccessPrompt();
    if (!mounted) return;
    setState(() {
      _roots = roots;
      _needsFda = needsFda;
    });
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final diskFuture = _service.getDiskSpace();
    final entriesFuture = _showLargeFiles
        ? _service.findLargeFiles(
            rootPath: _currentPath,
            minSizeBytes: _minLargeFileMb * 1024 * 1024,
            customProtectedPaths: widget.customProtectedPaths,
          )
        : _service.listDirectoryUsage(
            _currentPath,
            customProtectedPaths: widget.customProtectedPaths,
          );

    final disk = await diskFuture;
    final entries = await entriesFuture;
    if (!mounted) return;
    setState(() {
      _disk = disk;
      _entries = entries;
      _needsFda = _service.needsFullDiskAccessPrompt();
      _loading = false;
    });
  }

  void _navigateTo(String path) {
    setState(() {
      _currentPath = path;
      _showLargeFiles = false;
    });
    _load();
  }

  void _goUp() {
    final parent = Directory(_currentPath).parent.path;
    if (parent == _currentPath) return;
    _navigateTo(parent);
  }

  Future<void> _reveal(StorageEntry entry) async {
    final ok = await _service.revealInFileManager(entry.fullPath);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open ${entry.name}')),
      );
    }
  }

  Future<void> _trash(StorageEntry entry) async {
    if (entry.isProtected) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0B3A45),
        title: const Text(
          'Move item to Trash?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Move "${entry.name}" (${formatBytes(entry.sizeBytes)}) to Trash / Recycle Bin?\n\n'
          '${entry.fullPath}',
          style: const TextStyle(color: Color(0xFFD7EAEB), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0FC5A9),
              foregroundColor: const Color(0xFF062B35),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Move to Trash'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final ok = await _service.moveToTrash(entry.fullPath);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Moved "${entry.name}" to Trash / Recycle Bin.'
              : 'Could not move "${entry.name}" to Trash.',
        ),
      ),
    );
    await _load();
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    final l = dt.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final maxSize =
        _entries.isEmpty ? 1 : _entries.first.sizeBytes.clamp(1, 1 << 62);
    final usedPercent = (_disk.usedFraction * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Disk overview card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0B3A45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.pie_chart_outline,
                    color: Color(0xFF42E8D1),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _disk.totalBytes > 0
                          ? 'Used ${formatBytes(_disk.usedBytes)} of ${formatBytes(_disk.totalBytes)} ($usedPercent%) · Free ${formatBytes(_disk.freeBytes)}'
                          : 'Disk usage overview',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Rescan'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _disk.totalBytes > 0 ? _disk.usedFraction : null,
                  minHeight: 10,
                  color: _disk.usedFraction > 0.9
                      ? const Color(0xFFFF6B6B)
                      : _disk.usedFraction > 0.78
                          ? const Color(0xFFFFD166)
                          : const Color(0xFF42E8D1),
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                ),
              ),
            ],
          ),
        ),
        if (_needsFda) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFD166).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFFFD166).withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_outline,
                  color: Color(0xFFFFD166),
                  size: 18,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'macOS is hiding some protected folders (like Mail/Safari). Grant Full Disk Access for complete drive sizing.',
                    style: TextStyle(color: Color(0xFFFFE6A3), fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => _service.openFullDiskAccessSettings(),
                  child: const Text(
                    'Open Settings',
                    style: TextStyle(color: Color(0xFFFFD166)),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        if (_roots.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _roots.map((root) {
                final isCurrent = _currentPath == root.path;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: Icon(
                      root.path == '/'
                          ? Icons.dns_outlined
                          : Icons.folder_special_outlined,
                      size: 15,
                      color: isCurrent
                          ? const Color(0xFF062B35)
                          : const Color(0xFF42E8D1),
                    ),
                    label: Text(root.label),
                    backgroundColor: isCurrent
                        ? const Color(0xFF42E8D1)
                        : const Color(0xFF0B3A45),
                    labelStyle: TextStyle(
                      color: isCurrent
                          ? const Color(0xFF062B35)
                          : const Color(0xFFD7EAEB),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: isCurrent
                          ? const Color(0xFF42E8D1)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                    onPressed: _loading ? null : () => _navigateTo(root.path),
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 10),
        // Mode & navigation bar
        Row(
          children: [
            ChoiceChip(
              label: const Text('Folder browser'),
              selected: !_showLargeFiles,
              selectedColor: const Color(0xFF0FC5A9),
              backgroundColor: const Color(0xFF0B3A45),
              labelStyle: TextStyle(
                color: !_showLargeFiles
                    ? const Color(0xFF062B35)
                    : const Color(0xFFD7EAEB),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              onSelected: (_) {
                if (!_showLargeFiles) return;
                setState(() => _showLargeFiles = false);
                _load();
              },
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Large files'),
              selected: _showLargeFiles,
              selectedColor: const Color(0xFF0FC5A9),
              backgroundColor: const Color(0xFF0B3A45),
              labelStyle: TextStyle(
                color: _showLargeFiles
                    ? const Color(0xFF062B35)
                    : const Color(0xFFD7EAEB),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              onSelected: (_) {
                if (_showLargeFiles) return;
                setState(() => _showLargeFiles = true);
                _load();
              },
            ),
            const SizedBox(width: 10),
            if (_showLargeFiles)
              DropdownButton<int>(
                value: _minLargeFileMb,
                dropdownColor: const Color(0xFF0B3A45),
                underline: const SizedBox.shrink(),
                style: const TextStyle(color: Color(0xFFD7EAEB), fontSize: 12.5),
                items: const [
                  DropdownMenuItem(value: 100, child: Text('100 MB+')),
                  DropdownMenuItem(value: 250, child: Text('250 MB+')),
                  DropdownMenuItem(value: 500, child: Text('500 MB+')),
                  DropdownMenuItem(value: 1024, child: Text('1 GB+')),
                ],
                onChanged: _loading
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() => _minLargeFileMb = v);
                        _load();
                      },
              ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Up one folder',
              onPressed: _loading ? null : _goUp,
              icon: const Icon(Icons.arrow_upward, size: 18),
              color: const Color(0xFFB8D3D4),
            ),
            Expanded(
              child: Text(
                _currentPath,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF9EC0C2),
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Color(0xFF42E8D1)),
                      SizedBox(height: 12),
                      Text(
                        'Measuring folders and files on disk…',
                        style: TextStyle(color: Color(0xFF9EC0C2), fontSize: 13),
                      ),
                    ],
                  ),
                )
              : _entries.isEmpty
                  ? Center(
                      child: Text(
                        _showLargeFiles
                            ? 'No files larger than $_minLargeFileMb MB found under this folder.'
                            : 'No readable items found in this folder.',
                        style: const TextStyle(color: Color(0xFF9EC0C2)),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _entries.length,
                      itemBuilder: (_, index) {
                        final entry = _entries[index];
                        final barRatio =
                            (entry.sizeBytes / maxSize).clamp(0.0, 1.0);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B3A45),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.05),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: entry.isDirectory
                                ? () => _navigateTo(entry.fullPath)
                                : () => _reveal(entry),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    entry.isDirectory
                                        ? Icons.folder_rounded
                                        : Icons.insert_drive_file_outlined,
                                    color: entry.isProtected
                                        ? const Color(0xFFFFD166)
                                        : entry.isDirectory
                                            ? const Color(0xFF56B4E9)
                                            : const Color(0xFF42E8D1),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                entry.name,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                            ),
                                            if (entry.isProtected) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFFD166)
                                                      .withValues(alpha: 0.16),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: const Text(
                                                  'Protected',
                                                  style: TextStyle(
                                                    color: Color(0xFFFFD166),
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          child: LinearProgressIndicator(
                                            value: barRatio,
                                            minHeight: 4,
                                            color: entry.isProtected
                                                ? const Color(0xFFFFD166)
                                                : const Color(0xFF42E8D1),
                                            backgroundColor: Colors.white
                                                .withValues(alpha: 0.08),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          _showLargeFiles
                                              ? entry.fullPath
                                              : (entry.modifiedAt != null
                                                  ? 'Modified ${_formatDate(entry.modifiedAt)}'
                                                  : entry.fullPath),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF8AA8AB),
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    formatBytes(entry.sizeBytes),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: 'Reveal in Finder / Explorer',
                                    onPressed: () => _reveal(entry),
                                    icon: const Icon(
                                      Icons.folder_open_outlined,
                                      size: 18,
                                    ),
                                    color: const Color(0xFFB8D3D4),
                                  ),
                                  IconButton(
                                    tooltip: entry.isProtected
                                        ? 'Protected path cannot be removed here'
                                        : 'Move to Trash / Recycle Bin',
                                    onPressed: entry.isProtected
                                        ? null
                                        : () => _trash(entry),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                    ),
                                    color: const Color(0xFFFF8C69),
                                    disabledColor: const Color(0xFF47696E),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Click any folder to drill down. On macOS, sizes use deep du -sk scans. Protected development folders cannot be trashed from here.',
          style: TextStyle(color: Color(0xFF9EC0C2), fontSize: 11.5),
        ),
      ],
    );
  }
}
