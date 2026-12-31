// Read-only diagnostics. Prints aggregates only, never personal paths.
import 'dart:io';

import 'package:praxis_cleaner/insight/advice.dart';
import 'package:praxis_cleaner/insight/disk_scan.dart';
import 'package:praxis_cleaner/insight/docker_audit.dart';

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS) throw UnsupportedError('macOS only');
  final home = Platform.environment['HOME']!;
  final watch = Stopwatch()..start();
  final report = await DiskScanner().scan(
    root: args.isEmpty ? '/System/Volumes/Data' : args.single,
  );
  final advice = await Advice.analyze(report.sizes, home, const {
    '.gradle/caches',
    'Library/Developer/Xcode/DerivedData',
  });
  final docker = await DockerAudit.scan();
  stdout.writeln(
    'Indexed ${report.sizes.length} entries in ${watch.elapsed.inSeconds}s. '
    '${report.skippedCount} warnings. Total ${bytesLabel(report.totalBytes)}, '
    'free ${bytesLabel(report.freeBytes)}, allocated in readable paths ${bytesLabel(report.scannedBytes)}.',
  );
  for (final g in advice.groups.take(10)) {
    stdout.writeln('${g.name} · ${bytesLabel(g.bytes)}');
  }
  stdout.writeln('${advice.notes} • ${docker.message}');
  stdout.writeln(
    '${advice.findings.where((i) => i.kind == ActionKind.rebuild).length} rebuildable items. '
    '${advice.findings.where((i) => i.kind == ActionKind.keep && i.path.contains('/system-images/')).length} emulator images in use. '
    '${report.largestFiles.length} largest files.',
  );
  if (args.isEmpty &&
      (!report.capacityKnown ||
          report.sizeOf(home) <= 0 ||
          report.children('/').isEmpty)) {
    throw StateError('Missing home, volume or root measurements.');
  }
}
