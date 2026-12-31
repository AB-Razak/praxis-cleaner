import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';

class StorageBreakdownBar extends StatelessWidget {
  const StorageBreakdownBar({
    super.key,
    required this.targets,
  });

  final List<CleanupTarget> targets;

  static const Map<CleanupCategory, Color> _colors = {
    CleanupCategory.xcode: Color(0xFF42E8D1),
    CleanupCategory.browser: Color(0xFF56B4E9),
    CleanupCategory.app: Color(0xFFCC99FF),
    CleanupCategory.dev: Color(0xFFFFD166),
    CleanupCategory.system: Color(0xFFFF8C69),
  };

  static const Map<CleanupCategory, String> _labels = {
    CleanupCategory.xcode: 'Xcode',
    CleanupCategory.browser: 'Browsers',
    CleanupCategory.app: 'Apps',
    CleanupCategory.dev: 'Dev',
    CleanupCategory.system: 'System',
  };

  @override
  Widget build(BuildContext context) {
    final totals = <CleanupCategory, int>{};
    var grandTotal = 0;

    for (final target in targets) {
      if (!target.exists || target.sizeBytes <= 0) continue;
      totals[target.category] = (totals[target.category] ?? 0) + target.sizeBytes;
      grandTotal += target.sizeBytes;
    }

    if (grandTotal <= 0) {
      return const SizedBox.shrink();
    }

    final activeEntries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B3A45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(
                children: activeEntries.map((entry) {
                  final flex = ((entry.value / grandTotal) * 1000).round().clamp(1, 1000);
                  return Expanded(
                    flex: flex,
                    child: Container(
                      color: _colors[entry.key] ?? const Color(0xFF42E8D1),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: activeEntries.map((entry) {
              final color = _colors[entry.key] ?? const Color(0xFF42E8D1);
              final label = _labels[entry.key] ?? entry.key.name;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$label ${formatBytes(entry.value)}',
                    style: const TextStyle(
                      color: Color(0xFFD7EAEB),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
