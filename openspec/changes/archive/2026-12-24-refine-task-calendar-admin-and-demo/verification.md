# Implementation Verification

- Change: refine-task-calendar-admin-and-demo
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-24T18:22:35+08:00
- Implementation roots: /Users/watuji/MyGitDev/software_test_practice
- Verified revision: fe8b4d9246cfb2c73181d796c8d0ad6ad582ca74，含未提交实现、新文件和既有 flutter/ios-simulator.md 修改。后者未归因于本变更。

## Summary

V-001 已独立复测解决。两处多行合同字段的离页保护与重新进入清理共用同一选择范围。补跑隔离数据库、打包页面、真实双会话和极限夹具后，当前范围没有未解决项。结论仅适用于本次快照。

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| 本地规划和实现共用仓库 | 增量核验。上次状态 SHA-256 ad5f2b475d72d5d9b4db09ff1da1419fcdaea14185215fdcf90ed06d76acc9a8 与报告相符 |
| proposal.md、design.md、tasks.md、specs/{customer-business-workspace,pandora-requirements-aligned-prototype}/spec.md | 已重读，apply 为 all_done。19 个勾选仅作线索 |
| verification-state.json | 1388 个文件，SHA-256 9bb07d2d22a8ac4c854912e1e8d8e0ad3def8cf530fbc7ecbea19bd94f9d500b |

仓库根目录执行 `S=.agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py`。分别令 phase 为 before、after 执行 `python3 "$S" capture --root "$PWD" --exclude 'audit/**' --exclude 'output/**' --output /private/tmp/vrefine24b${phase}.json`。排除审计日志、输出及脚本默认排除的工作流文件和 Git 忽略项。以 `python3 "$S" compare openspec/changes/refine-task-calendar-admin-and-demo/verification-state.json /private/tmp/vrefine24bbefore.json` 确认只有 admin/core.js、admin/hr.js 修改及 backend/scripts/check_hr_drafts.js 新增。前后两次快照 compare 显示 changed=false，复制 after 并核对摘要。

本轮复测管理端及上轮缺失的集成证据。Flutter 与 Java 源码、测试、依赖及配置未变，沿用同机上轮单元与组件结果。重新打包确保 JAR 加载修复后的管理资源。

## Apply Handoff Review

