import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';

class TargetTile extends StatefulWidget {
  const TargetTile({
    super.key,
    required this.target,
    required this.disabled,
    required this.onChanged,
    required this.onReveal,
    required this.onRevealPath,
  });

  final CleanupTarget target;
  final bool disabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onReveal;
  final ValueChanged<String> onRevealPath;

  @override
  State<TargetTile> createState() => _TargetTileState();
}

class _TargetTileState extends State<TargetTile> {
  bool _expanded = false;

  IconData _iconForCategory(CleanupCategory category) {
    return switch (category) {
      CleanupCategory.xcode => Icons.build_circle_outlined,
      CleanupCategory.browser => Icons.public,
      CleanupCategory.app => Icons.apps_rounded,
      CleanupCategory.dev => Icons.terminal_rounded,
      CleanupCategory.system => Icons.settings_system_daydream_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final canSelect = !widget.disabled && target.exists && target.sizeBytes > 0;
    final muted = !target.exists || target.sizeBytes == 0;
    final hasPreview = target.exists && target.topEntries.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: target.selected && !muted
            ? const Color(0xFF0E4654)
            : const Color(0xFF0B3A45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: target.selected && !muted
              ? const Color(0xFF42E8D1).withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: canSelect ? () => widget.onChanged(!target.selected) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Checkbox(
                    value: target.selected && canSelect,
                    activeColor: const Color(0xFF0FC5A9),
                    checkColor: const Color(0xFF062B35),
                    side: const BorderSide(color: Color(0xFF7CA4A8)),
                    onChanged: canSelect
                        ? (value) => widget.onChanged(value ?? false)
                        : null,
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _iconForCategory(target.category),
                    color: muted
                        ? const Color(0xFF6B8E92)
                        : const Color(0xFF42E8D1),
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                target.label,
                                style: TextStyle(
                                  color: muted
                                      ? const Color(0xFF8AA8AB)
                                      : Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (target.isAppRunning && target.exists) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD166)
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFFFD166)
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                child: const Text(
                                  'App open',
                                  style: TextStyle(
                                    color: Color(0xFFFFD166),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          target.exists
                              ? target.description
                              : 'Not found on this machine',
                          style: const TextStyle(
                            color: Color(0xFF9EC0C2),
                            fontSize: 12,
                          ),
                        ),
                        if (target.warning != null && target.exists) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(
                                Icons.info_outline,
                                size: 13,
                                color: Color(0xFFFFD166),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  target.warning!,
                                  style: const TextStyle(
                                    color: Color(0xFFFFD166),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    target.exists ? formatBytes(target.sizeBytes) : '—',
                    style: TextStyle(
                      color: muted ? const Color(0xFF6B8E92) : Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                  if (hasPreview)
                    IconButton(
                      tooltip: _expanded
                          ? 'Hide largest items'
                          : 'Show top 5 largest items',
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 20,
                      ),
                      color: const Color(0xFFB8D3D4),
                    ),
                  IconButton(
                    tooltip: 'Reveal in Finder / Explorer',
                    onPressed:
                        target.exists && !widget.disabled ? widget.onReveal : null,
                    icon: const Icon(Icons.folder_open_outlined, size: 19),
                    color: const Color(0xFFB8D3D4),
                    disabledColor: const Color(0xFF47696E),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded && hasPreview)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(56, 4, 16, 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.14),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Largest items inside',
                    style: TextStyle(
                      color: Color(0xFF9EC0C2),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...target.topEntries.map(
                    (entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.subdirectory_arrow_right,
                            size: 14,
                            color: Color(0xFF6B8E92),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              entry.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFD7EAEB),
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatBytes(entry.sizeBytes),
                            style: const TextStyle(
                              color: Color(0xFF42E8D1),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: widget.disabled
                                ? null
                                : () => widget.onRevealPath(entry.fullPath),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.open_in_new,
                                size: 13,
                                color: Color(0xFF9EC0C2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
