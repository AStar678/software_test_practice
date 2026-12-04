import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/features/business/presentation/business_pages.dart';

import '../support/test_harness.dart';

Map<String, Object?> _permissions() => {
  'founder': false,
  'entryVisible': true,
  'permissions': {
    'business_write': {
      'granted': true,
      'scopeType': 'all',
      'customerIds': const <String>[],
    },
  },
};

const _people = [
  {
    'id': 'u1',
    'displayName': '林一',
    'departmentName': '故事部',
    'teamName': '分镜组',
    'positionName': '分镜师',
  },
  {
    'id': 'u2',
    'displayName': '林一',
    'departmentName': '制作部',
    'teamName': '原画组',
    'positionName': '原画师',
  },
  {
    'id': 'u3',
    'displayName': '周正',
    'departmentName': '故事部',
    'teamName': '剧本组',
    'positionName': '编剧',
  },
  {
    'id': 'u4',
    'displayName': '陈默',
    'departmentName': '制作部',
    'teamName': '合成组',
    'positionName': '合成师',
  },
];

Future<void> _pumpForm(WidgetTester tester) async {
  final backend = FakeBackend();
  backend.on(
    'GET',
    '/business/permissions',
    (_) => FakeResponse(_permissions()),
  );
  backend.on(
    'GET',
    '/business/customers',
    (_) => FakeResponse({'items': const [], 'total': 0}),
  );
  backend.on(
    'GET',
    '/business/candidates',
    (_) => FakeResponse({'items': _people}),
  );
  final container = buildTestContainer(
    backend: backend,
    user: employeeUser(),
    accountEpoch: () => 1,
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    wrapWithScope(container, const BusinessRecordFormPage()),
  );
  await tester.pumpAndSettle();
}

