import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../models/cleanup_target.dart';

class SafeCleaner {
  static const List<String> protectedMarkers = [
    '.android',
    'android/sdk',
    'platform-tools',
    'flutter',
    '.gradle',
    'pythonprojects',
  ];

  static bool isProtectedPath(
    String rawPath, {
    List<String> customProtectedPaths = const [],
  }) {
    final normalized = rawPath.replaceAll('\\', '/').trim().toLowerCase();
    if (normalized.isEmpty || normalized == '/') {
      return true;
    }
    for (final marker in protectedMarkers) {
      if (normalized.contains(marker)) {
        return true;
      }
    }
    for (final custom in customProtectedPaths) {
      final normCustom = custom.replaceAll('\\', '/').trim().toLowerCase();
      if (normCustom.isNotEmpty && normalized.contains(normCustom)) {
        return true;
      }
    }
    return false;
  }

  File get _stateFile {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'] ?? env['USERPROFILE'] ?? '';
      return File('$appData\\PraxisCleaner\\state.json');
    }
    final home = env['HOME'] ?? '';
    return File('$home/.praxis_cleaner/state.json');
  }

  Future<AppSettingsState> loadState() async {
    try {
      final file = _stateFile;
      if (!file.existsSync()) return const AppSettingsState();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        return AppSettingsState.fromJson(decoded);
      }
      return const AppSettingsState();
    } catch (_) {
      return const AppSettingsState();
    }
  }

  Future<void> saveState(AppSettingsState state) async {
    try {
      final file = _stateFile;
      if (!file.parent.existsSync()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(jsonEncode(state.toJson()));
    } catch (_) {
      // Ignore persistence errors so cleanup remains usable.
    }
  }

  static String buildHistoryCsv(List<CleanupHistoryEntry> history) {
    final buffer = StringBuffer()
      ..writeln('Timestamp,Freed Bytes,Freed Formatted,Items Cleaned,Mode');
    for (final entry in history) {
      final mode = entry.movedToTrash ? 'Moved to Trash' : 'Permanent Delete';
      buffer.writeln(
        '${entry.timestamp.toIso8601String()},'
        '${entry.freedBytes},'
        '"${formatBytes(entry.freedBytes)}",'
        '${entry.itemCount},'
        '"$mode"',
      );
    }
    return buffer.toString();
  }

  Future<String?> exportHistoryCsv(AppSettingsState state) async {
    try {
      final env = Platform.environment;
      final downloadsDir = Platform.isWindows
          ? '${env['USERPROFILE'] ?? ''}\\Downloads'
          : '${env['HOME'] ?? ''}/Downloads';
      final sep = Platform.pathSeparator;
      final file = File('$downloadsDir${sep}praxis_cleaner_history.csv');
      if (!file.parent.existsSync()) {
        await file.parent.create(recursive: true);
      }
      await file.writeAsString(buildHistoryCsv(state.history));
      return file.path;
    } catch (_) {
      return null;
    }
  }

  List<CleanupTarget> buildTargets({
    List<String> customCleanupPaths = const [],
  }) {
    final env = Platform.environment;
    final targets = <CleanupTarget>[];

    if (Platform.isMacOS) {
      final home = env['HOME'] ?? '';
      if (home.isNotEmpty) {
        targets.addAll([
          CleanupTarget(
            id: 'xcode_derived_data',
            label: 'Xcode DerivedData',
            description: 'Build intermediates and index caches (safe to rebuild)',
            fullPath: '$home/Library/Developer/Xcode/DerivedData',
            category: CleanupCategory.xcode,
            processHint: 'Xcode',
          ),
          CleanupTarget(
            id: 'xcode_device_support',
            label: 'Xcode iOS DeviceSupport',
            description: 'Debug symbols for connected iOS devices',
            fullPath: '$home/Library/Developer/Xcode/iOS DeviceSupport',
            category: CleanupCategory.xcode,
            selected: false,
            processHint: 'Xcode',
            warning:
                'Xcode will re-download symbols next time you connect a device',
          ),
          CleanupTarget(
            id: 'xcode_archives',
            label: 'Xcode Archives',
            description: 'Old app archive bundles stored by Xcode',
            fullPath: '$home/Library/Developer/Xcode/Archives',
            category: CleanupCategory.xcode,
            selected: false,
            processHint: 'Xcode',
            warning: 'Keep if you still need dSYMs for uploaded builds',
          ),
          CleanupTarget(
            id: 'xcode_sim_caches',
            label: 'CoreSimulator Caches',
            description: 'Temporary iOS Simulator caches',
            fullPath: '$home/Library/Developer/CoreSimulator/Caches',
            category: CleanupCategory.xcode,
            selected: false,
            processHint: 'Simulator',
          ),
          CleanupTarget(
            id: 'mac_google_cache',
            label: 'Google & Chrome Cache',
            description: 'Cached web files and updater data',
            fullPath: '$home/Library/Caches/Google',
            category: CleanupCategory.browser,
            processHint: 'Google Chrome',
          ),
          CleanupTarget(
            id: 'mac_brave_cache',
            label: 'Brave Browser Cache',
            description: 'Temporary browser files',
            fullPath: '$home/Library/Caches/BraveSoftware',
            category: CleanupCategory.browser,
            processHint: 'Brave Browser',
          ),
          CleanupTarget(
            id: 'mac_comet_cache',
            label: 'Comet Cache',
            description: 'Temporary browser cache files',
            fullPath: '$home/Library/Caches/Comet',
            category: CleanupCategory.browser,
            processHint: 'Comet',
          ),
          CleanupTarget(
            id: 'mac_opera_gx_cache',
            label: 'Opera GX Cache',
            description: 'Temporary browser cache files',
            fullPath: '$home/Library/Caches/com.operasoftware.OperaGX',
            category: CleanupCategory.browser,
            processHint: 'Opera',
          ),
          CleanupTarget(
            id: 'mac_spotify_cache',
            label: 'Spotify Cache',
            description: 'Streamed audio and image cache',
            fullPath: '$home/Library/Caches/com.spotify.client',
            category: CleanupCategory.app,
            processHint: 'Spotify',
          ),
          CleanupTarget(
            id: 'mac_vscode_shipit',
            label: 'VS Code Update Cache',
            description: 'Leftover ShipIt installer files',
            fullPath: '$home/Library/Caches/com.microsoft.VSCode.ShipIt',
            category: CleanupCategory.app,
            processHint: 'Code',
          ),
          CleanupTarget(
            id: 'mac_codex_cache',
            label: 'Codex Cache',
            description: 'Temporary application cache',
            fullPath: '$home/Library/Caches/com.openai.codex',
            category: CleanupCategory.app,
            processHint: 'Codex',
          ),
          CleanupTarget(
            id: 'mac_homebrew_cache',
            label: 'Homebrew Download Cache',
            description: 'Downloaded formula and cask installers',
            fullPath: '$home/Library/Caches/Homebrew',
            category: CleanupCategory.dev,
            selected: false,
          ),
          CleanupTarget(
            id: 'mac_cocoapods_cache',
            label: 'CocoaPods Cache',
            description: 'Downloaded iOS/macOS pod archives',
            fullPath: '$home/Library/Caches/CocoaPods',
            category: CleanupCategory.dev,
            selected: false,
          ),
          CleanupTarget(
            id: 'mac_npm_cache',
            label: 'npm Cache',
            description: 'Cached JavaScript packages',
            fullPath: '$home/.npm/_cacache',
            category: CleanupCategory.dev,
            selected: false,
          ),
          CleanupTarget(
            id: 'mac_pip_cache',
            label: 'pip Cache',
            description: 'Cached Python wheels and downloads',
            fullPath: '$home/Library/Caches/pip',
            category: CleanupCategory.dev,
            selected: false,
          ),
        ]);
      }
    } else {
      final localAppData = env['LOCALAPPDATA'] ?? '';
      if (localAppData.isNotEmpty) {
        targets.addAll([
          CleanupTarget(
            id: 'win_chrome_cache',
            label: 'Google Chrome Cache',
            description: 'Temporary browser cache files',
            fullPath: '$localAppData\\Google\\Chrome\\User Data\\Default\\Cache',
            category: CleanupCategory.browser,
            processHint: 'chrome.exe',
          ),
          CleanupTarget(
            id: 'win_edge_cache',
            label: 'Microsoft Edge Cache',
            description: 'Temporary browser cache files',
            fullPath:
                '$localAppData\\Microsoft\\Edge\\User Data\\Default\\Cache',
            category: CleanupCategory.browser,
            processHint: 'msedge.exe',
          ),
          CleanupTarget(
            id: 'win_spotify_storage',
            label: 'Spotify Storage',
            description: 'Streamed audio and image cache',
            fullPath: '$localAppData\\Spotify\\Storage',
            category: CleanupCategory.app,
            processHint: 'Spotify.exe',
          ),
          CleanupTarget(
            id: 'win_vscode_cache',
            label: 'VS Code Cache',
            description: 'Temporary editor cache files',
            fullPath: '$localAppData\\Code\\Cache',
            category: CleanupCategory.app,
            processHint: 'Code.exe',
          ),
          CleanupTarget(
            id: 'win_npm_cache',
            label: 'npm Cache',
            description: 'Cached JavaScript packages',
            fullPath: '$localAppData\\npm-cache',
            category: CleanupCategory.dev,
            selected: false,
          ),
          CleanupTarget(
            id: 'win_pip_cache',
            label: 'pip Cache',
            description: 'Cached Python wheels and downloads',
            fullPath: '$localAppData\\pip\\Cache',
            category: CleanupCategory.dev,
            selected: false,
          ),
          CleanupTarget(
            id: 'win_crash_dumps',
            label: 'Windows Crash Dumps',
            description: 'Old application crash dump files',
            fullPath: '$localAppData\\CrashDumps',
            category: CleanupCategory.system,
          ),
        ]);
      }
    }

    for (var i = 0; i < customCleanupPaths.length; i++) {
      final path = customCleanupPaths[i].trim();
      if (path.isEmpty) continue;
      final label = path
              .split(RegExp(r'[/\\]'))
              .where((part) => part.isNotEmpty)
              .lastOrNull ??
          path;
      targets.add(
        CleanupTarget(
          id: 'custom_$i',
          label: label,
          description: 'Custom target: $path',
          fullPath: path,
          category: CleanupCategory.system,
          selected: false,
        ),
      );
    }

    return targets;
  }

  Future<String> _fetchProcessSnapshot() async {
    try {
      if (Platform.isWindows) {
        final res = await Process.run('tasklist', ['/NH']);
        return res.stdout.toString().toLowerCase();
      }
      final res = await Process.run('ps', ['-axo', 'comm=']);
      return res.stdout.toString().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  Stream<ScanUpdate> scanStream({
    List<String> customProtectedPaths = const [],
    List<String> customCleanupPaths = const [],
  }) async* {
    final initialTargets = buildTargets(
      customCleanupPaths: customCleanupPaths,
    );
    final freeBytesFuture = getFreeSpaceBytes();
    final processSnapshot = await _fetchProcessSnapshot();
    final total = initialTargets.length;

    for (var i = 0; i < total; i++) {
      final target = initialTargets[i];
      final hint = target.processHint?.toLowerCase();
      final isRunning = hint != null &&
          hint.isNotEmpty &&
          processSnapshot.contains(hint);

      final scanned = await Isolate.run(() {
        if (isProtectedPath(
          target.fullPath,
          customProtectedPaths: customProtectedPaths,
        )) {
          return target.copyWith(
            exists: false,
            sizeBytes: 0,
            selected: false,
            isAppRunning: isRunning,
            topEntries: const [],
          );
        }
        final dir = Directory(target.fullPath);
        if (!dir.existsSync()) {
          return target.copyWith(
            exists: false,
            sizeBytes: 0,
            selected: false,
            isAppRunning: isRunning,
            topEntries: const [],
          );
        }
        final (totalSize, topEntries) = _scanDirectoryWithPreviewSync(dir);
        return target.copyWith(
          exists: true,
          sizeBytes: totalSize,
          selected: target.selected && totalSize > 0,
          isAppRunning: isRunning,
          topEntries: topEntries,
        );
      });

      yield ScanUpdate(
        target: scanned,
        completedCount: i + 1,
        totalCount: total,
        freeBytes: i == total - 1 ? await freeBytesFuture : null,
      );
    }
  }

  Future<CleanupReport> clean(
    List<CleanupTarget> selectedTargets, {
    bool moveToTrash = true,
    int? minFileAgeDays,
    List<String> customProtectedPaths = const [],
  }) async {
    final targetsSnapshot = List<CleanupTarget>.from(selectedTargets);
    final customSnapshot = List<String>.from(customProtectedPaths);

    final results = await Isolate.run(() {
      return targetsSnapshot
          .map(
            (target) => _cleanSingleTargetSync(
              target,
              moveToTrash: moveToTrash,
              minFileAgeDays: minFileAgeDays,
              customProtectedPaths: customSnapshot,
            ),
          )
          .toList();
    });

    final freeBytes = await getFreeSpaceBytes();
    return CleanupReport(
      freeBytesAfter: freeBytes,
      results: results,
      movedToTrash: minFileAgeDays == null ? moveToTrash : false,
    );
  }

  static CleanupItemResult _cleanSingleTargetSync(
    CleanupTarget target, {
    required bool moveToTrash,
    required int? minFileAgeDays,
    required List<String> customProtectedPaths,
  }) {
    if (isProtectedPath(
      target.fullPath,
      customProtectedPaths: customProtectedPaths,
    )) {
      return CleanupItemResult(
        target: target,
        deletedBytes: 0,
        succeeded: false,
        skipped: true,
        errorMessage: 'Blocked by protected-path safety guard.',
      );
    }

    final dir = Directory(target.fullPath);
    if (!dir.existsSync()) {
      return CleanupItemResult(
        target: target,
        deletedBytes: 0,
        succeeded: true,
        skipped: true,
      );
    }

    final sizeBefore = _directorySizeSync(dir);
    try {
      if (minFileAgeDays != null && minFileAgeDays > 0) {
        final cutoff = DateTime.now().subtract(Duration(days: minFileAgeDays));
        final freed = _deleteOlderFilesSync(dir, cutoff);
        return CleanupItemResult(
          target: target,
          deletedBytes: freed,
          succeeded: true,
          skipped: freed == 0,
        );
      }

      if (moveToTrash) {
        final ok = _moveDirectoryToTrashSync(target.fullPath);
        if (ok) {
          return CleanupItemResult(
            target: target,
            deletedBytes: sizeBefore,
            succeeded: true,
            movedToTrash: true,
          );
        }
        return CleanupItemResult(
          target: target,
          deletedBytes: 0,
          succeeded: false,
          errorMessage: 'Could not move to Trash/Recycle Bin (app may be open).',
        );
      }

      dir.deleteSync(recursive: true);
      return CleanupItemResult(
        target: target,
        deletedBytes: sizeBefore,
        succeeded: true,
      );
    } on FileSystemException catch (e) {
      final sizeAfter = dir.existsSync() ? _directorySizeSync(dir) : 0;
      final freed = sizeBefore > sizeAfter ? sizeBefore - sizeAfter : 0;
      return CleanupItemResult(
        target: target,
        deletedBytes: freed,
        succeeded: false,
        errorMessage: e.osError?.message ?? e.message,
      );
    } catch (e) {
      return CleanupItemResult(
        target: target,
        deletedBytes: 0,
        succeeded: false,
        errorMessage: e.toString(),
      );
    }
  }

  static int _deleteOlderFilesSync(Directory dir, DateTime cutoff) {
    var freed = 0;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            final modified = entity.lastModifiedSync();
            if (modified.isBefore(cutoff)) {
              final len = entity.lengthSync();
              entity.deleteSync();
              freed += len;
            }
          } catch (_) {
            // Skip locked or unreadable files.
          }
        }
      }
    } catch (_) {
      // Directory may be unreadable.
    }
    return freed;
  }

  static bool _moveDirectoryToTrashSync(String path) {
    if (Platform.isMacOS) {
      final escaped = path.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
      final res = Process.runSync('osascript', [
        '-e',
        'tell application "Finder" to delete POSIX file "$escaped"',
      ]);
      return res.exitCode == 0;
    }
    if (Platform.isWindows) {
      final escaped = path.replaceAll("'", "''");
      final res = Process.runSync('powershell', [
        '-NoProfile',
        '-Command',
        'Add-Type -AssemblyName Microsoft.VisualBasic; '
            "[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory('$escaped', 'OnlyErrorDialogs', 'SendToRecycleBin')",
      ]);
      return res.exitCode == 0;
    }
    return false;
  }

  static (int, List<SubfolderPreview>) _scanDirectoryWithPreviewSync(
    Directory dir,
  ) {
    var total = 0;
    final children = <SubfolderPreview>[];
    try {
      for (final entity in dir.listSync(recursive: false, followLinks: false)) {
        final name = entity.path
                .split(Platform.pathSeparator)
                .where((part) => part.isNotEmpty)
                .lastOrNull ??
            entity.path;

        var childSize = 0;
        if (entity is File) {
          try {
            childSize = entity.lengthSync();
          } catch (_) {}
        } else if (entity is Directory) {
          childSize = _directorySizeSync(entity);
        }

        total += childSize;
        if (childSize > 0) {
          children.add(
            SubfolderPreview(
              name: name,
              fullPath: entity.path,
              sizeBytes: childSize,
            ),
          );
        }
      }
    } catch (_) {
      // Directory may be unreadable due to OS permissions.
    }

    children.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
    return (total, children.take(5).toList());
  }

  static int _directorySizeSync(Directory dir) {
    var total = 0;
    try {
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } catch (_) {
            // File may be locked or removed while scanning.
          }
        }
      }
    } catch (_) {
      // Directory may be unreadable due to OS permissions.
    }
    return total;
  }

  Future<int> getFreeSpaceBytes() async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          '(Get-PSDrive -Name C).Free',
        ]);
        final text = result.stdout.toString().trim();
        return int.tryParse(text) ?? 0;
      }

      final result = await Process.run('df', ['-kP', '/']);
      final lines = result.stdout
          .toString()
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (lines.length < 2) return 0;

      // POSIX df -kP columns: Filesystem 1024-blocks Used Available Capacity Mounted
      final parts = lines[1].split(RegExp(r'\s+'));
      if (parts.length < 4) return 0;
      final availableKb = int.tryParse(parts[3]);
      return availableKb == null ? 0 : availableKb * 1024;
    } catch (_) {
      return 0;
    }
  }

  Future<bool> revealInFileManager(String path) async {
    try {
      final exists = FileSystemEntity.typeSync(path) !=
          FileSystemEntityType.notFound;
      if (!exists) return false;
      if (Platform.isMacOS) {
        final res = await Process.run('open', ['-R', path]);
        return res.exitCode == 0;
      }
      if (Platform.isWindows) {
        final res = await Process.run('explorer', ['/select,', path]);
        return res.exitCode == 0;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
