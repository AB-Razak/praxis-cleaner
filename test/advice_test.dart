import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:praxis_cleaner/insight/advice.dart';
import 'package:praxis_cleaner/insight/trash_guard.dart';

void main() {
  late Directory fixture;
  late String home;
  late String sdk;

  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('praxis-advice-');
    home = await fixture.resolveSymbolicLinks();
    sdk = '$home/Library/Android/sdk';
  });
  tearDown(() async => fixture.delete(recursive: true));

  Future<File> write(String path, String text) async {
    final file = await File(path).create(recursive: true);
    return file.writeAsString(text);
  }

  Advice inspect(Map<String, int> sizes) =>
      Advice.inspect(sizes, home, TrashGuard.cacheRelativePaths);

  Map<String, ActionKind> actions(Advice advice) => {
    for (final finding in advice.findings) finding.path: finding.kind,
  };

  test(
    'relative and absolute AVD references protect only matching images',
    () async {
      const phone = 'system-images/android-36/google_apis/arm64-v8a';
      const tablet = 'system-images/android-35/google_apis_playstore/x86_64';
      const other = 'system-images/android-36/google_apis/x86_64';
      final avds = '$home/.android/avd';
      await write('$avds/Phone.avd/config.ini', 'image.sysdir.1=$phone/\r\n');
      await write(
        '$avds/Tablet.avd/config.ini',
        'avd.ini.displayname=Tablet\nimage.sysdir.2 = $sdk/$tablet/\n',
      );
      await Directory('$avds/Broken.avd').create();
      final report = await Advice.analyze(
        {
          sdk: 1000,
          '$sdk/system-images': 950,
          '$sdk/$phone': 400,
          '$sdk/$phone/system.img': 384,
          '$sdk/$tablet': 350,
          '$sdk/$other': 200,
          '$sdk/$other/system.img': 195,
        },
        home,
        TrashGuard.cacheRelativePaths,
      );
      expect(actions(report), {
        '$sdk/$phone': ActionKind.keep,
        '$sdk/$tablet': ActionKind.keep,
        '$sdk/$other': ActionKind.review,
      });
      expect(report.notes.join(' '), contains('2 Android emulator'));
      expect(report.notes.join(' '), contains('1 could not be read'));
      expect(report.groups.single.bytes, 1000);
    },
  );

  test(
    'an unverified image stays review-only without usable AVD records',
    () async {
      const image = 'system-images/android-36/google_apis/arm64-v8a';
      final avds = '$home/.android/avd';
      final config = await write(
        '$home/other/device.ini',
        'image.sysdir.1=$image/',
      );
      await Directory('$avds/Link.avd').create(recursive: true);
      await Link('$avds/Link.avd/config.ini').create(config.path);
      await write('$avds/Empty.avd/config.ini', 'arbitrary=value');
      final report = inspect({'$sdk/$image': 500});
      expect(report.findings.single.kind, ActionKind.review);
      expect(report.notes.join(' '), contains('2 could not be read'));
    },
  );

  test(
    'requires a real Flutter manifest and ignores dependency builds',
    () async {
      const spec =
          'name: example\ndependencies:\n  flutter:\n    sdk: flutter # SDK\n';
      final project = '$home/StudioProjects/My App';
      final manifest = await write('$project/pubspec.yaml', spec);
      final ignored = [
        'Library/Example',
        '.pub-cache/hosted/packages/sample',
        '.gradle/sample',
        'project/.git/sample',
        'project/node_modules/sample',
      ];
      for (final path in ignored) {
        await write('$home/$path/pubspec.yaml', spec);
      }
      await write(
        '$home/Dart/pubspec.yaml',
        'name: dart_app\nenvironment:\n  sdk: ^3.1.0\n# sdk: flutter\n',
      );
      await Directory('$home/Linked').create();
      await Link('$home/Linked/pubspec.yaml').create(manifest.path);
      await write('$home/Oversized/pubspec.yaml', '$spec${'x' * 1048576}');
      final report = inspect({
        '$project/build': 500,
        '$project/build/app': 420,
        '$project/.dart_tool': 300,
        '$project/.dart_tool/flutter_build': 290,
        '$project/lib': 200,
        '$home/Dart/build': 30,
        '$home/Linked/build': 31,
        '$home/Unrelated/build': 32,
        '$home/Oversized/build': 33,
        for (final path in ignored) '$home/$path/build': 40,
      });
      expect(actions(report), {
        '$project/build': ActionKind.rebuild,
        '$project/.dart_tool/flutter_build': ActionKind.rebuild,
      });
      expect(report.findings.map((f) => f.bytes), [500, 290]);
      expect(await manifest.readAsString(), spec);
    },
  );

  test(
    'counts parents once and keeps separate siblings with shared prefixes',
    () {
      const gb = 1000000000;
      final report = inspect({
        home: 42 * gb,
        '$home/Library': 15 * gb,
        sdk: 8 * gb,
        '$sdk/platform-tools': gb,
        '$home/Library/Developer/Xcode': 7 * gb,
        '$home/Library/Developer/Xcode/DerivedData': 6 * gb,
        '/Applications': 9 * gb,
        '/Applications/Xcode.app': 5 * gb,
        '/Applications/Browser.app': 4 * gb,
        '/Applications/Browser.app/Contents/Helper.app': gb,
        '$home/.gradle': 4 * gb,
        '$home/.gradle/caches': 3 * gb,
        '$home/.gradle/caches/9.0': 2 * gb,
        '$home/.gradle-old': 2 * gb,
        '$home/.gradle-old/caches': gb,
        '$home/Downloads': 0,
      });
      final paths = report.groups.expand((g) => g.paths).toList();
      expect(
        paths,
        unorderedEquals([
          sdk,
          '$home/Library/Developer/Xcode',
          '/Applications/Xcode.app',
          '/Applications/Browser.app',
          '$home/.gradle',
          '$home/.gradle-old',
        ]),
      );
      expect(report.groups.map((g) => g.bytes), [
        12 * gb,
        8 * gb,
        4 * gb,
        4 * gb,
        2 * gb,
      ]);
      final rebuildable = report.findings.where(
        (f) => f.kind == ActionKind.rebuild,
      );
      expect(rebuildable.fold<int>(0, (sum, item) => sum + item.bytes), 9 * gb);
    },
  );

  test('SDK, personal and retained development data stay out of cleanup', () {
    final gradle = '$home/.gradle';
    final xcode = '$home/Library/Developer/Xcode';
    final docker = '$home/Library/Containers/com.docker.docker';
    final report = inspect({
      '$sdk/ndk/28.2': 100,
      '$sdk/ndk/28.2/toolchains': 90,
      '$sdk/ndk/29.0': 110,
      '$sdk/platform-tools': 50,
      '$gradle/caches': 450,
      '$gradle/wrapper/dists': 120,
      '$home/Library/Caches/BraveSoftware': 300,
      '$home/Library/Caches/Unknown': 1000,
      '$home/Library/Caches/Google': 0,
      '$home/Downloads': 600,
      '$xcode/Archives': 20,
      '$xcode/iOS DeviceSupport': 30,
      '$home/.android/avd': 130,
      docker: 400,
      '$docker/Data/vms/0/data/Docker.raw': 350,
    });
    expect(actions(report), {
      '$sdk/ndk/28.2': ActionKind.review,
      '$sdk/ndk/29.0': ActionKind.review,
      '$sdk/platform-tools': ActionKind.keep,
      '$gradle/caches': ActionKind.rebuild,
      '$gradle/wrapper/dists': ActionKind.review,
      '$home/Library/Caches/BraveSoftware': ActionKind.rebuild,
      '$home/Downloads': ActionKind.keep,
      '$xcode/Archives': ActionKind.keep,
      '$xcode/iOS DeviceSupport': ActionKind.review,
      '$home/.android/avd': ActionKind.review,
      docker: ActionKind.keep,
    });
    final target = report.findings.firstWhere(
      (f) => f.path == '$gradle/caches',
    );
    final protected = target.protect('Excluded by user');
    expect(protected.kind, ActionKind.keep);
    expect(protected.path, target.path);
    expect(protected.bytes, target.bytes);
    expect(protected.note, 'Excluded by user');
  });

  test(
    'invalid home never causes a scan and unrelated paths stay absolute',
    () {
      for (final invalid in ['', '/', 'relative']) {
        expect(() => Advice.inspect({}, invalid, {}), throwsArgumentError);
      }
      expect(shortPath(home, home), '~');
      expect(shortPath('$home/.gradle', home), '~/.gradle');
      expect(shortPath('${home}2/.gradle', home), '${home}2/.gradle');
    },
  );
}
