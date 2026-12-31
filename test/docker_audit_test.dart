import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:praxis_cleaner/insight/docker_audit.dart';

void main() {
  const image = {
    'Type': 'Images',
    'TotalCount': '11',
    'Active': '5',
    'Size': '6.26GB',
    'Reclaimable': '1.085GB (17%)',
  };

  test('accounts for the four Docker categories separately', () {
    final report = DockerAudit.parse(
      [
        image,
        {...image, 'Type': 'Containers', 'TotalCount': 4, 'Active': 1},
        {...image, 'Type': 'Local Volumes', 'Active': 0, 'Size': '256kB'},
        {...image, 'Type': 'Build Cache', 'Reclaimable': '4.2MB'},
      ].map(jsonEncode).join('\r\n'),
    );
    expect(report.available, isTrue);
    expect(report.rows, hasLength(4));
    expect(report.rows.first.inactive, 6);
    expect(report.rows.first.reclaimable, '1.085GB (17%)');
    expect(report.rows[1].inactive, 3);
    expect(report.rows[1].guidance, contains('stopped'));
    expect(report.rows[2].inactive, 11);
    expect(report.rows[2].guidance, contains('backups'));
    expect(report.rows[3].guidance, contains('regenerated'));
    expect(report.message, contains('virtual disk'));
    expect(report.message, isNot(contains('Partial')));
  });

  test('zero usage stays distinct from a missing category', () {
    final report = DockerAudit.parse(
      jsonEncode({
        ...image,
        'TotalCount': 0,
        'Active': 0,
        'Size': '0B',
        'Reclaimable': '0B',
      }),
    );
    expect(report.available, isTrue);
    expect(report.message, contains('Partial'));
    expect(report.rows.single.inactive, 0);
    expect(report.rows.single.size, '0B');
  });

  test('never presents invalid data as measurements', () {
    for (final bad in [
      '',
      'Docker daemon unavailable',
      '{}',
      '[]',
      'x' * 65537,
      jsonEncode({...image, 'Active': -1}),
      jsonEncode({...image, 'Active': 12}),
      jsonEncode({...image, 'Size': 'unknown'}),
      jsonEncode({...image, 'Reclaimable': null}),
      jsonEncode({...image, 'Type': 'Other'}),
      [image, image].map(jsonEncode).join('\n'),
    ]) {
      final report = DockerAudit.parse(bad);
      expect(report.available, isFalse);
      expect(report.rows, isEmpty);
      expect(report.message, isNotEmpty);
    }
  });
}
