import 'dart:async';
import 'dart:convert';
import 'dart:io';

const _data = '/System/Volumes/Data';
const _unknown = (totalBytes: 0, freeBytes: 0);
typedef DiskCapacity = ({int totalBytes, int freeBytes});

/// Data-volume paths are presented using the same names as Finder.
String displayDiskPath(String path) {
  if (path == _data) return '/';
  return path.startsWith('$_data/') ? path.substring(_data.length) : path;
}

bool _under(String path, String root) =>
    root == '/' || path == root || path.startsWith('$root/');

class DiskItem {
  const DiskItem({
    required this.path,
    required this.bytes,
    required this.isDirectory,
  });
  final String path;
  final int bytes;
  final bool isDirectory;
  String get name => path == '/' ? path : path.split('/').last;
}

class ScanProgress {
  const ScanProgress(this.path, this.entries);
  final String path;
  final int entries;
}

class ScanCancelled implements Exception {
  const ScanCancelled();
  @override
  String toString() => 'Scan cancelled';
}

/// Index of significant items. A directory already includes all its descendants,
/// including items below the reporting threshold. Never sum the whole index.
class DiskReport {
  DiskReport({
    required this.totalBytes,
    required this.freeBytes,
    required this.scannedBytes,
    required Map<String, int> sizes,
    required Set<String> directories,
    required this.skippedCount,
    required List<String> skippedPaths,
    this.root = '/',
    this.minimumBytes = 0,
  }) : sizes = Map.unmodifiable(sizes),
       _directories = Set.unmodifiable(directories),
       _skips = List.unmodifiable(skippedPaths),
       skippedPaths = List.unmodifiable(skippedPaths.take(50));

  final int totalBytes, freeBytes, scannedBytes, skippedCount, minimumBytes;
  final String root;
  final Map<String, int> sizes;
  final Set<String> _directories;
  final List<String> _skips, skippedPaths;
  bool get capacityKnown => totalBytes > 0;
  int get usedBytes => totalBytes - freeBytes;
  int sizeOf(String path) => sizes[displayDiskPath(path)] ?? 0;
  bool isDirectory(String path) => _directories.contains(displayDiskPath(path));

  /// Conservatively flag partial trees even when the UI sample was truncated.
  bool incomplete(String path) {
    final key = displayDiskPath(path);
    return skippedCount > _skips.length ||
        _skips.any((p) => _under(p, key) || _under(key, p));
  }

  DiskItem _item(String path) => DiskItem(
    path: path,
    bytes: sizes[path]!,
    isDirectory: _directories.contains(path),
  );
  static int _largestFirst(DiskItem a, DiskItem b) => a.bytes == b.bytes
      ? a.path.compareTo(b.path)
      : b.bytes.compareTo(a.bytes);

  late final List<DiskItem> largestFiles = List.unmodifiable(
    (sizes.keys.where((p) => !_directories.contains(p)).map(_item).toList()
          ..sort(_largestFirst))
        .take(100),
  );

  List<DiskItem> children(String path) {
    final key = displayDiskPath(path);
    final prefix = key == '/' ? '/' : '$key/';
    return sizes.keys
        .where(
          (p) =>
              p.length > prefix.length &&
              p.startsWith(prefix) &&
              p.indexOf('/', prefix.length) == -1,
        )
        .map(_item)
        .toList()
      ..sort(_largestFirst);
  }
}

/// Physical APFS container capacity covers all its volumes. The "Used" field
/// from df on / only accounts for the sealed system volume.
DiskCapacity? parseDiskCapacity(String plist) {
  int? value(String key) {
    final field = RegExp('<key>$key</key>\\s*<integer>([0-9]+)</integer>');
    return int.tryParse(field.firstMatch(plist)?.group(1) ?? '');
  }

  final total = value('APFSContainerSize');
  final free = value('APFSContainerFree');
  if (total == null || total <= 0 || free == null || free > total) return null;
  return (totalBytes: total, freeBytes: free);
}

DiskCapacity? parseDfCapacity(String output) {
  for (final line in const LineSplitter().convert(output).skip(1)) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 4) continue;
    final total = int.tryParse(fields[1]);
    final free = int.tryParse(fields[3]);
    if (total == null ||
        total <= 0 ||
        free == null ||
        free < 0 ||
        free > total) {
      continue;
    }
    return (totalBytes: total * 1024, freeBytes: free * 1024);
  }
  return null;
}

class DiskScanner {
  DiskScanner({this.minimumBytes = 8 * 1024 * 1024});
  final int minimumBytes;
  bool _running = false, _cancelled = false;
  Process? _du;

  static Future<DiskCapacity> capacity() async {
    final target = Platform.isMacOS ? _data : '/';
    Future<String> run(String command, List<String> args) async {
      Process? process;
      try {
        process = await Process.start(command, args);
        final output = utf8.decoder.bind(process.stdout).join();
        final errors = process.stderr.drain<void>();
        final code = await process.exitCode.timeout(const Duration(seconds: 6));
        await errors;
        final text = await output;
        if (code == 0) return text;
      } on TimeoutException {
        process?.kill();
      } on ProcessException {
        // A denied diskutil call can still fall back to df.
      }
      return '';
    }

    if (Platform.isMacOS) {
      final info = await run('/usr/sbin/diskutil', ['info', '-plist', target]);
      final physical = parseDiskCapacity(info);
      if (physical != null) return physical;
    }
    return parseDfCapacity(await run('/bin/df', ['-kP', target])) ?? _unknown;
  }

  void cancel() {
    _cancelled = true;
    _du?.kill();
  }

