# Implementation Verification

- Change: polish-flutter-task-demo
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-25T11:02:14+08:00
- Implementation roots: /Users/watuji/MyGitDev/software_test_practice
- Verified revision: 7219b0373cd0528f3fae661f4f1a8e48ab3d6489，含未提交改动和未跟踪测试、提案。

## Summary

V-001 已通过独立复验，八个场景均符合要求，无待处理问题。新建与编辑中，权限刷新期间的合法选择生效，撤权后保留查询，取消后迟到响应未写入表单。

## Verification Basis

| 范围 | 依据 |
| --- | --- |
| 本地规划和实现共用仓库根 | 增量复验。原快照 SHA-256 与报告一致，仅任务表单 task_form_page.dart 和测试 task_form_test.dart 变化。相关 Flutter 检查全部重跑，后端、依赖、配置及规格不变，沿用上次独立双库验证证据 |
| 本变更 | proposal.md、design.md、tasks.md、specs/pandora-requirements-aligned-prototype/spec.md，三条要求、八个场景 |
| verification-state.json | SHA-256 b5bd8b3c9d7889bc563052bb4ace01d1fa2ff2457f87cbefa3e3d43fdd092580，4065 个文件，未附加排除项，使用脚本默认 Git 清单与交接文件排除规则 |

旧快照 SHA-256 为 8607dc7a806d078ca13e50a4b43edc7bcebad35c3cc1d9ea070017e5b48163a5。在覆盖旧快照前于仓库根执行以下命令，前后输入一致。

```sh
s=.agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py
python3 "$s" capture --root "$PWD" --output /private/tmp/pandora-reverify-before.json
python3 "$s" compare openspec/changes/polish-flutter-task-demo/verification-state.json /private/tmp/pandora-reverify-before.json
python3 "$s" capture --root "$PWD" --output /private/tmp/pandora-reverify-after.json
python3 "$s" compare /private/tmp/pandora-reverify-before.json /private/tmp/pandora-reverify-after.json
```

## Apply Handoff Review

implementation-notes.md 的项目、变更和基准提交一致。已核对三项提醒。弹窗在所有分页加载后才打开，撤权后关键词保留，修复后的选择复核在关闭弹窗之前完成，见 V-001。模拟接口和隔离数据库分别核验，未做真机直连。沿用此前独立核验的七组和三条固定样例，种子使用固定偏移与专项映射，未来调整任务数量需重跑分布检查。标签筛选、客户停用和存量迁移均未纳入。

## Checks

| 命令或检查 | 结果 | 说明 |
| --- | --- | --- |
| `openspec validate polish-flutter-task-demo --type change --strict --json --no-interactive` | PASS | 无结构问题，8/8 勾选仅作范围参考 |
| `git diff --check` | PASS | 无空白错误 |
| flutter/ 下 `flutter test --no-pub -r expanded test/features/{task_form,assignee_picker,crm_workspace,task_calendar_ui}_test.dart` | PASS | 82 项，包括延迟候选响应、跨页名称搜索、撤权和日历填色 |
| `cd flutter && flutter analyze --no-pub lib/features/tasks/presentation/{assignee_picker,task_form_page}.dart test/features/{task_form,task_calendar_ui}_test.dart integration_test/task_search_test.dart` | PASS | 五个文件无诊断 |
| `cd flutter && flutter test --no-pub -r expanded integration_test/task_search_test.dart -d 47422FC9-58ED-4BAF-99CA-D2A2B4702A55` | PASS，2 项 | iPhone 17e，模拟接口 |
| backend/ 下 `mvn -o -q -DskipTests package`，随后按实施记录的隔离库命令独立初始化两次 | PASS | 使用 check_final_demo 的 prepare 和 Mysql，首库结果作基准，首库再以 initialize=False 复查标签明细，第二库逐键比较。本轮沿用此前独立结果，未重跑数据库检查 |

上轮库名后缀 6f536a85a064、f4db6e03ae9b，已清理。每库 62 条任务，按当前生效版本统计 58 条。黄色、紫色各 9 条，其余四色及无标签各 8 条。两库任务键和首色完全相同。首次重复初始化前后按任务键和 ordinal 排序的标签名及颜色相同。

## Requirement Coverage

