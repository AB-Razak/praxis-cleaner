import 'dart:io';

import 'package:flutter/services.dart';

/// The storage explorer is read-only. Only these exact locations or verified
/// Flutter outputs can be passed to the separate, native Trash operation.
class TrashGuard {
  TrashGuard({
    String? home,
    List<String> protectedPaths = const [],
    this.scannedAt,
  }) : home = home ?? Platform.environment['HOME'] ?? '',
       protectedPaths = List.unmodifiable(protectedPaths);

  final String home;
  final List<String> protectedPaths;
  final DateTime? scannedAt;

  static const _channel = MethodChannel('com.fasylghana.praxis/trash');

  static const Set<String> cacheRelativePaths = {
    'Library/Developer/Xcode/DerivedData',
    '.gradle/caches',
    '.dartServer/.analysis-driver',
    'Library/Caches/com.operasoftware.OperaGX',
    'Library/Caches/BraveSoftware',
    'Library/Caches/Google',
    'Library/Caches/com.spotify.client',
    'Library/Caches/com.openai.codex',
    'Library/Caches/com.microsoft.VSCode.ShipIt',
    'Library/Caches/Comet',
    'Library/Caches/Homebrew',
    'Library/Caches/CocoaPods',
    'Library/Caches/pip',
    'Library/Caches/ms-playwright',
    'Library/Caches/electron',
  };

  static bool _cleanPath(String path) =>
      path.startsWith('/') &&
      !path.contains(RegExp(r'[\x00-\x1F\x7F]')) &&
      !path.contains('\\') &&
      path
          .substring(1)
          .split('/')
          .every((part) => part.isNotEmpty && part != '.' && part != '..');

  String? _project(String path) {
    for (final suffix in const ['/build', '/.dart_tool/flutter_build']) {
      if (!path.endsWith(suffix)) continue;
      final project = path.substring(0, path.length - suffix.length);
      if (!project.startsWith('$home/')) return null;
      final parts = project.substring(home.length + 1).split('/');
      const excluded = {
        'library',
        'applications',
        'node_modules',
        'vendor',
        'build',
        'packages_cache',
        'platform-tools',
        'flutter',
        'sdk',
      };
      if (parts.any(
        (part) => part.startsWith('.') || excluded.contains(part.toLowerCase()),
      )) {
        return null;
      }
      return project;
    }
    return null;
  }

  // A protected descendant also blocks trashing its parent. Relative paths are
  // interpreted under the actual user home; malformed entries fail closed.
  List<String>? _protections() {
    final result = <String>[];
    for (final entry in protectedPaths) {
      var path = entry.trim();
      if (path.isEmpty) continue;
      if (path == '~' || path == '/') return null;
      if (path.startsWith('~/')) path = path.substring(2);
      if (!path.startsWith('/')) path = '$home/$path';
      path = path.replaceFirst(RegExp(r'/+$'), '');
      if (!_cleanPath(path)) return null;
      result.add(path);
    }
    return result;
  }

  bool supports(String path) {
    if (!_cleanPath(home) || !_cleanPath(path) || !path.startsWith('$home/')) {
      return false;
    }
    if (!cacheRelativePaths.contains(path.substring(home.length + 1)) &&
        _project(path) == null) {
      return false;
    }
    final protections = _protections();
    if (protections == null) return false;
    final candidate = path.toLowerCase();
    return !protections.any((entry) {
      final p = entry.toLowerCase();
      return p == candidate ||
          candidate.startsWith('$p/') ||
          p.startsWith('$candidate/');
    });
  }

  /// Null means the guard passed. No changes are made during [check].
  Future<String?> check(String path, {required int expectedBytes}) =>
      _perform(path, expectedBytes, false);

  /// Call only after confirmation. Revalidates even after a successful check.
  /// Null means Finder accepted the move. There is no permanent-delete fallback.
  Future<String?> moveToTrash(String path, {required int expectedBytes}) =>
      _perform(path, expectedBytes, true);

  Future<String?> _perform(String path, int expectedBytes, bool move) async {
    if (!supports(path)) return 'This location is protected or unsupported.';
    if (expectedBytes <= 0) return 'Scan this folder again before cleanup.';
    if (!Platform.isMacOS) return 'This operation requires macOS.';
    try {
      var ancestor = '';
      for (final part in path.substring(1).split('/')) {
        ancestor = '$ancestor/$part';
        if (await FileSystemEntity.type(ancestor, followLinks: false) !=
            FileSystemEntityType.directory) {
          return 'A folder is missing, inaccessible, or a symbolic link.';
        }
      }
      final project = _project(path);
      if (project != null) {
        final pubspec = File('$project/pubspec.yaml');
        if (await FileSystemEntity.type(pubspec.path, followLinks: false) !=
                FileSystemEntityType.file ||
            await pubspec.length() > 1024 * 1024 ||
            !RegExp(
              r'^\s*sdk:\s*flutter\s*(?:#.*)?$',
              multiLine: true,
            ).hasMatch(await pubspec.readAsString())) {
          return 'A Flutter project could not be verified here.';
        }
      }
      final ok = await _channel.invokeMethod<bool>(
        move ? 'moveToTrash' : 'check',
        {
          'path': path,
          'expectedBytes': expectedBytes,
          'protectedPaths': _protections(),
          'scannedAt': scannedAt?.millisecondsSinceEpoch,
        },
      );
      return ok == true ? null : 'macOS did not confirm the operation.';
    } on PlatformException catch (e) {
      return e.message ?? 'macOS could not verify this folder.';
    } on MissingPluginException {
      return 'The native Trash service is unavailable. Nothing was removed.';
    } on FileSystemException {
      return 'Cannot verify this folder. Check access and scan again.';
    } on FormatException {
      return 'The project manifest could not be verified.';
    }
  }
}
