import 'dart:io';
import 'dart:isolate';

/// Advice describes observed data. Only generated items are ever passed to the
/// independent native cleanup guard. "Review" is never added to a savings total.
enum ActionKind { rebuild, review, keep }

class Finding {
  const Finding(this.path, this.bytes, this.title, this.note, this.kind);
  final String path;
  final int bytes;
  final String title, note;
  final ActionKind kind;

  Finding protect(String reason) =>
      Finding(path, bytes, title, reason, ActionKind.keep);
}

class SpaceGroup {
  const SpaceGroup(this.name, this.bytes, this.paths);
  final String name;
  final int bytes;
  final List<String> paths;
}

String shortPath(String path, String home) => path == home
    ? '~'
    : path.startsWith('$home/')
    ? '~${path.substring(home.length)}'
    : path;

String bytesLabel(int n) {
  if (n < 1000) return '$n B';
  final (unit, scale) = n >= 1000000000000
      ? ('TB', 1000000000000)
      : n >= 1000000000
      ? ('GB', 1000000000)
      : n >= 1000000
      ? ('MB', 1000000)
      : ('KB', 1000);
  return '${(n / scale).toStringAsFixed(1)} $unit';
}

class Advice {
  const Advice(this.groups, this.findings, this.notes);
  final List<SpaceGroup> groups;
  final List<Finding> findings;
  final List<String> notes;

  static Future<Advice> analyze(
    Map<String, int> sizes,
    String home,
    Set<String> allowedCaches,
  ) => Isolate.run(() => inspect(sizes, home, allowedCaches));

