import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/features/crm/crm_customer_sort.dart';

void main() {
  test('groups Chinese, Latin and other names by stable pinyin initials', () {
    final groups = crmGroupCustomers([
      {'id': 'r1', 'name': '重庆'},
      {'id': 'r2', 'name': '阿基米德'},
      {'id': 'r3', 'name': 'Zed'},
      {'id': 'r4', 'name': '123客户'},
      {'id': 'r5', 'name': '长沙'},
      {'id': 'r6', 'name': '青禾文创'},
    ]);
    expect(groups.map((group) => group.initial).toList(), [
      'A',
      'C',
      'Q',
      'Z',
      '#',
    ]);
    expect(groups[0].rows.single['name'], '阿基米德');
    expect(groups[1].rows.map((row) => row['name']).toList(), ['长沙', '重庆']);
    expect(groups[2].rows.single['name'], '青禾文创');
    expect(groups[3].rows.single['name'], 'Zed');
    expect(groups[4].rows.single['name'], '123客户');
  });

  test(
    'equal names and equal pinyin have deterministic id and name tie breakers',
    () {
      final groups = crmGroupCustomers([
        {'id': 'b', 'name': '同名客户'},
        {'id': 'a', 'name': '同名客户'},
        {'id': 'z', 'name': '张三'},
        {'id': 'y', 'name': '张珊'},
      ]);
    final same = groups.singleWhere((group) => group.initial == 'T').rows;
    final tones = groups.singleWhere((group) => group.initial == 'Z').rows;
    expect(same.map((row) => row['id']).toList(), ['a', 'b']);
    expect(tones.map((row) => row['name']).toList(), ['张三', '张珊']);
    },
  );

  test('falls back to the hash group for blank names and keeps the fixed index alphabet', () {
    expect(crmCustomerInitials.length, 27);
    expect(crmCustomerInitials.first, 'A');
    expect(crmCustomerInitials.last, '#');
    expect(crmCustomerInitial(''), '#');
    expect(crmCustomerInitial('   '), '#');
    final groups = crmGroupCustomers([
      {'id': 'blank', 'name': ''},
      {'id': 'symbol', 'name': '★客户'},
    ]);
    expect(groups.single.initial, '#');
    expect(groups.single.rows.length, 2);
  });
}
