import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../insight/advice.dart';
import '../insight/disk_scan.dart';
import '../insight/session.dart';

const _ink = Color(0xffeef5f8);
const _muted = Color(0xffa4b6c4);
const _stroke = Color(0xff293b48);
const _mint = Color(0xff54e3c0);
const _blue = Color(0xff82bbff);
const _gold = Color(0xffffcc81);
const _panel = Color(0xff152430);
const _background = Color(0xff0d1822);

/// This view only browses the last completed index. It never opens file
/// contents or hands a path to a cleanup operation.
class Explorer extends StatefulWidget {
  const Explorer({super.key, required this.session});
  final ScanSession session;

  @override
  State<Explorer> createState() => _ExplorerState();
}

class _ExplorerState extends State<Explorer> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String? _folder;
  bool _largest = false;
  ScanSession get session => widget.session;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _change({String? folder, bool largest = false}) {
    _search.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _folder = folder ?? _folder;
      _largest = largest;
    });
  }

  Future<void> _reveal(String path) async {
    if (session.demo || !path.startsWith('/')) return;
    try {
      final result = await Process.run('/usr/bin/open', ['-R', path]);
      if (result.exitCode == 0) return;
    } on ProcessException {
      // The selected file may have moved, or Finder may be unavailable.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Finder could not reveal this item. It may have moved since the scan.',
        ),
      ),
    );
  }

  List<DiskItem> _items(DiskReport report, String folder, String query) {
    if (_largest) {
      return report.largestFiles
          .where((item) => item.path.toLowerCase().contains(query))
          .toList();
    }
    if (query.isEmpty) return report.children(folder);
    final prefix = folder == '/' ? '/' : '$folder/';
    final found = <DiskItem>[];
    for (final entry in report.sizes.entries) {
      final path = entry.key;
      if (path == folder ||
          !path.startsWith(prefix) ||
          !path.substring(prefix.length).toLowerCase().contains(query)) {
        continue;
      }
      found.add(
        DiskItem(
          path: path,
          bytes: entry.value,
          isDirectory: report.isDirectory(path),
        ),
      );
    }
    found.sort((a, b) => b.bytes.compareTo(a.bytes));
    return found;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final report = session.report;
        if (report == null) return const SizedBox.shrink();
        final folder = _folder != null && report.isDirectory(_folder!)
            ? _folder!
            : report.root;
        final query = _search.text.trim().toLowerCase();
        final items = _items(report, folder, query);
        final scope = _largest ? report.root : folder;
        final total = report.sizeOf(scope);
        final partial = report.incomplete(scope);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _toolbar(),
            const SizedBox(height: 14),
            Expanded(
              child: Material(
                color: _panel,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  side: const BorderSide(color: _stroke),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    _location(report, folder, total, partial),
                    const Divider(height: 1, color: _stroke),
                    Expanded(
                      child: items.isEmpty
                          ? _empty(query.isNotEmpty)
                          : ListView.separated(
                              controller: _scroll,
                              itemCount: items.length,
                              separatorBuilder: (_, _) => const Divider(
                                height: 1,
                                color: _stroke,
                                indent: 16,
                                endIndent: 16,
                              ),
                              itemBuilder: (_, index) => _row(
                                report,
                                items[index],
                                total,
                                _largest || query.isNotEmpty,
                              ),
                            ),
                    ),
                    const Divider(height: 1, color: _stroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              report.minimumBytes > 0
                                  ? 'Items below ${bytesLabel(report.minimumBytes)} are included in folder totals.'
                                  : 'Folder sizes include all readable contents.',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 12,
                              ),
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _toolbar() {
    final tabs = Material(
      color: _panel,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _stroke),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _tab(false, Icons.folder_outlined, 'Browse'),
            _tab(true, Icons.insert_drive_file_outlined, 'Largest files'),
          ],
        ),
      ),
    );
    final field = SizedBox(
      height: 42,
      child: TextField(
        controller: _search,
        onChanged: (_) {
          if (_scroll.hasClients) _scroll.jumpTo(0);
          setState(() {});
        },
        style: const TextStyle(color: _ink, fontSize: 13),
        cursorColor: _mint,
        decoration: InputDecoration(
          hintText: _largest
              ? 'Filter the top 100 files'
              : 'Search this folder and below',
          hintStyle: const TextStyle(color: _muted, fontSize: 13),
          isDense: true,
          filled: true,
          fillColor: _panel,
          contentPadding: const EdgeInsets.symmetric(vertical: 13),
          prefixIcon: const Icon(Icons.search_rounded, color: _muted, size: 19),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 17),
                  onPressed: () => _change(largest: _largest),
                ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _stroke),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _mint),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (_, constraints) {
        if (constraints.maxWidth < 555) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(alignment: Alignment.centerLeft, child: tabs),
              const SizedBox(height: 8),
              field,
            ],
          );
        }
        return Row(
          children: [
            tabs,
            const SizedBox(width: 14),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 370),
                  child: field,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _tab(bool largest, IconData icon, String label) {
    final active = _largest == largest;
    final color = active ? _mint : _muted;
    return Semantics(
      selected: active,
      button: true,
      child: Ink(
        decoration: BoxDecoration(
          color: active ? const Color(0xff1e413f) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _change(largest: largest),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _location(DiskReport report, String folder, int total, bool partial) {
    final root = report.root;
    final segments = <String>[folder];
    while (segments.last != root && segments.last != '/') {
      final at = segments.last.lastIndexOf('/');
      segments.add(at <= 0 ? '/' : segments.last.substring(0, at));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 16, 11),
      child: Row(
        children: [
          if (!_largest) ...[
            _icon(
              Icons.arrow_upward_rounded,
              'Up one folder',
              segments.length == 1 ? null : () => _change(folder: segments[1]),
            ),
            _icon(
              Icons.storage_rounded,
              'Scan root',
              () => _change(folder: root),
            ),
            _icon(
              Icons.home_outlined,
              'Home folder',
              report.isDirectory(session.home)
                  ? () => _change(folder: session.home)
                  : null,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final segment in segments.reversed) ...[
                        if (segment != root)
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: _muted,
                            size: 16,
                          ),
                        Tooltip(
                          message: segment,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => _change(folder: segment),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 7,
                              ),
                              child: Text(
                                segment == '/'
                                    ? 'Data'
                                    : segment.split('/').last,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: segment == folder ? _ink : _muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ] else ...[
            const Icon(Icons.sort_rounded, color: _mint, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Largest files across the scan',
                style: TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          if (partial) ...[
            const Tooltip(
              message: 'Some paths could not be measured. This total covers readable items only.',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.info_outline_rounded, size: 15, color: _gold),
                  SizedBox(width: 5),
                  Text('Partial', style: TextStyle(color: _gold, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 12),
          ],
          Text(
            '${bytesLabel(total)} ${_largest ? 'scanned' : 'on disk'}',
            style: const TextStyle(
              color: _mint,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(DiskReport report, DiskItem item, int total, bool showPath) {
    final path = item.path;
    final folder = item.isDirectory;
    final exact = session.protected.contains(path);
    final inherited = session.protected.any((p) => path.startsWith('$p/'));
    final locked = exact || inherited;
    final protectable =
        !session.busy &&
        session.settingsError == null &&
        (!inherited || exact) &&
        path.startsWith('/') &&
        path.trim() == path &&
        !path.contains(RegExp(r'[\x00-\x1f\x7f\\]'));
    final fraction = total == 0 ? 0.0 : (item.bytes / total).clamp(0.0, 1.0);
    final color = folder ? _mint : _blue;
    final isPartial = folder && report.incomplete(path);
    final label = shortPath(path, session.home);
    return InkWell(
      onTap: folder
          ? () => _change(folder: path)
          : session.demo
          ? null
          : () => _reveal(path),
      hoverColor: const Color(0xff1a303c),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 35,
              height: 35,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                folder ? Icons.folder_rounded : Icons.description_outlined,
                color: color,
                size: 19,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Tooltip(
                message: path,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (isPartial)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Tooltip(
                              message: 'Some contents could not be measured',
                              child: Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: _gold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (showPath) ...[
                      const SizedBox(height: 3),
                      Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: fraction,
                      color: color,
                      backgroundColor: _background,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(5),
                      semanticsLabel: _largest
                          ? 'Share of scanned storage'
                          : 'Share of this folder',
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 98,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    bytesLabel(item.bytes),
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    fraction > 0 && fraction < .001
                        ? '<0.1%'
                        : '${(fraction * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _icon(
              locked ? Icons.shield_rounded : Icons.shield_outlined,
              exact
                  ? 'Remove your protection rule'
                  : inherited
                  ? 'Protected by a parent folder'
                  : 'Protect from cleanup',
              protectable ? () => session.toggleProtection(path) : null,
              color: locked ? _mint : _muted,
            ),
            _icon(
              Icons.folder_open_outlined,
              'Reveal in Finder',
              session.demo ? null : () => _reveal(path),
            ),
            SizedBox(
              width: 19,
              child: folder
                  ? const Icon(
                      Icons.chevron_right_rounded,
                      color: _muted,
                      size: 18,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _icon(
    IconData icon,
    String hint,
    VoidCallback? action, {
    Color color = _muted,
  }) {
    return IconButton(
      tooltip: hint,
      onPressed: action,
      iconSize: 18,
      color: color,
      disabledColor: color.withValues(alpha: .5),
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      icon: Icon(icon),
    );
  }

  Widget _empty(bool searching) => Center(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            searching ? Icons.search_off_rounded : Icons.folder_open_rounded,
            color: _muted,
            size: 30,
          ),
          const SizedBox(height: 10),
          Text(
            searching
                ? 'No matching items'
                : 'No individual items above the listing threshold',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted),
          ),
          if (searching)
            TextButton(
              onPressed: () => _change(largest: _largest),
              child: const Text('Clear search'),
            ),
        ],
      ),
    ),
  );
}
