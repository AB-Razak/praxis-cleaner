import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:praxis_cleaner/windows_app.dart';
import 'package:praxis_cleaner/models/cleanup_target.dart';
import 'package:praxis_cleaner/services/safe_cleaner.dart';
import 'package:praxis_cleaner/services/storage_explorer.dart';
import 'package:praxis_cleaner/widgets/storage_breakdown_bar.dart';

void main() {
  group('formatBytes', () {
    test('formats zero, KB, MB, and GB values', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });
  });

  group('SafeCleaner.isProtectedPath', () {
    test('blocks protected dev and root paths', () {
      expect(SafeCleaner.isProtectedPath(''), isTrue);
      expect(SafeCleaner.isProtectedPath('/'), isTrue);
      expect(SafeCleaner.isProtectedPath('/Users/dev/.android/avd'), isTrue);
      expect(
        SafeCleaner.isProtectedPath('/Users/dev/Library/Android/sdk'),
        isTrue,
      );
      expect(SafeCleaner.isProtectedPath('/Users/dev/.gradle/caches'), isTrue);
      expect(SafeCleaner.isProtectedPath('/Users/dev/flutter/bin'), isTrue);
      expect(
        SafeCleaner.isProtectedPath('/Users/dev/Pythonprojects/praxis-cleaner'),
        isTrue,
      );
    });

    test('blocks custom protected paths', () {
      expect(
        SafeCleaner.isProtectedPath(
          '/Users/dev/Library/Caches/Homebrew',
          customProtectedPaths: ['Homebrew'],
        ),
        isTrue,
      );
    });

    test('allows known cache directories', () {
      expect(
        SafeCleaner.isProtectedPath(
          '/Users/dev/Library/Developer/Xcode/DerivedData',
        ),
        isFalse,
      );
      expect(
        SafeCleaner.isProtectedPath(
          '/Users/dev/Library/Caches/com.spotify.client',
        ),
        isFalse,
      );
    });
  });

  test('DiskSpaceInfo calculates usedFraction safely', () {
    const info = DiskSpaceInfo(
      totalBytes: 1000,
      usedBytes: 750,
      freeBytes: 250,
    );
    expect(info.usedFraction, closeTo(0.75, 0.001));

    const empty = DiskSpaceInfo(totalBytes: 0, usedBytes: 0, freeBytes: 0);
    expect(empty.usedFraction, 0);
  });

  test('AppSettingsState JSON round-trip preserves all fields', () {
    final original = AppSettingsState(
      customProtectedPaths: const ['client-repos'],
      customCleanupPaths: const ['/tmp/custom-cache'],
      lowSpaceThresholdGb: 30,
      history: [
        CleanupHistoryEntry(
          timestamp: DateTime.utc(2026, 12, 24, 18, 0),
          freedBytes: 1024 * 1024 * 250,
          itemCount: 3,
          movedToTrash: true,
        ),
      ],
    );

    final decoded = AppSettingsState.fromJson(original.toJson());
    expect(decoded.customProtectedPaths, ['client-repos']);
    expect(decoded.customCleanupPaths, ['/tmp/custom-cache']);
    expect(decoded.lowSpaceThresholdGb, 30);
    expect(decoded.history.length, 1);
    expect(decoded.totalHistoricalFreedBytes, 1024 * 1024 * 250);
    expect(decoded.lastCleanedAt, isNotNull);
  });

  test('buildHistoryCsv produces header and formatted row', () {
    final csv = SafeCleaner.buildHistoryCsv([
      CleanupHistoryEntry(
        timestamp: DateTime.utc(2026, 12, 24, 18, 0),
        freedBytes: 1024 * 1024,
        itemCount: 2,
        movedToTrash: true,
      ),
    ]);

    expect(csv, contains('Timestamp,Freed Bytes,Freed Formatted'));
    expect(csv, contains('1.0 MB'));
    expect(csv, contains('Moved to Trash'));
  });

  testWidgets('StorageBreakdownBar renders category totals', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StorageBreakdownBar(
            targets: [
              CleanupTarget(
                id: 'x',
                label: 'Xcode',
                description: '',
                fullPath: '/tmp/x',
                category: CleanupCategory.xcode,
                exists: true,
                sizeBytes: 1024 * 1024 * 1024,
              ),
              CleanupTarget(
                id: 'b',
                label: 'Chrome',
                description: '',
                fullPath: '/tmp/b',
                category: CleanupCategory.browser,
                exists: true,
                sizeBytes: 512 * 1024 * 1024,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Xcode 1.0 GB'), findsOneWidget);
    expect(find.text('Browsers 512.0 MB'), findsOneWidget);
  });

  testWidgets('PraxisApp renders Caches, Storage Explorer, and Android tabs', (
    WidgetTester tester,
  ) async {
    // Rendering this Windows screen must not run host disk commands.
    await tester.pumpWidget(const PraxisApp(autoScan: false));

    expect(find.text('Praxis Cleaner'), findsOneWidget);
    expect(find.text('PROTECTED MODE'), findsOneWidget);
    expect(find.text('Caches'), findsOneWidget);
    expect(find.text('Storage Explorer'), findsOneWidget);
    expect(find.text('Android (ADB)'), findsOneWidget);
    expect(find.text('All files'), findsOneWidget);
  });
}
