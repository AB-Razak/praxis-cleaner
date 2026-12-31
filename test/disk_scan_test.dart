import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:praxis_cleaner/insight/disk_scan.dart';

void main() {
  test('APFS uses the whole container and recognizes a full drive', () {
    const plist = '''
      <key>VolumeSize</key><integer>0</integer>
      <key>APFSContainerSize</key>
      <integer>494384795648</integer>
      <key>APFSContainerFree</key><integer>31000000000</integer>
      <key>FreeSpace</key><integer>0</integer>
    ''';
    final capacity = parseDiskCapacity(plist)!;
    expect(capacity.totalBytes, 494384795648);
    expect(capacity.freeBytes, 31000000000);
    expect(
      parseDiskCapacity(plist.replaceFirst('31000000000', '0'))!.freeBytes,
      0,
    );
    expect(
      parseDiskCapacity(plist.replaceFirst('494384795648', '200')),
      isNull,
    );
    expect(parseDiskCapacity('permission denied'), isNull);
  });

  test('df fallback does not confuse System volume usage with drive usage', () {
    const df =
        'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
        '/dev/disk3s1s1 482797652 13400000 30840000 31% /\n';
    final capacity = parseDfCapacity(df)!;
    expect(capacity.totalBytes - capacity.freeBytes, 451957652 * 1024);
    expect(parseDfCapacity(''), isNull);
    expect(parseDfCapacity('header\n/dev/foo 500 20 -1 50% /'), isNull);
  });

  test('keeps only actual Data prefix and ancestor boundaries', () {
    expect(displayDiskPath('/System/Volumes/Data'), '/');
    expect(displayDiskPath('/System/Volumes/Data/Users/foo'), '/Users/foo');
    expect(displayDiskPath('/System/Volumes/DataX'), '/System/Volumes/DataX');
    final report = DiskReport(
      totalBytes: 1000,
      freeBytes: 150,
      scannedBytes: 770,
      sizes: {'/': 770, '/Users': 500, '/Users/me': 500, '/opt': 270},
      directories: {'/', '/Users', '/Users/me', '/opt'},
      skippedCount: 100,
      skippedPaths: List.generate(100, (i) => '/Users/me/inaccessible-$i'),
    );
    expect(report.skippedPaths, hasLength(50));
    expect(report.usedBytes, 850);
    expect(report.incomplete('/Users/me'), isTrue);
    expect(report.incomplete('/Users/me/inaccessible-99/subfolder'), isTrue);
    expect(report.incomplete('/Users/me2'), isFalse);
    expect(report.sizeOf('/System/Volumes/Data/Users'), 500);
    expect(report.children('/').map((i) => i.path), ['/Users', '/opt']);
  });

  group('physical disk scan', () {
    late Directory scratch;
    setUp(() async {
      scratch = await Directory.systemTemp.createTemp('praxis-scan-test-');
    });
    tearDown(() async {
      await scratch.delete(recursive: true);
    });

    test('deep hidden folders, aliases, sparse files and progress', () async {
      final root = await Directory('${scratch.path}/fixture').create();
      final nested = await Directory(
        '${root.path}/My Project/a/b/c/d/e/f/g/h/.dart_tool/flutter_build',
      ).create(recursive: true);
      final file = await File('${nested.path}/size\tcheck.bin')
          .writeAsBytes(Uint8List(32768)..[7] = 42);
      final unicode = await File('${nested.path}/"音" 😊.txt')
          .writeAsString('a');
      final outside = await File('${scratch.path}/outside')
          .writeAsString('external');
      final alias = await Link('${root.path}/alias').create(outside.path);
      final loop = await Link('${root.path}/loop').create(root.path);
      final sparse = File('${root.path}/Docker.raw');
      final handle = await sparse.open(mode: FileMode.write);
      await handle.setPosition(100 * 1024 * 1024);
      await handle.writeByte(1);
      await handle.close();
      final events = <ScanProgress>[];
      final report = await DiskScanner(minimumBytes: 0)
          .scan(root: root.path, onProgress: events.add);
      expect(events.first.entries, 0);
      expect(events.last.entries, report.sizes.length);
      expect(report.sizes, contains(file.path));
      expect(report.sizes, contains(unicode.path));
      expect(report.sizeOf(sparse.path), lessThan(1024 * 1024));
      expect(report.largestFiles.map((i) => i.path), contains(file.path));
      expect(report.isDirectory(nested.path), isTrue);
      expect(report.sizes.containsKey(alias.path), isFalse);
      expect(report.sizes.containsKey(loop.path), isFalse);
      expect(report.sizes.containsKey(outside.path), isFalse);
      final du = await Process.run('/usr/bin/du', ['-sk', root.path]);
      final allocated =
          int.parse((du.stdout as String).split('\t').first) * 1024;
      expect(report.scannedBytes, allocated);
      expect(report.sizeOf(root.path), allocated);
    });

    test('an entire small subtree still has a measured total', () async {
      await File('${scratch.path}/small').writeAsString('a');
      final report = await DiskScanner().scan(root: scratch.path);
      expect(report.sizes.keys, [scratch.path]);
      expect(report.isDirectory(scratch.path), isTrue);
      expect(report.skippedCount, 0);
    });

    test('hard links do not double count their shared storage', () async {
      final first = await File('${scratch.path}/one.bin')
          .writeAsBytes(Uint8List(32768)..[1] = 99);
      final link = await Process.run('/bin/ln', [
        first.path,
        '${scratch.path}/two.bin',
      ]);
      expect(link.exitCode, 0, reason: link.stderr.toString());
      final report = await DiskScanner(minimumBytes: 0)
          .scan(root: scratch.path);
      expect(report.largestFiles, hasLength(1));
      expect(
        report.scannedBytes,
        lessThan(report.largestFiles.single.bytes * 2),
      );
    });

    test('threshold keeps parent totals and folders at any depth', () async {
      final folder = await Directory('${scratch.path}/a/.b/c/d/e/f/g/h/i/j/k')
          .create(recursive: true);
      final small = await File('${folder.path}/small').writeAsString('one');
      final big = await File('${folder.path}/large').writeAsBytes(
        Uint8List.fromList(List.generate(262144, (index) => index % 251)),
      );
      final report = await DiskScanner(minimumBytes: 32768)
          .scan(root: scratch.path);
      expect(report.sizeOf(big.path), greaterThan(0));
      expect(
        report.sizeOf(folder.path),
        greaterThanOrEqualTo(report.sizeOf(big.path)),
      );
      expect(report.sizes.containsKey(small.path), isFalse);
      expect(
        report.scannedBytes,
        greaterThanOrEqualTo(report.sizeOf(folder.path)),
      );
    });

    test(
      'cancellation gives no partial report and the engine can be reused',
      () async {
        final scanner = DiskScanner(minimumBytes: 0);
        await expectLater(
          scanner.scan(root: scratch.path, onProgress: (_) => scanner.cancel()),
          throwsA(isA<ScanCancelled>()),
        );
        final result = await scanner.scan(root: scratch.path);
        expect(result.isDirectory(scratch.path), isTrue);
        await expectLater(
          scanner.scan(root: '${scratch.path}/missing'),
          throwsA(isA<FileSystemException>()),
        );
      },
    );
  }, skip: !(Platform.isMacOS || Platform.isLinux));
}