  static Advice inspect(
    Map<String, int> sizes,
    String home,
    Set<String> allowedCaches,
  ) {
    if (home.isEmpty || home == '/' || !home.startsWith('/')) {
      throw ArgumentError('Cannot identify the signed-in user’s home folder.');
    }
    final findings = <Finding>[];
    final notes = <String>[];
    final groups = <SpaceGroup>[];
    final claimed = <String>{};
    int size(String path) => sizes[path] ?? 0;
    bool overlaps(String a, String b) =>
        a == b || a.startsWith('$b/') || b.startsWith('$a/');
    void group(String title, List<String> locations) {
      final paths = <String>[];
      for (final path in locations) {
        if (size(path) <= 0 || claimed.any((p) => overlaps(p, path))) continue;
        paths.add(path);
        claimed.add(path);
      }
      if (paths.isNotEmpty) {
        groups.add(
          SpaceGroup(
            title,
            paths.fold<int>(0, (sum, p) => sum + size(p)),
            paths,
          ),
        );
      }
    }

    void add(String path, String title, String note, ActionKind kind) {
      if (size(path) <= 0 || findings.any((i) => overlaps(i.path, path))) {
        return;
      }
      findings.add(Finding(path, size(path), title, note, kind));
    }

    final sdk = '$home/Library/Android/sdk';
    const runtime =
        '/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime';
    const simulators = '/Library/Developer/CoreSimulator';
    const dockerDir = 'Library/Containers/com.docker.docker';
    final docker = '$home/$dockerDir';
    group('Android SDK', [sdk]);
    group('Xcode & simulators', [
      '/Applications/Xcode.app',
      '$home/Library/Developer/Xcode',
      '$home/Library/Developer/CoreSimulator',
      runtime,
      simulators,
    ]);
    group('Gradle', ['$home/.gradle']);
    group('Docker data', [docker]);
    group('App support', ['$home/Library/Application Support']);
    group('App caches', ['$home/Library/Caches']);
    group('Dart analysis', ['$home/.dartServer']);
    group('Android devices', ['$home/.android/avd']);
    group('Studio projects', ['$home/StudioProjects']);
    group('Documents', ['$home/Documents']);
    group('Downloads', ['$home/Downloads']);
    group('Photos & pictures', ['$home/Pictures']);
    group('Movies', ['$home/Movies']);
    group('Homebrew', ['/opt/homebrew']);
    group(
      'Other installed apps',
      sizes.keys
          .where(
            (p) =>
                p.startsWith('/Applications/') &&
                p.endsWith('.app') &&
                p.substring('/Applications/'.length).split('/').length == 1,
          )
          .toList(),
    );
    for (final p in sizes.keys.where(
      (p) =>
          p.startsWith('$home/') &&
          !p.substring(home.length + 1).contains('/') &&
          size(p) >= 1000000000,
    )) {
      group(p.split('/').last, [p]);
    }
    for (final p in allowedCaches) {
      final name = p.split('/').last;
      final (title, note) = switch (p) {
        'Library/Developer/Xcode/DerivedData' => (
          'Xcode build data',
          'Xcode recreates build products and indexes. Quit Xcode first. The next build may take longer.',
        ),
        '.gradle/caches' => (
          'Gradle caches',
          'Downloaded dependencies and build outputs. Finish builds and quit Android Studio first. Keep these if you need offline builds or unavailable dependencies.',
        ),
        '.dartServer/.analysis-driver' => (
          'Dart analysis cache',
          'The Dart analyzer can rebuild its index. Close your editor first.',
        ),
        _ => (
          '${_cacheNames[name] ?? name} cache',
          'Quit the app first. These cached files can usually be rebuilt or downloaded again. Keep them if you rely on offline access.',
        ),
      };
      add('$home/$p', title, note, ActionKind.rebuild);
    }
    final avdRefs = _emulatorImages(home, notes);
    for (final p in sizes.keys) {
      if (p.startsWith('$sdk/system-images/')) {
        final relative = p.substring(sdk.length + 1);
        final parts = relative.split('/');
        if (parts.length != 4) continue;
        final inUse = avdRefs.contains(relative);
        add(
          p,
          '${parts[1]} · ${parts[2]} · ${parts[3]}',
          inUse
              ? 'A configured Android emulator uses this image. Keep it while you use that device.'
              : 'No match in the emulator configurations I could read. Verify all virtual devices and test requirements in Android Studio before uninstalling through SDK Manager.',
          inUse ? ActionKind.keep : ActionKind.review,
        );
      } else if (p.startsWith('$sdk/ndk/') &&
          !p.substring(sdk.length + 5).contains('/')) {
        add(
          p,
          'Android NDK ${p.split('/').last}',
          'Projects can require this exact version. Check ndkVersion in your builds before removing it in SDK Manager.',
          ActionKind.review,
        );
      } else if (p.startsWith('$home/') &&
          (p.endsWith('/.dart_tool/flutter_build') || p.endsWith('/build'))) {
        final project = p.substring(
          0,
          p.length -
              (p.endsWith('/build') ? '/build' : '/.dart_tool/flutter_build')
                  .length,
        );
        if (project.contains('/Library/') ||
            project.contains('/.pub-cache/') ||
            project.contains('/.gradle/') ||
            project.contains('/.git/') ||
            project.contains('/node_modules/') ||
            !_flutter(project)) {
          continue;
        }
        add(
          p,
          '${project.split('/').last} · ${p.endsWith('/build') ? 'Flutter builds' : 'Flutter intermediates'}',
          'Generated Flutter output. Save any release packages you need first. Cleanup verifies Git exclusions and leaves source and configuration in place.',
          ActionKind.rebuild,
        );
      }
    }
    add(
      '$sdk/platform-tools',
      'Android platform tools',
      'ADB and other device tools live here. Keep them installed.',
      ActionKind.keep,
    );
    add(
      '$home/.gradle/wrapper/dists',
      'Gradle distributions',
      'Projects pin different Gradle versions. Keep the versions required for your builds.',
      ActionKind.review,
    );
    add(
      runtime,
      'iOS simulator runtimes',
      'Check which iOS versions you still test. Remove unused runtimes in Xcode Settings › Components. Never remove these system files manually.',
      ActionKind.review,
    );
    add(
      '$simulators/Caches',
      'Shared simulator caches',
      'Managed by macOS and Xcode. Review installed components in Xcode instead of deleting shared system files.',
      ActionKind.review,
    );
    add(
      '$home/Library/Developer/Xcode/iOS DeviceSupport',
      'iOS device support',
      'Older debugging symbols can be large. Keep support for devices you still debug.',
      ActionKind.review,
    );
    add(
      '$home/Library/Developer/Xcode/Archives',
      'Xcode archives',
      'May include release builds and symbols needed for crash reports. Review in Xcode Organizer.',
      ActionKind.keep,
    );
    add(
      '$home/Library/Developer/CoreSimulator/Devices',
      'Simulator devices',
      'Can contain local app data. Manage devices in Xcode after preserving any test data.',
      ActionKind.review,
    );
    add(
      docker,
      'Docker virtual disk and data',
      'Can contain databases and local images. Use the Docker report to check usage. Never delete Docker.raw directly.',
      ActionKind.keep,
    );
    add(
      '$home/.android/avd',
      'Android virtual devices',
      'Device images can contain your test data. Review unused devices in Android Studio Device Manager.',
      ActionKind.review,
    );
    add(
      '$home/Downloads',
      'Downloads',
      'Personal files and installers. Review in Finder and keep anything you still need.',
      ActionKind.keep,
    );
    groups.sort((a, b) => b.bytes.compareTo(a.bytes));
    findings.sort((a, b) => b.bytes.compareTo(a.bytes));
    return Advice(groups, findings, notes);
  }

