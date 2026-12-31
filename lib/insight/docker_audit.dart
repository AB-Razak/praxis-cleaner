import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Docker's accounting is internal to its VM. Never add these figures to the
/// size of Docker.raw, or to the amount recoverable by moving files to Trash.
class DockerUsage {
  const DockerUsage({
    required this.label,
    required this.total,
    required this.active,
    required this.size,
    required this.reclaimable,
    required this.guidance,
  });

  final String label;
  final int total;
  final int active;
  int get inactive => total - active;
  final String size;
  final String reclaimable;
  final String guidance;
}

class DockerAudit {
  const DockerAudit({required this.message, this.rows = const []});

  final String message;
  final List<DockerUsage> rows;
  bool get available => rows.isNotEmpty;

  static const _guidance = {
    'Images':
        'Review unused images in Docker Desktop. Keep local builds you '
        'cannot pull or reproduce.',
    'Containers':
        'Check stopped containers for files you need before '
        'removing them in Docker Desktop.',
    'Local Volumes':
        'Keep volumes unless you have verified their contents '
        'and backups. Detached volumes can still hold databases.',
    'Build Cache':
        'Unused build cache can be regenerated. Clearing it in '
        'Docker may slow the next build or require downloads.',
  };
  static const _offline = DockerAudit(
    message:
        'The local Docker engine is unavailable. If you use Docker, '
        'open Docker Desktop and rescan. Keep its virtual disk intact.',
  );
  static const _unreadable = DockerAudit(
    message:
        'Docker did not return a usable storage summary. '
        'Review storage in Docker Desktop.',
  );
  static const _maxBytes = 64 * 1024;

  static Future<DockerAudit> scan() async {
    if (!Platform.isMacOS) {
      return const DockerAudit(message: 'Docker analysis is available on Mac.');
    }
    try {
      final binary = await _executable();
      if (binary == null) {
        return const DockerAudit(
          message: 'No Docker CLI was found in the standard Mac locations.',
        );
      }
      final socket = await _socket();
      if (socket == null) return _offline;
      final process = await Process.start(
        binary,
        [
          '--config',
          '/var/empty',
          '--host',
          'unix://$socket',
          'system',
          'df',
          '--format',
          '{{json .}}',
        ],
        // Ignore saved remote contexts, SSH config, credential helpers and
        // inherited Docker environment variables. Never launch Docker Desktop.
        includeParentEnvironment: false,
        environment: const {'HOME': '/var/empty', 'PATH': '/usr/bin:/bin'},
        workingDirectory: '/var/empty',
      );
      unawaited(process.stdin.close());
      final output = BytesBuilder(copy: false);
      var received = 0;
      Future<void> drain(Stream<List<int>> stream, {bool keep = false}) async {
        await for (final chunk in stream) {
          received += chunk.length;
          if (received > _maxBytes) {
            throw const FormatException('Docker summary exceeds limit');
          }
          if (keep) output.add(chunk);
        }
      }

      try {
        await Future.wait<void>([
          drain(process.stdout, keep: true),
          drain(process.stderr),
          process.exitCode.then<void>((code) {
            if (code != 0) throw ProcessException(binary, const [], '', code);
          }),
        ], eagerError: true).timeout(const Duration(seconds: 12));
      } catch (_) {
        process.kill(ProcessSignal.sigkill);
        rethrow;
      }
      return parse(utf8.decode(output.takeBytes()));
    } on TimeoutException {
      return const DockerAudit(
        message:
            'Docker took too long to respond. Rescan when the local '
            'engine is idle.',
      );
    } on FormatException {
      return _unreadable;
    } on IOException {
      return _offline;
    }
  }

  static Future<String?> _executable() async {
    const locations = [
      '/Applications/Docker.app/Contents/Resources/bin/docker',
      '/opt/homebrew/bin/docker',
      '/usr/local/bin/docker',
    ];
    for (final path in locations) {
      try {
        final binary = await File(path).resolveSymbolicLinks();
        if (locations.contains(binary) ||
            RegExp(
              r'^/(?:opt/homebrew|usr/local)/Cellar/docker/[^/]+/bin/docker$',
            ).hasMatch(binary)) {
          return binary;
        }
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  static Future<String?> _socket() async {
    final home = Platform.environment['HOME'];
    final sockets = [
      if (home != null && home.startsWith('/')) '$home/.docker/run/docker.sock',
      '/private/var/run/docker.sock',
    ];
    for (final path in sockets) {
      try {
        final socket = await File(path).resolveSymbolicLinks();
        if (sockets.contains(socket) &&
            await FileSystemEntity.type(socket, followLinks: false) ==
                FileSystemEntityType.unixDomainSock) {
          return socket;
        }
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  /// The CLI emits a JSON object per line. Counts may be numbers or strings.
  static DockerAudit parse(String output) {
    if (output.length > _maxBytes) return _unreadable;
    final rows = <String, DockerUsage>{};
    for (final line in const LineSplitter().convert(output)) {
      if (line.trim().isEmpty) continue;
      final dynamic record;
      try {
        record = jsonDecode(line);
      } on FormatException {
        return _unreadable;
      }
      if (record is! Map<String, dynamic>) return _unreadable;
      final type = record['Type'];
      final guidance = _guidance[type];
      if (type is! String || guidance == null) continue;
      final total = int.tryParse('${record['TotalCount']}');
      final active = int.tryParse('${record['Active']}');
      final size = record['Size'];
      final reclaimable = record['Reclaimable'];
      if (rows.containsKey(type) ||
          total == null ||
          total < 0 ||
          active == null ||
          active < 0 ||
          active > total ||
          size is! String ||
          !_quantity.hasMatch(size) ||
          reclaimable is! String ||
          !_quantity.hasMatch(reclaimable)) {
        return _unreadable;
      }
      rows[type] = DockerUsage(
        label: type,
        total: total,
        active: active,
        size: size,
        reclaimable: reclaimable,
        guidance: guidance,
      );
    }
    if (rows.isEmpty) return _unreadable;
    final partial = rows.length != _guidance.length;
    return DockerAudit(
      message:
          '${partial ? 'Partial report. ' : ''}'
          'Docker estimates apply inside its virtual disk. Space returned to '
          'your Mac may differ. Review items in Docker Desktop.',
      rows: List.unmodifiable(rows.values),
    );
  }

  static final _quantity = RegExp(
    r'^\d+(?:\.\d+)? ?(?:[kKMGTPE]i?)?B(?: \(\d+%\))?$',
  );
}
