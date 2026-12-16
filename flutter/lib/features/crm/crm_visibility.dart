Map<String, Object?> _map(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : const {};
List<Map<String, Object?>> _rows(Object? value) => value is List
    ? [for (final row in value) if (row is Map) Map<String, Object?>.from(row)]
    : const [];

Map<String, Object?> _allowedFields(
    Map<String, Object?> values, Set<String>? fields) {
  if (fields == null) return values;
  return {
    for (final entry in values.entries)
      if (fields.contains(entry.key)) entry.key: entry.value,
  };
}

/// Apply the current source-field authority to an already-projected source view. This keeps
/// mounted source pages and the detail dropdown free of stale content between a revocation and the
/// next server projection.
Map<String, Object?>? crmVisibleSource(
    Map<String, Object?> source, Set<String>? fields) {
  if (fields != null && fields.isEmpty) return null;
  final result = <String, Object?>{...source};
  result['summary'] = _allowedFields(_map(source['summary']), fields);
  final details = <Map<String, Object?>>[];
  for (final row in _rows(source['details'])) {
    final item = {...row, 'fields': _allowedFields(_map(row['fields']), fields)};
    if (fields == null || (item['fields'] as Map).isNotEmpty) details.add(item);
  }
  result['details'] = details;
  final memberships = <Map<String, Object?>>[];
  for (final row in _rows(source['memberships'])) {
    final benefits = <Map<String, Object?>>[];
    for (final benefit in _rows(row['benefits'])) {
      final fulfillments = [
        for (final fulfillment in _rows(benefit['fulfillments']))
          {
            ...fulfillment,
            'fields': _allowedFields(_map(fulfillment['fields']), fields),
          },
      ].where((item) => fields == null || (item['fields'] as Map).isNotEmpty).toList();
      final filtered = {
        ...benefit,
        'fields': _allowedFields(_map(benefit['fields']), fields),
        'fulfillments': fulfillments,
      };
      if (fields == null ||
          (filtered['fields'] as Map).isNotEmpty ||
          fulfillments.isNotEmpty) {
        benefits.add(filtered);
      }
    }
    final filtered = {
      ...row,
      'fields': _allowedFields(_map(row['fields']), fields),
      'benefits': benefits,
    };
    if (fields == null ||
        (filtered['fields'] as Map).isNotEmpty ||
        benefits.isNotEmpty) {
      memberships.add(filtered);
    }
  }
  result['memberships'] = memberships;
  final history = <Map<String, Object?>>[];
  for (final row in _rows(source['legacyHistory'])) {
    final item = <String, Object?>{'id': row['id']};
    bool allowed(String key) => fields == null || fields.contains(key);
    if (allowed('record_title') && row.containsKey('title')) item['title'] = row['title'];
    if (allowed('record_date') && row.containsKey('businessDate')) {
      item['businessDate'] = row['businessDate'];
    }
    if (allowed('record_status') && row.containsKey('status')) item['status'] = row['status'];
    if (fields == null && row.containsKey('contributions')) {
      item['contributions'] = row['contributions'];
    }
    if (item.length > 1) history.add(item);
  }
  result['legacyHistory'] = history;
  final labels = _map(source['fieldLabels']);
  result['fieldLabels'] = fields == null
      ? labels
      : {
          for (final entry in labels.entries)
            if (fields.contains(entry.key)) entry.key: entry.value,
        };
  if (fields != null && !fields.contains('order_status')) {
    result.remove('latestOrderStatus');
  }
  final summaryEmpty = (result['summary'] as Map).isEmpty;
  if (summaryEmpty && details.isEmpty && memberships.isEmpty && history.isEmpty) return null;
  return result;
}
