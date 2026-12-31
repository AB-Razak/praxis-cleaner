import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'models/cleanup_target.dart';
import 'services/safe_cleaner.dart';
import 'widgets/android_cleaner_view.dart';
import 'widgets/cleanup_summary_dialog.dart';
import 'widgets/history_and_protection_dialog.dart';
import 'widgets/storage_breakdown_bar.dart';
import 'widgets/storage_explorer_view.dart';
import 'widgets/target_tile.dart';


class PraxisApp extends StatelessWidget {
  const PraxisApp({super.key, this.autoScan = true});
  final bool autoScan;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Praxis Cleaner',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0FC5A9),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: CleanerPage(autoScan: autoScan),
    );
  }
}

class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key, this.autoScan = true});
  final bool autoScan;

  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  final SafeCleaner _service = SafeCleaner();

  StreamSubscription<ScanUpdate>? _scanSub;
  AppSettingsState _settings = const AppSettingsState();
  List<CleanupTarget> _targets = const [];
  CleanupCategory? _activeCategory;
  bool _sortLargestFirst = true;
  bool _moveToTrash = true;
  int? _minFileAgeDays;
  int _activeTab = 0; // 0 = Desktop, 1 = Storage Explorer, 2 = Android (ADB)

  int _freeBytes = 0;
  bool _busy = true;
  double? _scanProgress;
  String _status = 'Scanning safe cleanup targets…';

  @override
  void initState() {
    super.initState();
    if (widget.autoScan) _init();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }

  Future<void> _init() async {
    final loaded = await _service.loadState();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
    });
    _scan();
  }

  List<CleanupTarget> get _foundTargets =>
      _targets.where((t) => t.exists && t.sizeBytes > 0).toList();

  List<CleanupTarget> get _selectedTargets =>
      _foundTargets.where((t) => t.selected).toList();

  int get _selectedBytes =>
      _selectedTargets.fold(0, (sum, t) => sum + t.sizeBytes);

  int get _totalFoundBytes =>
      _foundTargets.fold(0, (sum, t) => sum + t.sizeBytes);

  List<CleanupTarget> get _visibleTargets {
    final filtered = _activeCategory == null
        ? List<CleanupTarget>.from(_targets)
        : _targets.where((t) => t.category == _activeCategory).toList();

    if (_sortLargestFirst) {
      filtered.sort((a, b) {
        final cmp = b.sizeBytes.compareTo(a.sizeBytes);
        return cmp != 0 ? cmp : a.label.compareTo(b.label);
      });
    } else {
      filtered.sort((a, b) => a.label.compareTo(b.label));
    }
    return filtered;
  }

  String _lastCleanedLabel() {
    final last = _settings.lastCleanedAt;
    if (last == null) return 'Never cleaned with Praxis yet';
    final diff = DateTime.now().difference(last);
    if (diff.inDays == 0) return 'Last cleaned today';
    if (diff.inDays == 1) return 'Last cleaned yesterday';
    return 'Last cleaned ${diff.inDays} days ago';
  }

  void _scan() {
    _scanSub?.cancel();
    setState(() {
      _busy = true;
      _scanProgress = 0;
      _targets = _service.buildTargets(
        customCleanupPaths: _settings.customCleanupPaths,
      );
      _status = 'Scanning safe cleanup targets…';
    });

    _scanSub = _service
        .scanStream(
          customProtectedPaths: _settings.customProtectedPaths,
          customCleanupPaths: _settings.customCleanupPaths,
        )
        .listen(
      (update) {
        if (!mounted) return;
        setState(() {
          _targets = _targets
              .map((t) => t.id == update.target.id ? update.target : t)
              .toList();
          _scanProgress = update.totalCount == 0
              ? null
              : update.completedCount / update.totalCount;
          if (update.freeBytes != null) {
            _freeBytes = update.freeBytes!;
          }
          _status =
              'Scanning ${update.completedCount}/${update.totalCount}: ${update.target.label}…';
        });
      },
      onDone: () {
        if (!mounted) return;
        final foundCount = _foundTargets.length;
        setState(() {
          _busy = false;
          _scanProgress = null;
          _status = foundCount > 0
              ? 'Found $foundCount target${foundCount == 1 ? '' : 's'} (${formatBytes(_totalFoundBytes)} total)'
              : 'No cleanup targets with data were found';
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _scanProgress = null;
          _status = 'Scan finished with some warnings';
        });
      },
    );
  }

  void _toggleTarget(String id, bool selected) {
    setState(() {
      _targets = _targets
          .map((t) => t.id == id ? t.copyWith(selected: selected) : t)
          .toList();
    });
  }

  void _selectAll(bool value) {
    setState(() {
      _targets = _targets
          .map((t) => t.exists && t.sizeBytes > 0
              ? t.copyWith(selected: value)
              : t)
          .toList();
    });
  }

  Future<void> _openHistoryDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => HistoryAndProtectionDialog(
        initialState: _settings,
        onSaveProtectedPaths: (paths) async {
          final updated = _settings.copyWith(customProtectedPaths: paths);
          setState(() => _settings = updated);
          await _service.saveState(updated);
          if (mounted) _scan();
        },
        onSaveCustomCleanupPaths: (paths) async {
          final updated = _settings.copyWith(customCleanupPaths: paths);
          setState(() => _settings = updated);
          await _service.saveState(updated);
          if (mounted) _scan();
        },
        onExportCsv: () => _service.exportHistoryCsv(_settings),
      ),
    );
  }

  Future<void> _clean() async {
    final selected = _selectedTargets;
    if (selected.isEmpty) return;

    final ageNote = _minFileAgeDays == null
        ? ''
        : ' (only files older than $_minFileAgeDays days)';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0B3A45),
        title: Text(
          _minFileAgeDays != null
              ? 'Clean stale files (>$_minFileAgeDays days)?'
              : _moveToTrash
                  ? 'Move selected caches to Trash?'
                  : 'Permanently delete selected caches?',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Processing ${selected.length} folder${selected.length == 1 ? '' : 's'}$ageNote:',
                style: const TextStyle(color: Color(0xFFD7EAEB)),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: selected.length,
                  itemBuilder: (_, index) {
                    final item = selected[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${item.label} (${formatBytes(item.sizeBytes)})${item.isAppRunning ? ' [app open]' : ''}',
                        style: const TextStyle(
                          color: Color(0xFF42E8D1),
                          fontSize: 13,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Android SDK, ADB, Flutter, Gradle, .android, and project folders remain protected.',
                style: TextStyle(color: Color(0xFFB8D3D4), fontSize: 12.5),
              ),
            ],
          ),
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
            child: Text(
              _minFileAgeDays != null
                  ? 'Clean >${_minFileAgeDays}d files'
                  : _moveToTrash
                      ? 'Move ${formatBytes(_selectedBytes)}'
                      : 'Delete ${formatBytes(_selectedBytes)}',
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _scanProgress = null;
      _status = _minFileAgeDays != null
          ? 'Removing files older than $_minFileAgeDays days…'
          : _moveToTrash
              ? 'Moving ${selected.length} caches to Trash…'
              : 'Deleting ${selected.length} selected caches…';
    });

    final report = await _service.clean(
      selected,
      moveToTrash: _moveToTrash,
      minFileAgeDays: _minFileAgeDays,
      customProtectedPaths: _settings.customProtectedPaths,
    );
    if (!mounted) return;

    if (report.totalFreedBytes > 0) {
      final entry = CleanupHistoryEntry(
        timestamp: DateTime.now(),
        freedBytes: report.totalFreedBytes,
        itemCount: report.succeededCount,
        movedToTrash: report.movedToTrash,
      );
      final updated = _settings.copyWith(
        history: [..._settings.history, entry],
      );
      setState(() => _settings = updated);
      await _service.saveState(updated);
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => CleanupSummaryDialog(report: report),
    );

    if (!mounted) return;
    _scan();
  }

  Future<void> _revealPath(String path, String label) async {
    final ok = await _service.revealInFileManager(path);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open $label')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF062B35),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(),
                const SizedBox(height: 14),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          icon: Icon(Icons.cleaning_services_outlined, size: 16),
                          label: Text('Caches'),
                        ),
                        ButtonSegment(
                          value: 1,
                          icon: Icon(Icons.folder_copy_outlined, size: 16),
                          label: Text('Storage Explorer'),
                        ),
                        ButtonSegment(
                          value: 2,
                          icon: Icon(Icons.phone_android, size: 16),
                          label: Text('Android (ADB)'),
                        ),
                      ],
                      selected: {_activeTab},
                      onSelectionChanged: (s) =>
                          setState(() => _activeTab = s.first),
                    ),
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: switch (_activeTab) {
                    0 => _buildDesktopView(),
                    1 => StorageExplorerView(
                        customProtectedPaths: _settings.customProtectedPaths,
                      ),
                    _ => const AndroidCleanerView(),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopView() {
    final foundCount = _foundTargets.length;
    final selectedCount = _selectedTargets.length;
    final visible = _visibleTargets;

    final freeGb = _freeBytes / (1024 * 1024 * 1024);
    final isKnownFree = _freeBytes > 0;
    final isCriticalLow = isKnownFree && freeGb < 10;
    final isLowSpace = isKnownFree && freeGb < _settings.lowSpaceThresholdGb;
    final freeAccent = isCriticalLow
        ? const Color(0xFFFF6B6B)
        : isLowSpace
            ? const Color(0xFFFFD166)
            : Colors.white;
    final freeSubtitle = isCriticalLow
        ? 'Critically low disk space (< 10 GB)'
        : isLowSpace
            ? 'Low space (below ${_settings.lowSpaceThresholdGb} GB threshold)'
            : 'Free space on primary drive';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _buildKpiCard(
              title: 'Available storage',
              value: formatBytes(_freeBytes),
              subtitle: freeSubtitle,
              icon: isLowSpace ? Icons.warning_amber_rounded : Icons.storage,
              accent: freeAccent,
              borderColor: isCriticalLow
                  ? const Color(0xFFFF6B6B).withValues(alpha: 0.6)
                  : isLowSpace
                      ? const Color(0xFFFFD166).withValues(alpha: 0.5)
                      : null,
            ),
            const SizedBox(width: 16),
            _buildKpiCard(
              title: 'Selected to reclaim',
              value: formatBytes(_selectedBytes),
              subtitle: foundCount == 0
                  ? _lastCleanedLabel()
                  : '$selectedCount of $foundCount selected · ${_lastCleanedLabel()}',
              icon: Icons.auto_awesome,
              accent: const Color(0xFF42E8D1),
            ),
          ],
        ),
        const SizedBox(height: 12),
        StorageBreakdownBar(targets: _targets),
        const SizedBox(height: 12),
        _buildFilterBar(foundCount, selectedCount),
        const SizedBox(height: 8),
        Expanded(
          child: visible.isEmpty && _busy
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF42E8D1)),
                )
              : visible.isEmpty
                  ? const Center(
                      child: Text(
                        'No targets match this filter.',
                        style: TextStyle(color: Color(0xFF9EC0C2)),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, index) {
                        final target = visible[index];
                        return TargetTile(
                          target: target,
                          disabled: _busy,
                          onChanged: (value) => _toggleTarget(target.id, value),
                          onReveal: () =>
                              _revealPath(target.fullPath, target.label),
                          onRevealPath: (path) => _revealPath(path, path),
                        );
                      },
                    ),
        ),
        const SizedBox(height: 10),
        _buildProtectedBanner(),
        const SizedBox(height: 12),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Row(
          children: [
            Checkbox(
              value: _moveToTrash,
              activeColor: const Color(0xFF0FC5A9),
              checkColor: const Color(0xFF062B35),
              onChanged: _busy || _minFileAgeDays != null
                  ? null
                  : (v) => setState(() => _moveToTrash = v ?? true),
            ),
            Text(
              'Trash mode',
              style: TextStyle(
                color: _minFileAgeDays != null
                    ? const Color(0xFF6B8E92)
                    : const Color(0xFFD7EAEB),
                fontSize: 12.5,
              ),
            ),
            const SizedBox(width: 14),
            DropdownButton<int?>(
              value: _minFileAgeDays,
              dropdownColor: const Color(0xFF0B3A45),
              underline: const SizedBox.shrink(),
              style: const TextStyle(color: Color(0xFFD7EAEB), fontSize: 12.5),
              items: const [
                DropdownMenuItem(value: null, child: Text('All files')),
                DropdownMenuItem(value: 30, child: Text('Older than 30d')),
                DropdownMenuItem(value: 60, child: Text('Older than 60d')),
                DropdownMenuItem(value: 90, child: Text('Older than 90d')),
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _minFileAgeDays = v),
            ),
            const SizedBox(width: 16),
            OutlinedButton.icon(
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Scan again'),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0FC5A9),
                foregroundColor: const Color(0xFF062B35),
                disabledBackgroundColor: const Color(0xFF1A4B56),
                disabledForegroundColor: const Color(0xFF6B8E92),
              ),
              onPressed: _busy || selectedCount == 0 ? null : _clean,
              icon: Icon(
                _minFileAgeDays == null && _moveToTrash
                    ? Icons.delete_outline
                    : Icons.cleaning_services,
                size: 18,
              ),
              label: Text(
                selectedCount == 0
                    ? 'Run safe cleanup'
                    : _minFileAgeDays != null
                        ? 'Clean >${_minFileAgeDays}d'
                        : 'Clean ${formatBytes(_selectedBytes)}',
              ),
            ),
          ],
        )),
        const SizedBox(height: 6),
        Text(
          _status,
          style: const TextStyle(color: Color(0xFF9EC0C2), fontSize: 12),
        ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(
              value: _scanProgress,
              color: const Color(0xFF42E8D1),
              backgroundColor: const Color(0xFF0B3A45),
            ),
          ),
      ],
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            'assets/praxis_logo.png',
            width: 54,
            height: 54,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Praxis Cleaner',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'Safe storage management for macOS, Windows, and Android (ADB)',
                style: TextStyle(color: Color(0xFFB8D3D4), fontSize: 13),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'History, protected paths & custom targets',
          onPressed: _busy ? null : _openHistoryDialog,
          icon: const Icon(Icons.tune_rounded),
          color: const Color(0xFFB8D3D4),
        ),
        const SizedBox(width: 4),
        const Chip(
          avatar: Icon(
            Icons.shield_outlined,
            size: 16,
            color: Color(0xFF42E8D1),
          ),
          backgroundColor: Color(0xFF0B3A45),
          side: BorderSide(color: Color(0xFF1F636E)),
          label: Text(
            'PROTECTED MODE',
            style: TextStyle(
              color: Color(0xFF42E8D1),
              fontWeight: FontWeight.w700,
              fontSize: 11.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBar(int foundCount, int selectedCount) {
    final categories = <(CleanupCategory?, String)>[
      (null, 'All'),
      (CleanupCategory.xcode, 'Xcode'),
      (CleanupCategory.browser, 'Browsers'),
      (CleanupCategory.app, 'Apps'),
      (CleanupCategory.dev, 'Dev'),
      (CleanupCategory.system, 'System'),
    ];

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: categories.map((entry) {
                final (category, label) = entry;
                final selected = _activeCategory == category;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    selectedColor: const Color(0xFF0FC5A9),
                    backgroundColor: const Color(0xFF0B3A45),
                    labelStyle: TextStyle(
                      color: selected
                          ? const Color(0xFF062B35)
                          : const Color(0xFFD7EAEB),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: selected
                          ? const Color(0xFF0FC5A9)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                    onSelected: (_) =>
                        setState(() => _activeCategory = category),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton.icon(
          onPressed: () =>
              setState(() => _sortLargestFirst = !_sortLargestFirst),
          icon: Icon(
            _sortLargestFirst ? Icons.arrow_downward : Icons.sort_by_alpha,
            size: 16,
          ),
          label: Text(_sortLargestFirst ? 'Largest' : 'A–Z'),
        ),
        TextButton(
          onPressed: _busy || foundCount == 0 ? null : () => _selectAll(true),
          child: const Text('Select all'),
        ),
        TextButton(
          onPressed:
              _busy || selectedCount == 0 ? null : () => _selectAll(false),
          child: const Text('Clear'),
        ),
      ],
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accent,
    Color? borderColor,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF0B3A45),
          borderRadius: BorderRadius.circular(18),
          border: borderColor == null ? null : Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFFB8D3D4),
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: borderColor != null
                          ? accent
                          : const Color(0xFF8AA8AB),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProtectedBanner() {
    final customCount = _settings.customProtectedPaths.length;
    final customText = customCount > 0
        ? ' + $customCount custom path${customCount == 1 ? '' : 's'}'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF0B3A45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.verified_user_outlined,
            color: Color(0xFF42E8D1),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Always protected: Android SDK, ADB/platform-tools, Flutter, Gradle, .android, and project folders$customText.',
              style: const TextStyle(color: Color(0xFFD7EAEB), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
