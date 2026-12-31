part of '../main.dart';

class _Start extends StatelessWidget {
  const _Start(this.s);
  final ScanSession s;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: _box(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Meter(s),
                  const SizedBox(height: 28),
                  Text(
                    s.scanning
                        ? 'Measuring your storage'
                        : 'What’s taking up space?',
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    s.scanning
                        ? 'Reading folder sizes, hidden caches and developer tools. You can stop at any time.'
                        : 'Scan your internal drive to see the largest folders and files, check development tools and review rebuildable caches.',
                    textAlign: TextAlign.center,
                    style: _body,
                  ),
                  const SizedBox(height: 24),
                  if (s.scanning) ...[
                    const LinearProgressIndicator(
                      color: _mint,
                      backgroundColor: _edge,
                      minHeight: 4,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s.checking ??
                          '${s.progress?.entries ?? 0} large items indexed',
                      style: const TextStyle(color: _mint),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      shortPath(s.progress?.path ?? '/', s.home),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _caption,
                    ),
                  ] else ...[
                    FilledButton.icon(
                      onPressed: s.working ? null : s.scan,
                      icon: const Icon(Icons.radar_rounded),
                      label: const Text('Scan my Mac'),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Read-only scan  ·  Nothing is selected for cleanup automatically',
                      textAlign: TextAlign.center,
                      style: _caption,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'macOS may ask for folder access. Skipped locations will be listed.',
                      textAlign: TextAlign.center,
                      style: _caption,
                    ),
                  ],
                ],
              ),
              padding: 32,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Meter extends StatelessWidget {
  const _Meter(this.s);
  final ScanSession s;
  @override
  Widget build(BuildContext context) {
    final used = s.total > 0 ? (1 - s.free / s.total).clamp(0.0, 1.0) : 0.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 124,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: CircularProgressIndicator(
                    value: used,
                    strokeWidth: 10,
                    strokeCap: StrokeCap.round,
                    color: used > .9 ? _amber : _mint,
                    backgroundColor: _edge,
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.total > 0 ? '${(used * 100).toStringAsFixed(1)}%' : '—',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 23,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const Text('used', style: _caption),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          s.total > 0
              ? '${bytesLabel(s.free)} free of ${bytesLabel(s.total)}'
              : 'Capacity unavailable',
          style: const TextStyle(color: _white, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview(this.s, this.go);
  final ScanSession s;
  final ValueChanged<int> go;
  @override
  Widget build(BuildContext context) {
    final data = s.report!;
    final groups = s.advice!.groups;
    final items = s.findings
        .where((f) => f.kind == ActionKind.rebuild)
        .toList();
    final bytes = items.fold<int>(0, (sum, i) => sum + i.bytes);
    return ListView(
      children: [
        _box(
          Row(
            children: [
              Expanded(flex: 4, child: _Meter(s)),
              const SizedBox(width: 20),
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'REBUILDABLE FILES',
                      style: TextStyle(
                        color: _mint,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                        letterSpacing: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      bytesLabel(bytes),
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${items.length} candidates to review. Some may be in use or need downloading again.',
                      style: _body,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => go(1),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: const Text('Review recommendations'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          padding: 22,
        ),
        const SizedBox(height: 14),
        if (data.skippedCount > 0)
          _warning(
            'Partial scan  ·  ${data.skippedCount} access or read warnings. Folder totals may be low.',
            action: () => _details(context, 'Scan coverage', [
              'Measured ${bytesLabel(data.scannedBytes)} across readable paths on the Data volume. The disk meter also includes macOS, other APFS volumes and protected data. Shared blocks can affect folder totals.',
              'macOS can restrict access to files even with Full Disk Access. To include more locations, review System Settings › Privacy & Security › Full Disk Access for this copy of Praxis Cleaner, then quit and reopen it. Access is optional.',
              'Showing up to 50 locations. Files that changed during the scan may also appear here.',
              ...data.skippedPaths.map((p) => shortPath(p, s.home)),
            ]),
          ),
        _box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Largest categories', style: _heading),
                  ),
                  TextButton(
                    onPressed: () => go(2),
                    child: const Text('Open Storage Explorer  →'),
                  ),
                ],
              ),
              const Text(
                'Selected locations on disk, including hidden folders. Each path is counted once in this list.',
                style: _body,
              ),
              const SizedBox(height: 14),
              if (groups.isEmpty)
                const Text(
                  'No large categories were readable. Check access or open Storage Explorer.',
                  style: _body,
                ),
              for (final g in groups) _GroupRow(g, groups.first.bytes, s.home),
            ],
          ),
        ),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(this.group, this.maxBytes, this.home);
  final SpaceGroup group;
  final int maxBytes;
  final String home;
  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (group.name) {
      'Android SDK' || 'Android devices' => (Icons.android_rounded, _mint),
      'Xcode & simulators' => (
        Icons.developer_mode_rounded,
        const Color(0xff7fbfff),
      ),
      'Gradle' ||
      'Studio projects' => (Icons.code_rounded, const Color(0xffb8a0fa)),
      'Docker data' => (Icons.layers_outlined, const Color(0xff71c9fa)),
      'App caches' || 'App support' => (Icons.dashboard_outlined, _amber),
      _ => (Icons.folder_outlined, const Color(0xff90adbf)),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _details(context, group.name, [
        for (final p in group.paths) shortPath(p, home),
      ]),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: group.bytes / math.max(1, maxBytes),
                  color: color,
                  backgroundColor: _edge,
                  minHeight: 7,
                ),
              ),
            ),
            SizedBox(
              width: 100,
              child: Text(
                bytesLabel(group.bytes),
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Docker extends StatelessWidget {
  const _Docker(this.s);
  final ScanSession s;
  @override
  Widget build(BuildContext context) {
    final audit = s.docker!;
    final size = s.report!.sizeOf(
      '${s.home}/Library/Containers/com.docker.docker',
    );
    return ListView(
      children: [
        _box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Docker Desktop on disk', style: _heading),
              const SizedBox(height: 8),
              Text(
                size > 0 ? bytesLabel(size) : 'No large readable folder found',
                style: const TextStyle(
                  fontSize: 26,
                  color: _mint,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'This includes local images, writable layers and databases. Keep Docker.raw intact. Its virtual capacity can be much larger than the space it occupies.',
                style: _body,
              ),
              const SizedBox(height: 14),
              Text(
                audit.message,
                style: TextStyle(
                  color: audit.available ? _mint : _amber,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (final row in audit.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _box(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(row.label, style: _heading)),
                      Text(row.size, style: _heading),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${row.active} active   ·   ${row.inactive} inactive   ·   Docker estimate ${row.reclaimable}',
                    style: const TextStyle(color: _mint),
                  ),
                  const SizedBox(height: 8),
                  Text(row.guidance, style: _body),
                ],
              ),
            ),
          ),
        const Text(
          'Estimates overlap with the virtual disk. They are excluded from Mac cleanup totals. Review items in Docker Desktop before removing anything.',
          style: _body,
        ),
      ],
    );
  }
}
