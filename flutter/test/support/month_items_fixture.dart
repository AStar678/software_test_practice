import 'dart:math';

import 'package:pandora_employee/core/company/company_date.dart';

import 'test_harness.dart';

({FakeBackend backend, List<int> offsets, List<Map<String, Object>> rows})
monthItemsFixture(int count) {
  const month = CompanyDate(2026, 12, 1);
  final rows = List.generate(count, (i) {
    final day = month.addDays(i % 31).iso;
    return {
      'id': 'item-$i',
      'body': '事项 $i',
      'startDate': day,
      'endDate': day,
      'completed': false,
      'status': 'open',
      'rowVersion': 1,
    };
  });
  final offsets = <int>[];
  final backend = FakeBackend();
  backend.on('GET', '/daily-items', (request) {
    final offset = int.parse(request.query['offset'].toString());
    final limit = int.parse(request.query['limit'].toString());
    offsets.add(offset);
    final end = min(offset + limit, rows.length);
    return FakeResponse({
      'items': rows.sublist(offset, end),
      'total': rows.length,
      'nextOffset': end < rows.length ? end : null,
    });
  });
  return (backend: backend, offsets: offsets, rows: rows);
}