| 要求及场景 | 证据 | 结果 |
| --- | --- | --- |
| 1.1 搜索和清空 | task_form_page.dart 的 _pickCustomer 和 _CustomerSearchDialog 先校验范围再匹配名称。task_form_test.dart 新建及编辑均命中第二页 Acme，验证去空格、忽略大小写、空结果和恢复 | PASS |
| 1.1 选择与取消 | task_form_test.dart:629–676 新建与编辑均在请求未完成时点击，授权保留时选中，取消时忽略迟到结果，说明草稿保留。见 V-001 | PASS |
| 1.2 搜索中撤权 | 测试刷新摘要后结果消失，查询保留。task_form_page.dart:555–588 同时过滤关联权和名称范围，等待刷新后复核 | PASS |
| 2.1–2.3 点击或拖动退出 | assignee_picker.dart 的局部焦点、按原序增删和 task_form_page.dart 的拖动收键盘。测试检查点空白、拖动、选人、迟到响应及滚动位置 | PASS |
| 2.2 切换输入框 | 说明字段可继续输入。搜索框使用自身 FocusNode 和保活控制器，失焦不重建或清空查询。测试通过选人后切到说明，直接单击切换及返回修改以代码审查补充，未单独自动化 | PASS |
| 3.1–3.2 重建后查看任务 | DemoSeed.java 的常规任务轮转和专项映射，双库对比及四个角色各含多色和无标签的断言通过 | PASS |
| 3.3 保留标签对照样例 | SQL 核对 upper-3 无标签、doing 重点镜头在前、employee-3 动画联动在前。task_calendar_ui_test.dart 使用对应有序样例断言日视图底色 | PASS |
| 3.2 保留已有库 | 首个隔离库重复准备后有序标签明细一致，未连接现有演示库 | PASS |

## Findings

### V-001: 权限刷新期间点击合法客户会静默丢失选择

- Category: implementation
- Severity: medium
- Requirement: Flutter 任务关联客户按名称搜索 / 选择与取消
- Evidence: 首次核验时的修复前代码经静态控制流确认，未在设备上人工制造慢响应。flutter/lib/features/crm/crm_providers.dart:232–280 每五秒刷新且保留上一次值。flutter/lib/features/tasks/presentation/task_form_page.dart:555–562 仍据此显示合法行，1475–1478 无条件弹出路由，565–572 在 isLoading 时直接返回。此复核分支在变更前已存在，新增搜索结果沿用了它。
- Expected: 权限未变时选择生效，刷新期间如需等待应保留查询与选择意图。失权后不得关联。
- Actual: 修复前若点击时刷新尚未完成，弹窗关闭、关联未更新，刷新成功后也不会重试。原撤权测试等待刷新完成才继续，未覆盖这个窗口。
- Repair guidance: 在弹窗内完成最新权限复核，等待期间保留查询并明确显示状态，或暂时禁用选择并在刷新完成后恢复。保留账号及权限边界。
- Acceptance checks: 沿用 task_form_test.dart:366 起的 Completer 暂停摘要刷新，在新建和编辑中搜索后于刷新未完成时点击，分别返回相同权限及撤权结果。验证合法选择不会静默丢失，撤权不关联，草稿和查询按预期保留。重跑上述组件和模拟器用例。
- Repair status: verified-resolved
- Repair notes: flutter/lib/features/tasks/presentation/task_form_page.dart 在弹窗中等待刷新，保留查询并显示核对状态。关闭前复核账号、路由、名称和关联权，取消后忽略迟到响应。flutter/test/features/task_form_test.dart 使用 Completer 覆盖新建和编辑中的权限不变、撤权及取消。修复前在 flutter/ 执行 `flutter test --no-pub -r expanded test/features/task_form_test.dart --plain-name 任务搜索` 两例均复现弹窗消失。修复后重跑本报告 Checks 中四个组件测试文件（82 项通过）、iPhone 17e 的 integration_test/task_search_test.dart（2 项通过）及相同五文件 flutter analyze（无诊断）。git diff --check 通过。
- Reverification notes: 独立重跑 82 项组件及 2 项 iPhone 17e 模拟器用例均通过。task_form_page.dart:1441–1470 等待当前权限请求，检查挂载和当前路由，再由 _selectCustomer 复核账号、名称与关联权。只有写入成功才关闭弹窗。测试以 Completer 控制响应，覆盖权限保留、撤权和关闭动画期间取消三条路径。
