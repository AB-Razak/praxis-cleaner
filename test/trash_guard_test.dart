import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:praxis_cleaner/insight/trash_guard.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const home = '/Users/tester';
  final guard = TrashGuard(home: home);

  test('only exact allowlisted paths and possible Flutter outputs pass', () {
    for (final path in TrashGuard.cacheRelativePaths) {
      expect(guard.supports('$home/$path'), isTrue, reason: path);
      expect(guard.supports('$home/$path/child'), isFalse);
    }
    expect(guard.supports('$home/StudioProjects/Shop/build'), isTrue);
    expect(
      guard.supports('$home/StudioProjects/Shop/.dart_tool/flutter_build'),
      isTrue,
    );
    for (final path in [
      '/',
      home,
      '/Users/tester2/.gradle/caches',
      '$home/.gradle',
      '$home/.gradle/caches/..',
      '$home/.gradle//caches',
      '$home/.gradle/caches/',
      '$home/./.gradle/caches',
      '$home/Library',
      '$home/Library/Caches',
      '$home/Library/Caches/Other',
      '$home/Library/Android/sdk/system-images',
      '$home/Library/Containers/com.docker.docker',
      '$home/.android/avd',
      '$home/Documents',
      '$home/build',
      '$home/.Trash/deleted-project/build',
      '$home/Library/Something/build',
      '$home/Projects/../Other/build',
      '$home/SDK/test/build',
      '$home/Projects/demo/lib',
      '$home/Projects/demo/.dart_tool',
      '$home/Projects/demo\n/build',
      '$home/.gradle/caches\u0000',
    ]) {
      expect(guard.supports(path), isFalse, reason: path);
    }
  });

  test('a custom protection covers itself, its ancestors and descendants', () {
    for (final entry in [
      '$home/.gradle/caches',
      '$home/.gradle/CACHES',
      '~/.gradle',
      '.gradle/caches/keep-me',
      '$home/.gradle/caches/',
      '/',
      '~',
      '$home/../tester/.gradle',
    ]) {
      final custom = TrashGuard(home: home, protectedPaths: [entry]);
      expect(custom.supports('$home/.gradle/caches'), isFalse, reason: entry);
    }
    final similar = TrashGuard(home: home, protectedPaths: ['.gradle/caches2']);
    expect(similar.supports('$home/.gradle/caches'), isTrue);
  });

  test(
    'unknown targets and empty estimates fail without touching the disk',
    () async {
      expect(
        await guard.check('$home/Documents', expectedBytes: 1024),
        isNotNull,
      );
      expect(
        await guard.check('$home/.gradle/caches', expectedBytes: 0),
        isNotNull,
      );
    },
  );

  group('filesystem preflight', () {
    late Directory fixture;
    late TrashGuard subject;
    late String root;
    late List<MethodCall> calls;
    const channel = MethodChannel('com.fasylghana.praxis/trash');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() async {
      fixture = await Directory.systemTemp.createTemp('praxis-trash-test-');
      root = await fixture.resolveSymbolicLinks();
      subject = TrashGuard(
        home: root,
        protectedPaths: const ['~/Documents'],
        scannedAt: DateTime.fromMillisecondsSinceEpoch(1234),
      );
      calls = [];
      // The fixture intercepts all calls. No native Trash call is executed.
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
    });

    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await fixture.delete(recursive: true);
    });

    test(
      'a file or a link in the path is never passed to native code',
      () async {
        final other = await Directory('$root/other').create();
        await Directory('$root/other/caches').create();
        await Link('$root/.gradle').create(other.path);
        await Directory('$root/.dartServer').create();
        await Link('$root/.dartServer/.analysis-driver').create(other.path);
        await File('$root/Library/Caches/pip').create(recursive: true);
        for (final target in [
          '.gradle/caches',
          '.dartServer/.analysis-driver',
          'Library/Caches/pip',
          'Library/Caches/Google',
        ]) {
          expect(
            await subject.check('$root/$target', expectedBytes: 1024),
            isNotNull,
          );
        }
        expect(calls, isEmpty);
      },
    );

    test('a folder called build is insufficient evidence of Flutter', () async {
      final path = '$root/Example/build';
      await Directory(path).create(recursive: true);
      expect(await subject.check(path, expectedBytes: 4096), isNotNull);
      final manifest = File('$root/Example/pubspec.yaml');
      await manifest.writeAsString('name: demo\nenvironment:\n  sdk: ^3.0.0\n');
      expect(await subject.check(path, expectedBytes: 4096), isNotNull);
      expect(calls, isEmpty);
      await manifest.writeAsString(
        'dependencies:\n  flutter:\n    sdk: flutter\n',
      );
      expect(await subject.check(path, expectedBytes: 4096), isNull);
      expect(calls.single.method, 'check');
      expect(calls.single.arguments, {
        'path': path,
        'expectedBytes': 4096,
        'scannedAt': 1234,
        'protectedPaths': ['$root/Documents'],
      });
    });

    test('a successful preflight never bypasses fresh validation', () async {
      final path = '$root/.gradle/caches';
      await Directory(path).create(recursive: true);
      expect(await subject.check(path, expectedBytes: 8192), isNull);
      await Directory(path).rename('$root/moved');
      await Link(path).create('$root/moved');
      expect(await subject.moveToTrash(path, expectedBytes: 8192), isNotNull);
      expect(calls.map((call) => call.method), ['check']);
      expect(await Directory('$root/moved').exists(), isTrue);
    });

    test('a refused native check is reported with no fallback', () async {
      final path = '$root/Library/Caches/pip';
      await Directory(path).create(recursive: true);
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        throw PlatformException(code: 'protected', message: 'Size changed');
      });
      expect(
        await subject.moveToTrash(path, expectedBytes: 1024),
        'Size changed',
      );
      expect(calls.single.method, 'moveToTrash');
      expect(await Directory(path).exists(), isTrue);
    });
  }, skip: !Platform.isMacOS);
}
