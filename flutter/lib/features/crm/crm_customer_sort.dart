import 'package:pinyin/pinyin.dart';

/// The fixed alphabet shown by the customer index. All other initial characters belong to `#`.
const crmCustomerInitials = <String>[
  'A',
  'B',
  'C',
  'D',
  'E',
  'F',
  'G',
  'H',
  'I',
  'J',
  'K',
  'L',
  'M',
  'N',
  'O',
  'P',
  'Q',
  'R',
  'S',
  'T',
  'U',
  'V',
  'W',
  'X',
  'Y',
  'Z',
  '#',
];

String _nameOf(Map<String, Object?> row) => (row['name'] ?? '').toString();

/// Full-name pinyin makes compound-word readings (for example 重庆) win over a
/// single-character lookup. Latin letters and digits are preserved by the dictionary.
String crmCustomerPinyin(String name) {
  final text = name.trim();
  if (text.isEmpty) return '';
  try {
    return PinyinHelper.getPinyin(
      text,
      separator: ' ',
      format: PinyinFormat.WITHOUT_TONE,
    ).toLowerCase();
  } catch (_) {
    // Unknown symbols should not hide a customer; fall back to a deterministic text key.
    return text.toLowerCase();
  }
}

String crmCustomerInitial(String name) {
  final key = crmCustomerPinyin(name);
  if (key.isEmpty) return '#';
  final first = key.substring(0, 1).toUpperCase();
  return RegExp(r'^[A-Z]$').hasMatch(first) ? first : '#';
}

class CrmCustomerGroup {
  const CrmCustomerGroup(this.initial, this.rows);

  final String initial;
  final List<Map<String, Object?>> rows;
}

/// Sort by full pinyin, then by the visible name, id and source order so equal names and equal
/// pinyin stay stable across filters, refreshes and revocations. Only non-empty groups are
/// returned; the index separately shows every [crmCustomerInitials] slot, including empty ones.
List<CrmCustomerGroup> crmGroupCustomers(List<Map<String, Object?>> rows) {
  final sortable =
      <
        ({
          int order,
          Map<String, Object?> row,
          String name,
          String key,
          String initial,
        })
      >[
        for (var index = 0; index < rows.length; index++)
          (
            order: index,
            row: rows[index],
            name: _nameOf(rows[index]),
            key: crmCustomerPinyin(_nameOf(rows[index])),
            initial: crmCustomerInitial(_nameOf(rows[index])),
          ),
      ];
  sortable.sort((left, right) {
    var compared = left.key.compareTo(right.key);
    if (compared != 0) return compared;
    compared = left.name.compareTo(right.name);
    if (compared != 0) return compared;
    compared = (left.row['id'] ?? '').toString().compareTo(
      (right.row['id'] ?? '').toString(),
    );
    if (compared != 0) return compared;
    return left.order.compareTo(right.order);
  });
  final buckets = <String, List<Map<String, Object?>>>{};
  for (final item in sortable) {
    buckets.putIfAbsent(item.initial, () => []).add(item.row);
  }
  return [
    for (final initial in crmCustomerInitials)
      if (buckets[initial] != null)
        CrmCustomerGroup(initial, buckets[initial]!),
  ];
}
