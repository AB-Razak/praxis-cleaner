import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:praxis_cleaner/insight/advice.dart';
import 'package:praxis_cleaner/insight/disk_scan.dart';
import 'package:praxis_cleaner/insight/docker_audit.dart';
import 'package:praxis_cleaner/insight/session.dart';
import 'package:praxis_cleaner/main.dart';

const cache = '/Users/test/.gradle/caches';
const file = '/Users/test/item.bin';
ScanSession sample({bool incomplete = false}) {
  final s = ScanSession(home: '/Users/test', demo: true);
  final sizes = {
    '/': 100000000,
    '/Users': 100000000,
    '/Users/test': 100000000,
    '/Users/test/.gradle': 99000000,
    cache: 90000000,
    file: 1000000,
  };
  s.report = DiskReport(
    totalBytes: 500000000,
    freeBytes: 100000000,
    scannedBytes: 100000000,
    sizes: sizes,
    directories: sizes.keys.where((p) => p != file).toSet(),
    skippedCount: 1,
    skippedPaths: [incomplete ? '$cache/busy' : '/private/denied'],
    minimumBytes: 8388608,
  );
  s.total = 500000000;
  s.free = 100000000;
  s.completed = DateTime(2026, 12, 1);
  s.advice = const Advice(
    [
      SpaceGroup('Gradle', 99000000, ['/Users/test/.gradle']),
    ],
    [
      Finding(
        cache,
        90000000,
        'Gradle caches',
        'Regenerates after builds.',
        ActionKind.rebuild,
      ),
      Finding(
        '/sdk',
        10000000,
        'Test SDK',
        'Check references.',
        ActionKind.review,
      ),
      Finding(
        '/docs',
        10000000,
        'Documents',
        'Personal data.',
        ActionKind.keep,
      ),
    ],
    ['Device configurations checked.'],
  );
  s.docker = const DockerAudit(message: 'Local engine offline');
  return s;
}

void main() {
  test('Partial and protected locations cannot enter the selection', () async {
    final partial = sample(incomplete: true);
    expect(partial.findings.first.kind, ActionKind.keep);
    final s = sample();
    s.choose(s.findings.first, true);
    expect(s.chosen.length, 1);
    await s.toggleProtection('$cache/nested');
    expect(s.chosen, isEmpty);
    expect(s.findings.first.kind, ActionKind.keep);
    s.choose(s.findings.first, true);
    expect(s.selected, isEmpty);
  });
  testWidgets('Scan starts only on request', (t) async {
    await t.pumpWidget(PraxisApp(session: ScanSession(demo: true)));
    await t.pumpAndSettle();
    expect(find.text('Scan my Mac'), findsOneWidget);
    expect(find.text('Move to Trash'), findsNothing);
  });
  for (final width in [820.0, 1150.0]) {
    testWidgets('Review, skip, browse and inspect at width $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 600);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = sample();
      await t.pumpWidget(PraxisApp(session: s));
      await t.pumpAndSettle();
      expect(find.text('90.0 MB'), findsOneWidget);
      await t.tap(find.text('Review recommendations'));
      await t.pumpAndSettle();
      expect(s.chosen, isEmpty);
      await t.tap(find.byType(Checkbox).first);
      await t.pumpAndSettle();
      expect(s.chosen.length, 1);
      await t.tap(find.text('Review selection'));
      await t.pumpAndSettle();
      expect(find.text('No items passed verification'), findsOneWidget);
      expect(find.text('Move to Trash'), findsNothing);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Review manually'));
      await t.pumpAndSettle();
      expect(find.text('Test SDK'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      await t.tap(find.byIcon(Icons.folder_open_rounded).first);
      await t.pumpAndSettle();
      expect(find.text('Largest files'), findsOneWidget);
      await t.tap(find.text('Largest files'));
      await t.pumpAndSettle();
      expect(find.textContaining('item.bin'), findsWidgets);
      await t.tap(find.byIcon(Icons.layers_outlined).first);
      await t.pumpAndSettle();
      expect(find.text('Local engine offline'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
