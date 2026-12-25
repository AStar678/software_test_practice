# Implementation Notes

- polish-flutter-task-demo · spec-driven · local · 2026-12-25 10:50 +08:00
- 项目根目录 /Users/watuji/MyGitDev/software_test_practice，涉及 flutter/ 和 backend/，基于 7219b03 的未提交工作树。
- 8/8 项实施完成。归档前仍需独立验证。

## Implementation Map

- 1.1、1.2 由 flutter/lib/features/tasks/presentation/task_form_page.dart 在权限过滤后搜索完整分页结果，沿用选择后复核。flutter/test/features/task_form_test.dart 覆盖搜索、清空、撤权、取消和草稿。
- 2.1 至 2.3 由同目录 assignee_picker.dart 与任务表单处理点击外部及拖动失焦，保留搜索状态。上述测试延迟候选响应并比较滚动位置。flutter/integration_test/task_search_test.dart 在模拟器使用相同的新建和编辑用例。
- 3.1、3.2 由 backend/src/main/java/cn/pandora/seed/DemoSeed.java 在创建时交错分配标签，保留四个第五项及两条双标签任务原有变更流程。backend/scripts/check_final_demo.py 统计生效版本首色，重复初始化快照包含有序标签。
- 3.3 从首个隔离库读取三条样例的标签顺序及颜色，放入 flutter/test/features/task_calendar_ui_test.dart 固定日期的日视图，核对实际填充色。

## Checks Run

以下命令在项目根目录运行。使用 Java 21、项目 MySQL、iPhone 17e iOS 27.2 模拟器，测试后关闭本次启动的服务和模拟器。

- 修复前 `cd flutter && flutter test --no-pub -r expanded test/features/task_form_test.dart --plain-name 任务搜索` 两条用例均在点击空白后仍有焦点。初次回归调整了编辑页未关联的空文案断言，模拟器改用真实键盘底部间距验证。
- `cd flutter && flutter test --no-pub -r expanded test/features/{task_form,assignee_picker,crm_workspace}_test.dart` 70 项通过。
- `cd flutter && flutter test --no-pub -r expanded test/features/task_calendar_ui_test.dart` 12 项通过。
- `cd flutter && flutter test --no-pub -r expanded integration_test/task_search_test.dart -d 47422FC9-58ED-4BAF-99CA-D2A2B4702A55` 2 项通过，使用模拟接口。
- `cd flutter && flutter analyze --no-pub lib/features/tasks/presentation/{assignee_picker,task_form_page}.dart test/features/{task_form,task_calendar_ui}_test.dart integration_test/task_search_test.dart` 无问题。
- `cd backend && mvn -o -q -DskipTests package && python3 scripts/check_final_demo.py` 打包并执行 146 项检查通过，首库 pandora_precheck_demo_b9e27cc7a6d5，证据见 output/task-creation-refinement/final-demo.json。
- 第二库对比输出 MATCH pandora_precheck_demo_843f3a8ec1ad 58。两库均已清理。六色各 8 或 9 条，无标签 8 条。复核命令如下。

```sh
cd backend/scripts && python3 - <<'PY'
from check_final_demo import Mysql,DEFAULT_OPTION_FILE,OUTPUT,prepare,database_env,quote,uuid,json
expected=json.loads(OUTPUT.read_text())['taskFirstColours']
name='pandora_precheck_demo_'+uuid.uuid4().hex[:12]
admin=Mysql(None,DEFAULT_OPTION_FILE)
db=Mysql(name,DEFAULT_OPTION_FILE)
admin.server_side(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
try:
    for host in ('localhost','127.0.0.1'):
        admin.server_side(f'GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{name}`.* TO '+quote(database_env()['PANDORA_DB_USER'])+'@'+quote(host))
    prepare(name,'owned-demo-v3',True,18194)
    actual=dict(db.rows("SELECT k.seed_key,COALESCE(g.tag_color_snapshot,'untagged') FROM demo_seed_keys k JOIN tasks t ON k.object_type='task' AND k.object_id=t.id JOIN task_versions v ON v.id=t.current_version_id AND v.status='applied' LEFT JOIN task_version_tags g ON g.version_id=v.id AND g.ordinal=0 WHERE t.deleted_at IS NULL ORDER BY k.seed_key"))
    assert expected==actual
    print('MATCH',name,len(actual))
finally:
    admin.server_side(f'DROP DATABASE `{name}`')
PY
```

- `openspec validate polish-flutter-task-demo --strict` 与 `git diff --check` 通过。

## Verification Reminders

- 权限轮询中核对候选收回和搜索词保留。客户弹窗仍需等全部分页加载完成。
- 模拟器测试与数据库验证分开执行，未做真机直连后端验证。测试未修改现有演示库。
- 增减种子任务时重新核对七组分布，特别是上级第三条无标签及两条双标签对照。
