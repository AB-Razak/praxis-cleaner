import 'dart:io';

class AdbDevice {
  const AdbDevice({
    required this.serial,
    required this.model,
    required this.totalBytes,
    required this.freeBytes,
  });

  final String serial;
  final String model;
  final int totalBytes;
  final int freeBytes;
}

class AdbApkFile {
  const AdbApkFile({
    required this.remotePath,
    required this.name,
    required this.sizeBytes,
    this.selected = false,
  });

  final String remotePath;
  final String name;
  final int sizeBytes;
  final bool selected;

  AdbApkFile copyWith({bool? selected}) {
    return AdbApkFile(
      remotePath: remotePath,
      name: name,
      sizeBytes: sizeBytes,
      selected: selected ?? this.selected,
    );
  }
}

class AndroidAdbCleaner {
  String? _cachedAdbPath;

  String? findAdbPath() {
    if (_cachedAdbPath != null) return _cachedAdbPath;

    final candidates = <String>[if (!Platform.isMacOS) 'adb'];
    final env = Platform.environment;

    if (Platform.isMacOS) {
      final home = env['HOME'] ?? '';
      if (home.isNotEmpty) {
        candidates.add('$home/Library/Android/sdk/platform-tools/adb');
      }
      candidates.add('/opt/homebrew/bin/adb');
      candidates.add('/usr/local/bin/adb');
    } else if (Platform.isWindows) {
      final localAppData = env['LOCALAPPDATA'] ?? '';
      if (localAppData.isNotEmpty) {
        candidates.add('$localAppData\\Android\\Sdk\\platform-tools\\adb.exe');
      }
    }

    for (final candidate in candidates) {
      try {
        final res = Process.runSync(candidate, ['version']);
        if (res.exitCode == 0) {
          _cachedAdbPath = candidate;
          return candidate;
        }
      } catch (_) {
        // Try next candidate.
      }
    }
    return null;
  }

  Future<(bool adbFound, List<AdbDevice> devices)> listDevices() async {
    final adb = findAdbPath();
    if (adb == null) return (false, const <AdbDevice>[]);

    try {
      final res = await Process.run(adb, ['devices', '-l']);
      if (res.exitCode != 0) return (true, const <AdbDevice>[]);

      final lines = res.stdout
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('List of devices'))
          .toList();

      final devices = <AdbDevice>[];
      for (final line in lines) {
        final parts = line.split(RegExp(r'\s+'));
        if (parts.length < 2 || parts[1] != 'device') continue;
        final serial = parts[0];
        final modelPart = parts.firstWhere(
          (p) => p.startsWith('model:'),
          orElse: () => 'model:Android Device',
        );
        final model = modelPart.substring('model:'.length).replaceAll('_', ' ');
        final (totalBytes, freeBytes) = await _readStorageBytes(adb, serial);
        devices.add(
          AdbDevice(
            serial: serial,
            model: model,
            totalBytes: totalBytes,
            freeBytes: freeBytes,
          ),
        );
      }
      return (true, devices);
    } catch (_) {
      return (true, const <AdbDevice>[]);
    }
  }

  Future<(int totalBytes, int freeBytes)> _readStorageBytes(
    String adb,
    String serial,
  ) async {
    try {
      final res = await Process.run(adb, [
        '-s',
        serial,
        'shell',
        'df',
        '-k',
        '/data',
      ]);
      final lines = res.stdout
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.length < 2) return (0, 0);

      final parts = lines[1].split(RegExp(r'\s+'));
      if (parts.length < 4) return (0, 0);
      final totalKb = int.tryParse(parts[1]) ?? 0;
      final freeKb = int.tryParse(parts[3]) ?? 0;
      return (totalKb * 1024, freeKb * 1024);
    } catch (_) {
      return (0, 0);
    }
  }

  Future<List<AdbApkFile>> listDownloadApks(String serial) async {
    final adb = findAdbPath();
    if (adb == null) return const [];

    try {
      final res = await Process.run(adb, [
        '-s',
        serial,
        'shell',
        'find',
        '/sdcard/Download',
        '-maxdepth',
        '2',
        '-type',
        'f',
        '-name',
        '*.apk',
      ]);
      if (res.exitCode != 0) return const [];

      final paths = res.stdout.toString().split('\n').where(_validApk).toList();

      final apks = <AdbApkFile>[];
      for (final remotePath in paths) {
        final sizeRes = await Process.run(adb, [
          '-s',
          serial,
          'shell',
          'stat',
          '-c',
          '%s',
          "'$remotePath'",
        ]);
        final sizeBytes = int.tryParse(sizeRes.stdout.toString().trim()) ?? 0;
        final name = remotePath.split('/').last;
        apks.add(
          AdbApkFile(remotePath: remotePath, name: name, sizeBytes: sizeBytes),
        );
      }
      apks.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      return apks;
    } catch (_) {
      return const [];
    }
  }

  Future<(bool ok, String message)> trimAppCaches(String serial) async {
    final adb = findAdbPath();
    if (adb == null) return (false, 'ADB not found on this machine.');

    try {
      final res = await Process.run(adb, [
        '-s',
        serial,
        'shell',
        'pm',
        'trim-caches',
        '999999999999',
      ]);
      if (res.exitCode == 0) {
        return (true, 'Requested Android to trim safe app caches.');
      }
      return (
        false,
        res.stderr.toString().trim().isNotEmpty
            ? res.stderr.toString().trim()
            : 'Device refused cache trim command.',
      );
    } catch (e) {
      return (false, e.toString());
    }
  }

  Future<(int removedCount, int failedCount)> deleteApks(
    String serial,
    List<AdbApkFile> apks,
  ) async {
    final adb = findAdbPath();
    if (adb == null) return (0, apks.length);

    var removed = 0;
    var failed = 0;
    for (final apk in apks) {
      if (!_validApk(apk.remotePath)) {
        failed++;
        continue;
      }
      try {
        final res = await Process.run(adb, [
          '-s',
          serial,
          'shell',
          'rm',
          '-f',
          "'${apk.remotePath}'",
        ]);
        if (res.exitCode == 0) {
          removed++;
        } else {
          failed++;
        }
      } catch (_) {
        failed++;
      }
    }
    return (removed, failed);
  }

  static bool _validApk(String path) =>
      RegExp(r'^/sdcard/Download/(?:[a-zA-Z0-9_ -]+/)?[a-zA-Z0-9_.() -]+\.apk$')
          .hasMatch(path);
}
