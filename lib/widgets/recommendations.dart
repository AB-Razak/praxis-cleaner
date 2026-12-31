part of '../main.dart';

class _Recommendations extends StatefulWidget {
  const _Recommendations(this.s);
  final ScanSession s;
  @override
  State<_Recommendations> createState() => _RecommendationsState();
}

class _RecommendationsState extends State<_Recommendations> {
  ScanSession get s => widget.s;
  ActionKind kind = ActionKind.rebuild;
  static const names = ['Rebuildable', 'Review manually', 'Keep'];
  static const descriptions = [
    'These files can usually be recreated. Close related apps before cleanup. Keep anything you need offline.',
    'Use the app that manages these items. Unreferenced versions may still be needed for a project or test.',
    'These locations may contain important data or have incomplete scans. Praxis keeps them out of cleanup.',
  ];

  Future<void> review() async {
    final requested = s.chosen;
    if (requested.isEmpty || s.busy) return;
    final failed = await s.verify(requested);
    if (!mounted) return;
    final ready = requested.where((i) => !failed.containsKey(i.path)).toList();
    final bytes = ready.fold<int>(0, (n, i) => n + i.bytes);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          ready.isEmpty
              ? 'No items passed verification'
              : 'Move ${ready.length} to Trash?',
        ),
        content: SizedBox(
          width: 570,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (ready.isNotEmpty) ...[
                  Text(
                    '${bytesLabel(bytes)} selected. You can restore these folders from Trash. Space is released only after you empty it.',
                    style: _body,
                  ),
                  for (final i in ready) ...[
                    const SizedBox(height: 14),
                    Text(
                      '${i.title}   ·   ${bytesLabel(i.bytes)}',
                      style: const TextStyle(color: _mint),
                    ),
                    SelectableText(i.path, style: _body),
                  ],
                ],
                if (failed.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'Skipped for safety',
                    style: TextStyle(color: _amber),
                  ),
                  for (final i in failed.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SelectableText(
                        '${shortPath(i.key, s.home)}\n${i.value}',
                        style: _body,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(ready.isEmpty ? 'Done' : 'Cancel'),
          ),
          if (ready.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Move to Trash'),
            ),
        ],
      ),
    );
    if (!mounted || approved != true) return;
    // Successful cleanup clears the report and unmounts this page.
    final host = Scaffold.of(context);
    final session = s;
    final result = await session.moveConfirmed(ready);
    if (!host.mounted) return;
    await _details(host.context, 'Cleanup results', result);
    if (host.mounted && session.report == null) await session.scan();
  }

  @override
  Widget build(BuildContext context) {
    final all = s.findings;
    final visible = all.where((i) => i.kind == kind).toList();
    final total = s.chosen.fold<int>(0, (n, i) => n + i.bytes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final option in ActionKind.values)
              ChoiceChip(
                showCheckmark: false,
                selected: kind == option,
                selectedColor: const Color(0xff214d49),
                labelStyle: TextStyle(
                  color: kind == option ? _mint : _muted,
                  fontSize: 13,
                ),
                label: Text(
                  '${names[option.index]}  ${all.where((i) => i.kind == option).length}',
                ),
                onSelected: s.working
                    ? null
                    : (_) => setState(() => kind = option),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(descriptions[kind.index], style: _body),
        if (kind == ActionKind.review)
          for (final note in s.advice!.notes)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(note, style: _caption),
            ),
        const SizedBox(height: 14),
        Expanded(
          child: visible.isEmpty
              ? const Center(
                  child: Text('No items in this group.', style: _body),
                )
              : ListView.separated(
                  key: ValueKey(kind),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    final marked = s.selected.contains(item.path);
                    return _box(
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (kind == ActionKind.rebuild)
                            Checkbox(
                              value: marked,
                              onChanged: s.working
                                  ? null
                                  : (yes) => s.choose(item, yes == true),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(top: 5, right: 6),
                              child: Icon(
                                kind == ActionKind.keep
                                    ? Icons.lock_outline
                                    : Icons.visibility_outlined,
                                color: kind == ActionKind.keep
                                    ? _muted
                                    : _amber,
                                size: 20,
                              ),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          color: _white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      bytesLabel(item.bytes),
                                      style: TextStyle(
                                        color: marked ? _mint : _white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                SelectableText(
                                  shortPath(item.path, s.home),
                                  style: _caption,
                                ),
                                const SizedBox(height: 7),
                                Text(item.note, style: _body),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _reveal(context, item.path),
                            tooltip: 'Reveal in Finder',
                            icon: const Icon(
                              Icons.folder_open_outlined,
                              size: 19,
                              color: _muted,
                            ),
                          ),
                          if (kind == ActionKind.rebuild)
                            IconButton(
                              onPressed: s.busy
                                  ? null
                                  : () => s.toggleProtection(item.path),
                              tooltip: 'Protect this folder',
                              icon: const Icon(
                                Icons.shield_outlined,
                                color: _muted,
                                size: 19,
                              ),
                            ),
                        ],
                      ),
                      padding: 15,
                      color: marked ? const Color(0xff163737) : _panel,
                    );
                  },
                ),
        ),
        const SizedBox(height: 12),
        _box(
          Row(
            children: [
              Expanded(
                child: Text(
                  s.working
                      ? 'Verifying folders…'
                      : '${s.selected.length} selected  ·  ${bytesLabel(total)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _white,
                  ),
                ),
              ),
              if (s.working)
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                FilledButton.icon(
                  onPressed: s.selected.isEmpty ? null : review,
                  icon: const Icon(Icons.checklist_rounded, size: 18),
                  label: const Text('Review selection'),
                ),
            ],
          ),
          padding: 12,
        ),
      ],
    );
  }
}