Future<void> _openPicker(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

Finder _dialog() => find.byType(AlertDialog);

Finder inDialog(Finder matching) =>
    find.descendant(of: _dialog(), matching: matching);

Finder _tileFor(String subtitle) => find
    .ancestor(of: find.text(subtitle), matching: find.byType(CheckboxListTile))
    .first;

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(inDialog(find.byType(TextField)), query);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('主责与参与员工使用部门团队树、同名搜索并保留或移除已选人员', (tester) async {
    await _pumpForm(tester);

    await _openPicker(tester, '主责员工');
    expect(inDialog(find.text('选择主责员工')), findsOneWidget);
    expect(inDialog(find.text('故事部')), findsOneWidget);
    expect(inDialog(find.text('制作部')), findsOneWidget);
    expect(inDialog(find.text('周正')), findsNothing, reason: '团队默认收起');

    await tester.tap(inDialog(find.text('剧本组')));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('周正')), findsOneWidget);

    await _search(tester, '林一');
    expect(
      inDialog(find.widgetWithText(CheckboxListTile, '林一')),
      findsNWidgets(2),
      reason: '跨团队同名同时命中',
    );
    expect(inDialog(find.text('分镜师')), findsOneWidget);
    expect(inDialog(find.text('原画师')), findsOneWidget);

    await tester.tap(_tileFor('原画师'));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('已选主责')), findsOneWidget);
    expect(inDialog(find.text('林一 · 制作部 ▸ 原画组 ▸ 原画师')), findsOneWidget);

    await _search(tester, '');
    expect(inDialog(find.text('已选主责')), findsOneWidget, reason: '清空搜索不移除已选');
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();

    final ownerTile = find.widgetWithText(ListTile, '主责员工');
    expect(
      find.descendant(of: ownerTile, matching: find.text('林一')),
      findsOneWidget,
    );
  });

  testWidgets('主责单选、改选去重与取消保留打开前的值', (tester) async {
    await _pumpForm(tester);

    await _openPicker(tester, '主责员工');
    await _search(tester, '周正');
    await tester.tap(_tileFor('编剧'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    var ownerTile = find.widgetWithText(ListTile, '主责员工');
    expect(
      find.descendant(of: ownerTile, matching: find.text('周正')),
      findsOneWidget,
    );

    await _openPicker(tester, '主责员工');
    await _search(tester, '陈默');
    await tester.tap(_tileFor('合成师'));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('已选主责')), findsOneWidget, reason: '单选只保留一人');
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    ownerTile = find.widgetWithText(ListTile, '主责员工');
    expect(
      find.descendant(of: ownerTile, matching: find.text('陈默')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: ownerTile, matching: find.text('周正')),
      findsNothing,
    );

    await _openPicker(tester, '主责员工');
    await _search(tester, '周正');
    await tester.tap(_tileFor('编剧'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('取消')));
    await tester.pumpAndSettle();
    ownerTile = find.widgetWithText(ListTile, '主责员工');
    expect(
      find.descendant(of: ownerTile, matching: find.text('陈默')),
      findsOneWidget,
      reason: '取消后保留原主责',
    );

    await _openPicker(tester, '主责员工');
    await _search(tester, '陈默');
    await tester.tap(_tileFor('合成师'));
    await tester.pumpAndSettle();
    expect(inDialog(find.text('已选主责')), findsNothing, reason: '再次点击已选主责即取消');
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    expect(find.text('请选择'), findsOneWidget);
  });

  testWidgets('参与员工多选、排除主责、移除与取消保留', (tester) async {
    await _pumpForm(tester);
    await _openPicker(tester, '主责员工');
    await _search(tester, '陈默');
    await tester.tap(_tileFor('合成师'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();

    await _openPicker(tester, '参与员工');
    await _search(tester, '陈默');
    expect(
      inDialog(find.text('没有匹配的员工')),
      findsOneWidget,
      reason: '当前主责不出现在参与候选',
    );

    await _search(tester, '周正');
    await tester.tap(_tileFor('编剧'));
    await tester.pumpAndSettle();
    await _search(tester, '林一');
    expect(inDialog(find.text('已选参与员工')), findsOneWidget, reason: '搜索保留已选');
    await tester.tap(_tileFor('分镜师'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    var participants = find.widgetWithText(ListTile, '参与员工');
    expect(
      find.descendant(of: participants, matching: find.text('已选 2 位')),
      findsOneWidget,
    );

    await _openPicker(tester, '参与员工');
    await tester.tap(inDialog(find.text('移除')).last);
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    participants = find.widgetWithText(ListTile, '参与员工');
    expect(
      find.descendant(of: participants, matching: find.text('已选 1 位')),
      findsOneWidget,
    );

    await _openPicker(tester, '参与员工');
    await _search(tester, '陈默');
    await _search(tester, '周正');
    expect(inDialog(find.text('已选参与员工')), findsOneWidget);
    await tester.tap(inDialog(find.text('取消')));
    await tester.pumpAndSettle();
    participants = find.widgetWithText(ListTile, '参与员工');
    expect(
      find.descendant(of: participants, matching: find.text('已选 1 位')),
      findsOneWidget,
      reason: '取消后保留原参与名单',
    );

    await _openPicker(tester, '主责员工');
    await _search(tester, '周正');
    await tester.tap(_tileFor('编剧'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();
    participants = find.widgetWithText(ListTile, '参与员工');
    expect(
      find.descendant(of: participants, matching: find.text('已选 0 位')),
      findsOneWidget,
      reason: '改选主责后从参与名单移除该人',
    );
  });

  testWidgets('窄屏弹窗可滚动且能确认', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final many = [
      for (var index = 0; index < 16; index++)
        {
          'id': 'p$index',
          'displayName': '候选人$index',
          'departmentName': index.isEven ? '故事部' : '制作部',
          'teamName': index.isEven ? '分镜组' : '原画组',
          'positionName': '岗位$index',
        },
    ];
    final backend = FakeBackend();
    backend.on(
      'GET',
      '/business/permissions',
      (_) => FakeResponse(_permissions()),
    );
    backend.on(
      'GET',
      '/business/customers',
      (_) => FakeResponse({'items': const [], 'total': 0}),
    );
    backend.on(
      'GET',
      '/business/candidates',
      (_) => FakeResponse({'items': many}),
    );
    final container = buildTestContainer(
      backend: backend,
      user: employeeUser(),
      accountEpoch: () => 1,
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrapWithScope(container, const BusinessRecordFormPage()),
    );
    await tester.pumpAndSettle();

    await _openPicker(tester, '参与员工');
    await tester.tap(inDialog(find.text('分镜组')));
    await tester.pumpAndSettle();
    expect(find.text('确定').hitTestable(), findsOneWidget);

    final scrollable = inDialog(find.byType(SingleChildScrollView));
    expect(scrollable, findsOneWidget);
    await tester.drag(scrollable, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.ensureVisible(inDialog(find.text('岗位14')));
    await tester.pumpAndSettle();
    await tester.tap(_tileFor('岗位14'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog(find.text('确定')));
    await tester.pumpAndSettle();

    final participants = find.widgetWithText(ListTile, '参与员工');
    expect(
      find.descendant(of: participants, matching: find.text('已选 1 位')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
