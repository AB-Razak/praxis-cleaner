import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'advice.dart';
import 'disk_scan.dart';
import 'docker_audit.dart';
import 'trash_guard.dart';

/// The report and filenames live only in memory. Persist protection rules and a
/// short list of timestamps/counts, never the names of scanned or trashed files.
class ScanSession extends ChangeNotifier {
  ScanSession({String? home, DiskScanner? scanner, this.demo = false})
    : home = home ?? Platform.environment['HOME'] ?? '',
      scanner = scanner ?? DiskScanner();
  final String home;
  final DiskScanner scanner;
  final bool demo;
  bool _closed = false, scanning = false, working = false, stopping = false;
  String? error, settingsError;
  ScanProgress? progress;
  String? checking;
  DateTime? started, completed;
  int total = 0, free = 0;
  DiskReport? report;
  Advice? advice;
  DockerAudit? docker;
  final selected = <String>{};
  final protected = <String>{};
  final history = <String>[];

  File get _file => File(
    '$home/Library/Application Support/Praxis Cleaner Storage/preferences.json',
  );
  TrashGuard get guard => TrashGuard(
    home: home,
    scannedAt: started,
    protectedPaths: protected.toList(),
  );
  bool get busy => working || scanning;
  void _emit() {
    if (!_closed) notifyListeners();
  }

  Future<void> initialize() async {
    if (demo) return;
    try {
      if (await _file.exists()) {
        final state =
            jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
        protected.addAll((state['protected'] as List).cast<String>());
        history.addAll((state['history'] as List).cast<String>().take(40));
      }
    } catch (_) {
      settingsError = 'Protection settings could not be read. Cleanup is disabled until they can be loaded.';
    }
    final disk = await DiskScanner.capacity();
    if (report == null) {
      total = disk.totalBytes;
      free = disk.freeBytes;
    }
    _emit();
  }

  Future<void> _save() async {
    if (demo || settingsError != null) return;
    try {
      await _file.parent.create(recursive: true);
      final temp = await File(
        '${_file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      ).create(exclusive: true);
      await temp.writeAsString(
        jsonEncode({
          'protected': protected.toList(),
          'history': history.take(40).toList(),
        }),
        flush: true,
      );
      await temp.rename(_file.path);
    } catch (_) {
      settingsError = 'Could not save protection settings. Cleanup has been disabled for this session.';
    }
    _emit();
  }

  Future<void> toggleProtection(String path) async {
    if (busy || settingsError != null) return;
    if (!protected.remove(path)) protected.add(path);
    selected.clear();
    _emit();
    await _save();
  }

  Future<void> scan() async {
    if (busy || _closed || demo) return;
    error = null;
    progress = null;
    scanning = true;
    stopping = false;
    selected.clear();
    final start = DateTime.now();
    _emit();
    try {
      final audit = DockerAudit.scan();
      final result = await scanner.scan(
        onProgress: (p) {
          progress = p;
          _emit();
        },
      );
      if (stopping || _closed) throw const ScanCancelled();
      final advice = await Advice.analyze(
        result.sizes,
        home,
        TrashGuard.cacheRelativePaths,
      );
      final safety = TrashGuard(home: home, scannedAt: start);
      final checked = <Finding>[];
      for (final item in advice.findings) {
        if (stopping || _closed) throw const ScanCancelled();
        if (item.kind == ActionKind.rebuild &&
            !result.incomplete(item.path) &&
            (item.path.endsWith('/build') ||
                item.path.endsWith('/.dart_tool/flutter_build'))) {
          checking = 'Verifying ${item.title}';
          _emit();
          final reason = await safety.check(
            item.path,
            expectedBytes: item.bytes,
          );
          if (reason != null) {
            checked.add(item.protect(reason));
            continue;
          }
        }
        checked.add(item);
      }
      final engine = await audit;
      if (stopping || _closed) throw const ScanCancelled();
      report = result;
      this.advice = Advice(advice.groups, checked, advice.notes);
      docker = engine;
      started = start;
      completed = DateTime.now();
      total = result.totalBytes;
      free = result.freeBytes;
    } on ScanCancelled {
      error = report == null
          ? 'Scan stopped. No files were changed.'
          : 'Scan stopped. Showing the previous results.';
    } catch (e) {
      error = 'Scan could not finish. $e';
    } finally {
      scanning = false;
      checking = null;
      stopping = false;
      _emit();
    }
  }

  void cancel() {
    if (!scanning) return;
    stopping = true;
    scanner.cancel();
    _emit();
  }

  List<Finding> get findings {
    final safety = guard;
    return [
      for (final item in advice?.findings ?? const <Finding>[])
        if (item.kind != ActionKind.rebuild)
          item
        else if (settingsError != null || !safety.supports(item.path))
          item.protect(
            'Protected by your settings or outside the approved cleanup locations.',
          )
        else if (report == null ||
            !report!.isDirectory(item.path) ||
            report!.incomplete(item.path))
          item.protect(
            'Some contents could not be verified. Leave this folder in place.',
          )
        else
          item,
    ];
  }

  List<Finding> get chosen => findings
      .where((i) => i.kind == ActionKind.rebuild && selected.contains(i.path))
      .toList();
  void choose(Finding item, bool yes) {
    if (busy || item.kind != ActionKind.rebuild) return;
    if (yes) {
      selected.add(item.path);
    } else {
      selected.remove(item.path);
    }
    _emit();
  }

  Future<Map<String, String>> verify(List<Finding> items) async {
    final failures = <String, String>{};
    if (busy || demo) {
      return {for (final item in items) item.path: 'Cleanup unavailable.'};
    }
    working = true;
    _emit();
    try {
      final safety = guard;
      for (final item in items) {
        final reason = await safety.check(item.path, expectedBytes: item.bytes);
        if (reason != null) failures[item.path] = reason;
      }
    } finally {
      working = false;
      _emit();
    }
    return failures;
  }

  /// Only reachable after the exact approved paths were shown in a modal.
  Future<List<String>> moveConfirmed(List<Finding> items) async {
    if (busy || demo || settingsError != null) return ['Cleanup unavailable.'];
    final candidates = {for (final item in chosen) item.path: item.bytes};
    final failures = <String>[];
    working = true;
    _emit();
    var count = 0;
    var bytes = 0;
    try {
      final safety = guard;
      for (final item in items) {
        if (_closed) break;
        if (candidates.remove(item.path) != item.bytes) {
          failures.add('${item.title} was not in the reviewed selection.');
          continue;
        }
        final reason = await safety.moveToTrash(
          item.path,
          expectedBytes: item.bytes,
        );
        if (reason == null) {
          count++;
          bytes += item.bytes;
        } else {
          failures.add('${item.title} • $reason');
        }
      }
      if (count > 0) {
        history.insert(
          0,
          '${DateTime.now().toString().substring(0, 16)}   ·   $count moved to Trash   ·   ${bytesLabel(bytes)}',
        );
        report = null;
        advice = null;
        completed = null;
        await _save();
      }
    } finally {
      selected.clear();
      working = false;
      _emit();
    }
    return [
      '$count of ${items.length} moved to Trash (${bytesLabel(bytes)}). '
          'Space is still used until you empty Trash. You can restore items there.',
      ...failures,
    ];
  }

  @override
  void dispose() {
    _closed = true;
    scanner.cancel();
    super.dispose();
  }
}