  static const _cacheNames = {
    'com.operasoftware.OperaGX': 'Opera GX',
    'BraveSoftware': 'Brave',
    'com.spotify.client': 'Spotify',
    'com.openai.codex': 'Codex',
    'com.microsoft.VSCode.ShipIt': 'VS Code updater',
    'ms-playwright': 'Playwright browsers',
  };

  static bool _flutter(String project) {
    try {
      final spec = File('$project/pubspec.yaml');
      if (FileSystemEntity.typeSync(spec.path, followLinks: false) !=
              FileSystemEntityType.file ||
          spec.lengthSync() > 1024 * 1024) {
        return false;
      }
      return RegExp(
        r'^\s*sdk:\s*flutter\s*(?:#.*)?$',
        multiLine: true,
      ).hasMatch(spec.readAsStringSync());
    } catch (_) {
      return false;
    }
  }

  static Set<String> _emulatorImages(String home, List<String> notes) {
    final used = <String>{};
    final roots = <String>{'$home/.android/avd'};
    if (home == Platform.environment['HOME']) {
      final custom = Platform.environment['ANDROID_AVD_HOME'];
      if (custom != null && custom.startsWith('$home/')) roots.add(custom);
    }
    var checked = 0;
    var failed = 0;
    for (final path in roots) {
      try {
        final dir = Directory(path);
        if (!dir.existsSync()) continue;
        for (final avd
            in dir.listSync(followLinks: false).whereType<Directory>()) {
          if (!avd.path.endsWith('.avd')) continue;
          try {
            final config = File('${avd.path}/config.ini');
            if (FileSystemEntity.typeSync(config.path, followLinks: false) !=
                    FileSystemEntityType.file ||
                config.lengthSync() > 1024 * 1024) {
              failed++;
              continue;
            }
            final refs = RegExp(
              r'^\s*image\.sysdir\.\d+\s*=\s*(?:[^\r\n]*?/)?(system-images/[^\r\n]+)',
              multiLine: true,
            ).allMatches(config.readAsStringSync()).toList();
            if (refs.isEmpty) {
              failed++;
              continue;
            }
            for (final match in refs) {
              used.add(match[1]!.trim().replaceAll(RegExp(r'/+$'), ''));
            }
            checked++;
          } catch (_) {
            failed++;
          }
        }
      } catch (_) {
        failed++;
      }
    }
    notes.add(
      'Checked $checked Android emulator configuration(s). ${failed > 0 ? '$failed could not be read. ' : ''}Custom device locations and CI builds may use additional images.',
    );
    return used;
  }
}
