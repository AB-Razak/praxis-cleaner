import 'dart:io';
import 'dart:isolate';

import 'safe_cleaner.dart';

class StorageRoot {
  const StorageRoot({
    required this.label,
    required this.path,
  });

  final String label;
  final String path;
}

class StorageEntry {
  const StorageEntry({
    required this.name,
    required this.fullPath,
    required this.sizeBytes,
    required this.isDirectory,
    required this.isProtected,
    this.modifiedAt,
  });

  final String name;
  final String fullPath;
  final int sizeBytes;
  final bool isDirectory;
  final bool isProtected;
  final DateTime? modifiedAt;
}

class DiskSpaceInfo {
  const DiskSpaceInfo({
    required this.totalBytes,
    required this.usedBytes,
    required this.freeBytes,
  });

  final int totalBytes;
  final int usedBytes;
  final int freeBytes;

  double get usedFraction {
    if (totalBytes <= 0) return 0;
    return (usedBytes / totalBytes).clamp(0.0, 1.0);
  }
}

class StorageExplorerService {
  String get homePath {
    final env = Platform.environment;
    if (Platform.isWindows) {
      return env['USERPROFILE'] ?? 'C:\\';
    }
    return env['HOME'] ?? '/';
  }

  Future<List<StorageRoot>> listAvailableRoots() async {
    final roots = <StorageRoot>[
      StorageRoot(label: 'Home', path: homePath),
    ];

    if (Platform.isMacOS) {
      roots.add(const StorageRoot(label: 'Root (/)', path: '/'));
      if (Directory('/Applications').existsSync()) {
        roots.add(const StorageRoot(label: 'Applications', path: '/Applications'));
      }
      final downloads = '$homePath/Downloads';
      if (Directory(downloads).existsSync()) {
        roots.add(StorageRoot(label: 'Downloads', path: downloads));
      }
      return roots;
    }

    if (Platform.isWindows) {
      try {
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          'Get-PSDrive -PSProvider FileSystem | ForEach-Object { \$_.Root }',
        ]);
        final lines = res.stdout
            .toString()
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        for (final drive in lines) {
          roots.add(StorageRoot(label: 'Drive $drive', path: drive));
        }
      } catch (_) {
        roots.add(const StorageRoot(label: 'Drive C:\\', path: 'C:\\'));
      }
      return roots;
    }

    roots.add(const StorageRoot(label: 'Root (/)', path: '/'));
    return roots;
  }

  bool needsFullDiskAccessPrompt() {
    if (!Platform.isMacOS) return false;
    final probePaths = [
      '$homePath/Library/Mail',
      '$homePath/Library/Safari',
    ];
    for (final path in probePaths) {
      final dir = Directory(path);
      if (!dir.existsSync()) continue;
      try {
        dir.listSync(recursive: false);
      } on FileSystemException {
        return true;
      } catch (_) {
        return true;
      }
    }
    return false;
  }

  Future<bool> openFullDiskAccessSettings() async {
    if (!Platform.isMacOS) return false;
    try {
      final res = await Process.run('open', [
        'x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles',
      ]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<DiskSpaceInfo> getDiskSpace() async {
    try {
      if (Platform.isWindows) {
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          r'$d=Get-PSDrive -Name C; "$($d.Used),$($d.Free)"',
        ]);
        final parts = res.stdout.toString().trim().split(',');
        if (parts.length == 2) {
          final used = int.tryParse(parts[0].trim()) ?? 0;
          final free = int.tryParse(parts[1].trim()) ?? 0;
          return DiskSpaceInfo(
            totalBytes: used + free,
            usedBytes: used,
            freeBytes: free,
          );
        }
        return const DiskSpaceInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0);
      }

      final res = await Process.run('df', ['-kP', '/']);
      final lines = res.stdout
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.length < 2) {
        return const DiskSpaceInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0);
      }

      // POSIX df -kP columns: Filesystem 1024-blocks Used Available Capacity Mounted
      final parts = lines[1].split(RegExp(r'\s+'));
      if (parts.length < 4) {
        return const DiskSpaceInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0);
      }
      final totalKb = int.tryParse(parts[1]) ?? 0;
      final usedKb = int.tryParse(parts[2]) ?? 0;
      final freeKb = int.tryParse(parts[3]) ?? 0;
      return DiskSpaceInfo(
        totalBytes: totalKb * 1024,
        usedBytes: usedKb * 1024,
        freeBytes: freeKb * 1024,
      );
    } catch (_) {
      return const DiskSpaceInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0);
    }
  }

  Future<List<StorageEntry>> listDirectoryUsage(
    String dirPath, {
    List<String> customProtectedPaths = const [],
    int maxDepthForFolders = 4,
  }) async {
    final protectedCopy = List<String>.from(customProtectedPaths);
    final useDu = Platform.isMacOS || Platform.isLinux;

    return Isolate.run(() {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return const <StorageEntry>[];

      final entries = <StorageEntry>[];
      try {
        for (final entity in dir.listSync(
          recursive: false,
          followLinks: false,
        )) {
          final name = entity.path
                  .split(Platform.pathSeparator)
                  .where((p) => p.isNotEmpty)
                  .lastOrNull ??
              entity.path;

          if (entity is Link) continue;

          var size = 0;
          DateTime? modified;
          final isDir = entity is Directory;

          try {
            modified = entity.statSync().modified;
          } catch (_) {}

          if (entity is File) {
            try {
              size = entity.lengthSync();
            } catch (_) {}
          } else if (entity is Directory) {
            size = useDu
                ? (_duSizeBytesSync(entity.path) ??
                    _dirSizeBoundedSync(entity, maxDepth: maxDepthForFolders))
                : _dirSizeBoundedSync(entity, maxDepth: maxDepthForFolders);
          }

          entries.add(
            StorageEntry(
              name: name,
              fullPath: entity.path,
              sizeBytes: size,
              isDirectory: isDir,
              isProtected: SafeCleaner.isProtectedPath(
                entity.path,
                customProtectedPaths: protectedCopy,
              ),
              modifiedAt: modified,
            ),
          );
        }
      } catch (_) {
        // Unreadable directory.
      }

      entries.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      return entries;
    });
  }

  static int? _duSizeBytesSync(String path) {
    try {
      final res = Process.runSync('du', ['-sk', path]);
      final stdoutText = res.stdout.toString().trim();
      if (stdoutText.isEmpty) return null;
      final firstLine = stdoutText.split('\n').first.trim();
      final kbStr = firstLine.split(RegExp(r'\s+')).first;
      final kb = int.tryParse(kbStr);
      return kb == null ? null : kb * 1024;
    } catch (_) {
      return null;
    }
  }

  Future<List<StorageEntry>> findLargeFiles({
    required String rootPath,
    int minSizeBytes = 100 * 1024 * 1024,
    int maxResults = 60,
    List<String> customProtectedPaths = const [],
  }) async {
    final protectedCopy = List<String>.from(customProtectedPaths);
    return Isolate.run(() {
      final root = Directory(rootPath);
      if (!root.existsSync()) return const <StorageEntry>[];

      final found = <StorageEntry>[];
      _collectLargeFilesSync(
        root,
        minSizeBytes: minSizeBytes,
        customProtectedPaths: protectedCopy,
        out: found,
        maxDepth: 7,
      );

      found.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      return found.take(maxResults).toList();
    });
  }

  static void _collectLargeFilesSync(
    Directory dir, {
    required int minSizeBytes,
    required List<String> customProtectedPaths,
    required List<StorageEntry> out,
    required int maxDepth,
  }) {
    if (maxDepth < 0) return;
    try {
      for (final entity in dir.listSync(recursive: false, followLinks: false)) {
        if (entity is Link) continue;
        if (entity is File) {
          try {
            final len = entity.lengthSync();
            if (len >= minSizeBytes) {
              final name = entity.path
                      .split(Platform.pathSeparator)
                      .where((p) => p.isNotEmpty)
                      .lastOrNull ??
                  entity.path;
              DateTime? modified;
              try {
                modified = entity.lastModifiedSync();
              } catch (_) {}
              out.add(
                StorageEntry(
                  name: name,
                  fullPath: entity.path,
                  sizeBytes: len,
                  isDirectory: false,
                  isProtected: SafeCleaner.isProtectedPath(
                    entity.path,
                    customProtectedPaths: customProtectedPaths,
                  ),
                  modifiedAt: modified,
                ),
              );
            }
          } catch (_) {}
        } else if (entity is Directory) {
          _collectLargeFilesSync(
            entity,
            minSizeBytes: minSizeBytes,
            customProtectedPaths: customProtectedPaths,
            out: out,
            maxDepth: maxDepth - 1,
          );
        }
      }
    } catch (_) {
      // Skip protected/unreadable OS directories.
    }
  }

  static int _dirSizeBoundedSync(Directory dir, {required int maxDepth}) {
    var total = 0;
    try {
      for (final entity in dir.listSync(recursive: false, followLinks: false)) {
        if (entity is Link) continue;
        if (entity is File) {
          try {
            total += entity.lengthSync();
          } catch (_) {}
        } else if (entity is Directory && maxDepth > 0) {
          total += _dirSizeBoundedSync(entity, maxDepth: maxDepth - 1);
        }
      }
    } catch (_) {}
    return total;
  }

  Future<bool> moveToTrash(String path) async {
    try {
      if (Platform.isMacOS) {
        final escaped = path.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
        final res = await Process.run('osascript', [
          '-e',
          'tell application "Finder" to delete POSIX file "$escaped"',
        ]);
        return res.exitCode == 0;
      }
      if (Platform.isWindows) {
        final escaped = path.replaceAll("'", "''");
        final type = FileSystemEntity.typeSync(path);
        final cmd = type == FileSystemEntityType.directory
            ? "[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory('$escaped', 'OnlyErrorDialogs', 'SendToRecycleBin')"
            : "[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile('$escaped', 'OnlyErrorDialogs', 'SendToRecycleBin')";
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          'Add-Type -AssemblyName Microsoft.VisualBasic; $cmd',
        ]);
        return res.exitCode == 0;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> revealInFileManager(String path) async {
    try {
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        return false;
      }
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