  void _check() {
    if (_cancelled) throw const ScanCancelled();
  }

  /// One physical traversal. -P ignores link targets, -x prevents traversing
  /// simulator mounts and other disks. du deduplicates hard links and counts
  /// allocated blocks, so e.g. Docker.raw is never charged its virtual limit.
  Future<DiskReport> scan({
    String root = _data,
    void Function(ScanProgress)? onProgress,
  }) async {
    if (_running) throw StateError('A disk scan is already in progress.');
    if (minimumBytes < 0) throw ArgumentError.value(minimumBytes);
    _running = true;
    _cancelled = false;
    try {
      final source = Directory(root).absolute.path;
      if (await FileSystemEntity.type(source, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw FileSystemException(
          'Select a readable folder, not a link',
          source,
        );
      }
      _check();
      final index = _Index(source, onProgress);
      index.progress(force: true);
      _check();
      // -a and -d are mutually exclusive on macOS. -t limits rows at the
      // source without losing deeply nested build outputs or disc images.
      final threshold = minimumBytes == 0 ? 0 : minimumBytes - 1;
      final args = [
        if (Platform.isMacOS) ...['--libxo', 'json,pretty'],
        '-P',
        '-x',
        '-k',
        '-a',
        if (threshold > 0) ...['-t', '$threshold'],
        source,
      ];
      final process = _du = await Process.start(
        '/usr/bin/du',
        args,
        environment: const {'LC_ALL': 'C'},
      );
      if (_cancelled) process.kill();
      final warnings = _lines(process.stderr).forEach(index.warning);
      final entries = _lines(process.stdout).asyncMap((line) async {
        if (!_cancelled) await index.accept(line);
      }).drain<void>();
      await Future.wait([warnings, entries]);
      final code = await process.exitCode;
      _du = null;
      _check();
      if (!index.sizes.containsKey(index.root)) {
        // A selected small folder may have no entries over the cutoff.
        if (code == 0 && minimumBytes > 0 && source != _data) {
          final summary = await Process.run('/usr/bin/du', ['-Pxsk', source]);
          _check();
          if (summary.exitCode == 0) {
            await index.accept((summary.stdout as String).trimRight());
          }
        }
        if (!index.sizes.containsKey(index.root)) {
          throw FileSystemException(
            index.firstError ??
                'No folder totals returned. Check access and try again.',
            source,
          );
        }
      }
      if (code != 0 && index.skips.isEmpty) {
        throw ProcessException(
          '/usr/bin/du',
          args,
          'Scan did not complete',
          code,
        );
      }
      final volume = await capacity();
      _check();
      index.progress(force: true);
      _check();
      return DiskReport(
        root: index.root,
        minimumBytes: minimumBytes,
        totalBytes: volume.totalBytes,
        freeBytes: volume.freeBytes,
        scannedBytes: index.sizes[index.root]!,
        sizes: index.sizes,
        directories: index.directories,
        skippedCount: index.skippedCount,
        skippedPaths: index.skips,
      );
    } finally {
      _du?.kill();
      _du = null;
      _running = false;
    }
  }

  static Stream<String> _lines(Stream<List<int>> input) => input
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
}

class _Index {
  _Index(this.source, this.onProgress) : root = displayDiskPath(source);
  final String source, root;
  final void Function(ScanProgress)? onProgress;
  final sizes = <String, int>{};
  final directories = <String>{};
  final skips = <String>[];
  final clock = Stopwatch()..start();
  int skippedCount = 0;
  String? firstError, current;
  int? _blocks;

  void progress({bool force = false}) {
    if (!force && clock.elapsedMilliseconds < 180) return;
    clock.reset();
    onProgress?.call(ScanProgress(current ?? root, sizes.length));
  }

  void warning(String line) {
    if (line.isEmpty) return;
    firstError ??= line;
    final path = line.replaceFirst(RegExp(r'^du: '), '');
    final end = path.lastIndexOf(': ');
    skip(end > 0 && path.startsWith('/') ? path.substring(0, end) : source);
  }

  void skip(String raw) {
    skippedCount++;
    if (skips.length < 8192) skips.add(displayDiskPath(raw));
    progress();
  }

  /// libxo escapes whitespace in filenames (including line breaks). Parse
  /// individual fields as they arrive instead of buffering a disk-sized JSON
  /// document. The tab variant also supports df/du test hosts without libxo.
  Future<void> accept(String line) async {
    final field = line.trimLeft();
    if (field.startsWith('"blocks":')) {
      _blocks = int.tryParse(field.substring(9).replaceAll(',', '').trim());
      return;
    }
    int? blocks;
    String raw;
    if (field.startsWith('"path":')) {
      blocks = _blocks;
      _blocks = null;
      try {
        // Some libxo versions leave literal tabs unescaped in JSON strings.
        raw = jsonDecode(field.substring(7).replaceAll('\t', r'\t')) as String;
      } on FormatException {
        skip(source);
        return;
      }
    } else {
      final tab = line.indexOf('\t');
      if (tab < 1) return;
      blocks = int.tryParse(line.substring(0, tab).trim());
      raw = line.substring(tab + 1);
    }
    if (blocks == null || blocks < 0 || !_under(raw, source)) {
      skip(source);
      return;
    }
    final path = displayDiskPath(raw);
    final type = await FileSystemEntity.type(raw, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      skip(raw);
      return;
    }
    if (type == FileSystemEntityType.directory) {
      directories.add(path);
    } else if (type != FileSystemEntityType.file) {
      return;
    }
    sizes[path] = blocks * 1024;
    current = path;
    progress();
  }
}
