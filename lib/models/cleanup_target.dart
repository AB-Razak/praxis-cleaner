enum CleanupCategory { xcode, browser, app, dev, system }

class SubfolderPreview {
  const SubfolderPreview({
    required this.name,
    required this.fullPath,
    required this.sizeBytes,
  });

  final String name;
  final String fullPath;
  final int sizeBytes;
}

class CleanupTarget {
  const CleanupTarget({
    required this.id,
    required this.label,
    required this.description,
    required this.fullPath,
    required this.category,
    this.sizeBytes = 0,
    this.exists = false,
    this.selected = true,
    this.isAppRunning = false,
    this.topEntries = const [],
    this.processHint,
    this.warning,
  });

  final String id;
  final String label;
  final String description;
  final String fullPath;
  final CleanupCategory category;
  final int sizeBytes;
  final bool exists;
  final bool selected;
  final bool isAppRunning;
  final List<SubfolderPreview> topEntries;
  final String? processHint;
  final String? warning;

  CleanupTarget copyWith({
    int? sizeBytes,
    bool? exists,
    bool? selected,
    bool? isAppRunning,
    List<SubfolderPreview>? topEntries,
  }) {
    return CleanupTarget(
      id: id,
      label: label,
      description: description,
      fullPath: fullPath,
      category: category,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      exists: exists ?? this.exists,
      selected: selected ?? this.selected,
      isAppRunning: isAppRunning ?? this.isAppRunning,
      topEntries: topEntries ?? this.topEntries,
      processHint: processHint,
      warning: warning,
    );
  }
}

class CleanupItemResult {
  const CleanupItemResult({
    required this.target,
    required this.deletedBytes,
    required this.succeeded,
    this.skipped = false,
    this.movedToTrash = false,
    this.errorMessage,
  });

  final CleanupTarget target;
  final int deletedBytes;
  final bool succeeded;
  final bool skipped;
  final bool movedToTrash;
  final String? errorMessage;
}

class CleanupReport {
  const CleanupReport({
    required this.freeBytesAfter,
    required this.results,
    required this.movedToTrash,
  });

  final int freeBytesAfter;
  final List<CleanupItemResult> results;
  final bool movedToTrash;

  int get totalFreedBytes =>
      results.fold(0, (sum, item) => sum + item.deletedBytes);

  int get succeededCount =>
      results.where((item) => item.succeeded && !item.skipped).length;

  int get failedCount => results.where((item) => !item.succeeded).length;

  int get skippedCount => results.where((item) => item.skipped).length;
}

class CleanupHistoryEntry {
  const CleanupHistoryEntry({
    required this.timestamp,
    required this.freedBytes,
    required this.itemCount,
    required this.movedToTrash,
  });

  final DateTime timestamp;
  final int freedBytes;
  final int itemCount;
  final bool movedToTrash;

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'freedBytes': freedBytes,
        'itemCount': itemCount,
        'movedToTrash': movedToTrash,
      };

  factory CleanupHistoryEntry.fromJson(Map<String, dynamic> json) {
    return CleanupHistoryEntry(
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      freedBytes: (json['freedBytes'] as num?)?.toInt() ?? 0,
      itemCount: (json['itemCount'] as num?)?.toInt() ?? 0,
      movedToTrash: json['movedToTrash'] as bool? ?? true,
    );
  }
}

class AppSettingsState {
  const AppSettingsState({
    this.customProtectedPaths = const [],
    this.customCleanupPaths = const [],
    this.history = const [],
    this.lowSpaceThresholdGb = 20,
  });

  final List<String> customProtectedPaths;
  final List<String> customCleanupPaths;
  final List<CleanupHistoryEntry> history;
  final int lowSpaceThresholdGb;

  int get totalHistoricalFreedBytes =>
      history.fold(0, (sum, entry) => sum + entry.freedBytes);

  DateTime? get lastCleanedAt {
    if (history.isEmpty) return null;
    final sorted = List<CleanupHistoryEntry>.from(history)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return sorted.first.timestamp;
  }

  AppSettingsState copyWith({
    List<String>? customProtectedPaths,
    List<String>? customCleanupPaths,
    List<CleanupHistoryEntry>? history,
    int? lowSpaceThresholdGb,
  }) {
    return AppSettingsState(
      customProtectedPaths:
          customProtectedPaths ?? this.customProtectedPaths,
      customCleanupPaths: customCleanupPaths ?? this.customCleanupPaths,
      history: history ?? this.history,
      lowSpaceThresholdGb: lowSpaceThresholdGb ?? this.lowSpaceThresholdGb,
    );
  }

  Map<String, dynamic> toJson() => {
        'customProtectedPaths': customProtectedPaths,
        'customCleanupPaths': customCleanupPaths,
        'history': history.map((e) => e.toJson()).toList(),
        'lowSpaceThresholdGb': lowSpaceThresholdGb,
      };

  factory AppSettingsState.fromJson(Map<String, dynamic> json) {
    final rawPaths = json['customProtectedPaths'] as List<dynamic>? ?? const [];
    final rawCustomCleanup =
        json['customCleanupPaths'] as List<dynamic>? ?? const [];
    final rawHistory = json['history'] as List<dynamic>? ?? const [];
    return AppSettingsState(
      customProtectedPaths: rawPaths.whereType<String>().toList(),
      customCleanupPaths: rawCustomCleanup.whereType<String>().toList(),
      history: rawHistory
          .whereType<Map<String, dynamic>>()
          .map(CleanupHistoryEntry.fromJson)
          .toList(),
      lowSpaceThresholdGb:
          (json['lowSpaceThresholdGb'] as num?)?.toInt() ?? 20,
    );
  }
}

class ScanUpdate {
  const ScanUpdate({
    required this.target,
    required this.completedCount,
    required this.totalCount,
    this.freeBytes,
  });

  final CleanupTarget target;
  final int completedCount;
  final int totalCount;
  final int? freeBytes;
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }
  if (bytes >= mb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}