implementation-notes.md 与项目、变更、HEAD 相符，早于 V-001 修复。修复说明单独保留在下方。
- J11/J28 的 managed_backend_test.dart:283 提交停用与移交字段，OrganizationPlans.java:49,57–60 的结构接口不接收这些字段。相关实现与测试未变，离职明确排除，交接报告的 HTTP 400 未作为本次通过证据。
- 本机 8080 使用隔离服务，真实批准后红点清除和重进详情通过。驳回、失权、断网及迟到响应沿用 task_table_ui_test.dart:140–197 的模拟验证。
- 打包管理端通过 check_admin_tabs.js，覆盖各页请求、账号草稿、搜索迟到、重试及人事档案。Node vm 对 refreshTab 模拟外部版本变化，保留团队草稿并显示冲突提示。HR 离页见 V-001。没有逐页模拟所有外部写入组合。CRM 窄屏为组件布局检查，未作像素对比。
- 经用户单独授权，使用项目本机 MySQL 及脚本专属随机库，manifest 11。脚本完成清理，已恢复 MySQL 停止状态并确认 13306 无监听。未重建业务库。

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| openspec validate refine-task-calendar-admin-and-demo --type change --strict --json --no-interactive | PASS | 本轮 valid=true |
| git diff --check 及 node --check 逐个检查 admin/*.js、backend/scripts/check_{admin_tabs,hr_drafts}.js | PASS | 本轮 |
| node backend/scripts/check_hr_drafts.js | PASS | 首次监听 EPERM，授权后 Chrome 实际页面配合模拟接口，5 字段 × 2 路径 |
| backend 运行 mvn -o -DskipTests package | PASS | cmp 确认两个更新的 JS 均已复制，再以 JAR 运行集成测试 |
| backend/scripts 下调用 check_final_demo.main() | PASS | 本轮 141/141，含两组 Chrome 脚本及跨账号权限变更 |
| check_apply_simplify_store_crm_final.main() | PASS | 本轮 29/29，导入、重导、授权、有效期及空库启动 |
| check_demo_extremes.main() | PASS | 本轮 130/130，多页、密集、跨年及跨组织拒绝 |
| backend 运行 python3 scripts/check_calendar_sessions.py | PASS | 本轮 1/1，独立账号与真实服务 |
| run_flutter_acceptance.demo_service 运行 flutter test --no-pub -r expanded test/integration/real_backend_test.dart | PASS | 本轮 32/32，与上一行覆盖此前 33 个跳过项 |
| flutter test --no-pub -r expanded | PASS | 复用上次 409 通过，33 跳过。专项 89 已包含在内 |
| backend 下 mvn -o test | PASS | 复用上次 305 通过，0 跳过 |
| flutter analyze --no-pub | 非零，既有提示 | 复用上次 4 条 info，未改动的 integration_test/android_performance_test.dart:1,95,102 和 test_driver/android_performance_driver.dart:13，无错误或警告 |

复现脚本时从 backend/scripts 导入同名模块，调用 main 前将前两个模块的 OUTPUT 设为临时目录下独立 JSON 文件，将极限夹具的 AUDIT 设为临时目录。真实服务组使用临时目录作为 demo_service 的 output 和 temporary 参数，测试工作目录为 flutter。仅在有授权的隔离环境运行。

## Requirement Coverage

下表按当前两份增量规格列出全部场景。本轮集成结果与上轮独立组件证据结合，按场景列示。

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| 给予授权末页信息分组 · 窄屏多员工授权、调整字段及时间 | crm_grants_page.dart 和 crm_workspace_test.dart:1679,1737,1998,2696，双人、320/390 宽度、1.4 字号、返回、时区与提交 | 组件通过 |
| 受控演示客户名单扩充 · 浏览扩充名单 | DemoSeed.java 新增 21 家仅有基本字段的客户，check_final_demo.py:226 检查关联 | 通过，实库创始人 24 位、受限员工仅 1 位，重复准备稳定。定位见 crm_customer_sort_test 和 crm_workspace_test.dart:583 |
| Authorized task table page · Browse the authorized spreadsheet on a narrow screen、Open detail and return without losing context、Prioritize mobile columns without changing the data pipeline、Simplify visible copy while retaining spreadsheet operations | task_table_page.dart，task_table_ui_test.dart:198–324,458,581,667，固定列、排序、分页与返回 | 组件通过 |
| 表格 · Inspect effective data while review is pending、Exclude merely visible subordinate tasks before paging、Flutter 任务表格隐藏退役列并显示父任务名称 | TaskService.java:187–198 有效父标题取自可见批次，task_table_ui_test.dart:347–458,869，check_final_demo.py:273–284 | 通过，实测跨页、待审改名与撤权。TaskService 在分页前排除三种关系均无的记录 |
| Persistent demonstration data · Use the new default demo login without changing database credentials、Run a continuous demo after refresh、Prepare a complete repeatable new-model demonstration、Preserve edits and keep extreme fixtures separate、Prepare a current dataset without resetting edited data、Rebuild for new samples while keeping preservation semantics | prepare_demo.py、DemoSeed.java、check_final_demo.py 的显式准备和保留流程 | 通过，真实登录、重启、旧版本拒绝、保留编辑和独立极限夹具 |
| 演示 · Demonstrate the small set of new interactions、Follow the four real animation roles、Demonstrate every protagonist's own work and task chain、Exercise the new Web interactions using real records | DemoSeed.java 主角链与日程，check_demo_roles_browser.js | 通过，四角色 Chrome 浏览与服务端主线检查 |
| 演示 · Demonstrate multiple tags on tasks and logs、留出现场写日志的两个日期、主线任务展示多种颜色 | DemoSeed.java 将 D−2 走补写、D−3/4 写历史，两个日志引用 -2 键，四个新首色加原双色。check_final_demo.py:158 | 通过，四账号历史日期、今昨新增、越界拒绝、重复准备保留及四个不同单标签颜色 |
| 任务详情与标签 · 选择顺序独立于显示顺序、全天任务详情 | tag_selector.dart 目录优先及追加选中，task_detail_page.dart:177 关闭徽标，tags_ui、task_form、work_logs_ui、task_table_ui 测试 | 本地通过 |
| 月外留白 · 跨月浏览及缩放 | task_calendar_page.dart:2003 排除普通月外格，calendar_pinch、task_calendar_drag_ui、calendar_day_holiday 和每日事项回归 | 本地通过 |
| 审核后的任务详情 · 另一账号裁决、读取失败或撤权 | task_detail_page.dart:39,80 进页失效，task_providers.dart 和 tasks_api.dart 限制旧版本写入，task_table_ui_test.dart:140–197 | 通过，模拟覆盖错误与驳回，真实双会话批准后复查标题和操作 |
| 红点 · 分页与清除、审核改派或换号 | entry_badges.dart、entry_badges_test.dart 及 TaskService.java:870，按实时路由过滤的 visible 全集统计，支持旧接口分页 | 通过，组件及 check_final_demo.py:253–286 实测分页、改派与裁决 |
| PC 入口 · 访问站点 | AdminEntryController.java 根路径转发，pom.xml 打包两页面 | 通过，实测根路径和管理页面响应一致，旧原型、资源和健康检查可访问 |
| 页签 · 切页与过期响应 | admin/core.js:246–317、admin/hr.js:324–346、check_admin_tabs.js | 通过，打包页签刷新、重试与迟到响应及 check_hr_drafts.js 复测 V-001 |

## Findings

### V-001: 人事档案单独编辑合同多行文本时切页丢失草稿

- Category: implementation
- Severity: medium
- Requirement: PC 默认入口与页签数据刷新 / 切页与过期响应，任务 4.3
- Evidence: admin.html:196,208 两个 textarea 原先被遗漏。现 admin/core.js:249–253 和 admin/hr.js:314–329 共用 hrContractFields，包含职责以外的多行合同字段。职责单独比较。
- Expected: 取消离开保留输入，确认放弃后重开无残留或误报。
- Actual: 本轮五种字段经两条离开路径均符合预期。
- Repair guidance: 已解决，保留浏览器回归。
- Acceptance checks: node backend/scripts/check_hr_drafts.js
- Repair status: verified-resolved
- Repair notes: V-001 已在隔离 Chrome 中复现。admin/core.js 与 admin/hr.js 共用合同控件选择器，切页检测和重开清理均覆盖多行文本，职责仍按原值比较。新增 backend/scripts/check_hr_drafts.js，以模拟接口加载真实管理页面。仓库根目录运行 node backend/scripts/check_hr_drafts.js，修复前工作内容与其他约定均跳过确认，修复后 5 个字段 × 2 个离开入口均通过，涵盖取消保留、放弃、重开无误报、普通输入、附件与职责。node --check 逐项检查 admin/*.js、backend/scripts/check_admin_tabs.js、backend/scripts/check_hr_drafts.js，git diff --check 和 OpenSpec 严格校验均通过。
- Reverification notes: 本轮独立执行 Chrome 回归并核对选择器、清理路径及打包资源。10 种组合均验证取消、确认、重开和干净离开。
