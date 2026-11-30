# Implementation Verification

- Change: `refine-task-workflows-and-employee-validation`
- Schema: `spec-driven`
- Verdict: PASS
- Verified at: 2026-11-30T19:43:47+08:00
- Implementation roots: `/Users/watuji/MyGitDev/software_test_practice` (backend, Flutter, and root Web files)
- Verified revision: `6ba263825db22fcc1e98dce245c200098d6bb10f`, dirty worktree

## Summary

主规格同步后的增量复验通过。同步只合入已验证的 4 条新增和 6 条修改，未改变验收要求或实现。八项发现均保持已关闭；组织调整仍不允许新增员工，独立入职不受影响。

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| 规划及实施根 | 同一 repo-local 根；读取 `proposal.md`、`design.md`、`tasks.md`、增量规格和相关主规格。13/13 已勾选，仅作定位。 |
| `verification-state.json` | SHA-256 `d1b71ae5fb1b246e6134bc5a9a8bc638b3452432ee50f4e2b2d639ba6c1b1490`；1,174 个文件，包含规划、源代码、测试、脚本、资源与配置。 |

增量复验：核实上轮状态 SHA-256 `5e03cc9ce0e6a90bcad13a35e523a7f99a343b3ae9cc885c20b593e09fc31d1a`，与当前输入比较，只有 `openspec/specs/pandora-requirements-aligned-prototype/spec.md` 修改，无增删。按上轮快照中的哈希确认同步前备份，逐条核对同步后的正文、场景、原有顺序及未涉及的内容；无新增验收行为，增量规格、实现、测试、夹具、依赖和运行配置的指纹未变，沿用上轮独立 Flutter 和真实 API/浏览器证据，不重复执行。前后均执行 `python3 .agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py capture --root "$PWD" --exclude 'audit/*' --output <temporary.json>`；同一脚本 `compare <before.json> <after.json>` 得到 `changed: false`。排除 `audit/*`（生成证据），忽略的依赖、构建产物和运行时目录由 Git inventory 排除，交接/报告/状态文件由脚本排除。上轮 32 项真实后端 Flutter 用例按默认配置跳过，不计为通过；变更的页面行为由实际 Flutter 页面和隔离 HTTP 夹具验证，服务端契约另有独立真实后端证据。

## Apply Handoff Review

`implementation-notes.md` 的变更名、repo 根、分支及 HEAD 与上轮实查一致，但早于末次实现修复且未记录当时脏树指纹。交接及修复备注只作核对线索；同步未改变任何提醒所涉实现，保留下列独立实测结论。

| Reminder | Disposition |
| --- | --- |
| 月历采用实测补偿，旧布局有限重试，极端跳变会丢失布局对象 | 上轮复跑的 14 个仓库手势测试及独立反例通过，覆盖零和近零纵差、常规锚定、跨月和收尾。两帧重试与锚月卸载未做触屏压力测试；不影响已验证的 V-005。 |
| 仅管理不应进入月历；保留因创始人、部门或团队职权获得的可见性 | 隔离接口确认员工的纯管理任务不进 `/tasks` 或 `/home`；`organizationVisible` 和 `TaskBatchReadTest` 验证独立角色可见性。详情仍可正常打开。 |
| 可用性只投影给无待审、已完成任务的当前管理人；缺失表示未检查 | `TaskService.detail` 的四项门禁和重开页面的缺失处理已核对；组件验证明确离职才标记并阻止提交，目前没有真实 Flutter 端到端的查询故障注入。 |
| 实际 API 的无岗位路径先被组织完整性门禁截获 | 已复现 `ORGANIZATION_MAPPING_INCOMPLETE`；`TaskReopenAssigneeTest` 另证负责人校验可产生 `ASSIGNEE_UNAVAILABLE`，两者不混作同一条证据。 |
| 合法编辑兼容未变化的旧姓名和手机号 | 沿用真实 API、Chrome、生命周期/登录实测。补充平面姓名的独立入职与资料 PATCH 边界通过（V-006）。 |
| 历史无法解析的人用中文占位，独立管理员使用 `admin_accounts` 解析 | 沿用 Chrome 人员占位及后端同组织管理员解析证据；跨时区、缺排期及未知字段与原文均已实测（V-003、V-004）。 |
| `/tasks` 不再靠仅管理关系进入月历；表单和正常详情保留入口 | 沿用真实 API 对三条路径的实测及上轮复跑的 Flutter 表单与详情；旧偏好不再参与失去置顶资格的任务分组（V-001）。 |
| 无数据库迁移 | Git 及快照检查确认迁移目录无修改。 |

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec validate refine-task-workflows-and-employee-validation --type change --strict --json --no-interactive` | PASS | 1 个变更，0 issues；组织调整入口与现行主规格一致。 |
| `openspec validate --specs --json` 与主规格逐条比对 | PASS | 2 份主规格有效；4 条新增、6 条修改与增量完全一致，Purpose 和其余 80 条需求未变。组织调整禁止新增与允许独立入职的条款一致。 |
| `mvn -o -B -ntp test package` | 沿用 PASS | `backend/`，259 项，无失败或跳过，JAR 打包完成；输入未变。 |
| `flutter test --no-pub --reporter expanded` | 沿用 PASS | `flutter/`，302 项通过，32 项真实 Flutter 后端用例跳过。 |
| `flutter analyze --no-pub` | 沿用 PASS | `flutter/`，无问题。 |
| `python3 scripts/check_apply_refine_task_workflows.py` | 沿用 PASS | 105/105，隔离 MySQL 9.7.4、真实无头 Chrome、验证过的 JAR；相关输入未变。 |
| `python3 scripts/check_employee_contracts_upgrade.py --skip-witness --only table` | 沿用 PASS | 172/172，覆盖超过 100 行、六项排序、全量查询、待审和旧置顶。旧 V31 升级 witness 不在范围。 |
| `python3 scripts/check_apply_offboarding.py` | 沿用 PASS | 108/108；公开组织调整命令拒绝 `newEmployees` 且无副作用，结构变更及独立入职仍成功。 |
| 扩展隔离 API 与 Node 页面函数探针 | 沿用 PASS | 保留资料 PATCH 的 U+20000 边界、标签维护权限、重开审批时人选离职拒绝及缺失排期的实测证据。 |
| `python3 scripts/check_apply_admin_employee_lifecycle.py`；`python3 scripts/check_apply_admin_login_phone.py`；`python3 backend/scripts/check_web_resources.py --repo . --jar backend/target/pandora-backend-0.1.0.jar` | 沿用 PASS | 110/110、18/18、15/15；涉及文件未变。 |
| `git diff --check` | PASS | 无空白告警。 |
| `flutter test --no-pub --reporter expanded test/features/task_table_ui_test.dart test/features/task_actions_web_parity_test.dart`（同时运行独立探针文件） | 沿用 PASS | 22 个仓库测试与 3 个独立探针通过。包括之前失败的定时转全天、末页删除回退及纯水平手势；普通关闭与进展保存回归通过。 |

## Requirement Coverage

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Current task manager / Identify the current manager after takeover | 正常详情真实 API、员工生命周期真实接管、`TaskParticipantSummaryTest` 与 Flutter `task_detail_layout_test.dart`；正常详情分别标注，创建来源和原指派保持，限制性入口无新写操作。 | PASS |
| Administrative history / Inspect dated and timed history without raw codes | 真实 API 检查原全天日期、定时 Instant、软删除、无联系方式/证件及普通员工拒绝；真实 Chrome 验证跨时区、人员占位、未知字段及原文；Node 覆盖排期缺值。 | PASS |
| Reopen / Reopen work formerly assigned to a departed employee；Revalidate selection after an employee leaves | Flutter 阻止已确认无效选择、保留其他人并允许替换；真实 API 覆盖非法人选、合法替换、保留原轮次；隔离探针以合法人选提交待审，模拟其离职后真实审批拒绝且不改任务；单测区分不可用。 | PASS |
| Employee fields / Validate new and changed employee fields；Preserve older login and unrelated edits | 真实 Chrome、API、生命周期及登录回归覆盖原子性、旧值、唯一性、会话及身份证号；U+20000 边界通过入职、资料 PATCH 和页面校验；公开组织结构接口拒绝入职字段，独立入职仍成功。 | PASS |
| Authorized task table / Browse the authorized spreadsheet on a narrow screen；Prioritize mobile columns；Simplify visible copy | 390×900 Flutter 测试覆盖名称固定、横纵滚动、列头排序、规定字段、负责人保序及隐藏指定说明；过渡 Web 的日历返回沿用上轮实测。 | PASS（详情写入后返回单列如下） |
| Authorized task table / Inspect effective data while review is pending；Open detail and return without losing context | 仍按有效版显示待审冻结，不泄露受限父任务。普通关闭保持筛选和页码；进展保存重读有效页，删除后按原筛选与排序回退；只调整排期保存后按同一查询重读第二页，显示新全天截止。 | PASS |
| Authorized task table / Exclude merely visible subordinate tasks；Personal table / Inspect a manager's task table；Server-side table / Separate creation provenance and normal visibility | `table()` 对正常可见集执行三个独立关系；真实 API 的多角色、已完成/未完成、移除管理关系、去重及分页，角色批读测试排掉仅组织可见项；仅管理仍可进入正式详情。 | PASS |
| Combined filters / Find a task created and assigned to oneself；Apply relation completion title and date together；Search beyond the first API page；Use company dates independently of device timezone；Find a managed task only in the appropriate relations | 真实契约覆盖全量搜索、公司日期/无效范围、完成待审、关系和分页；Flutter 筛选与过渡 Web 的证据保持有效；真实 API 确认仅管理任务不进月历和首页，旧置顶不使其进入置顶组。 | PASS |
| Personal table and tag maintenance / Reject tag maintenance without removing task colors | `tags_ui_test.dart` 检查角色入口，日历测试覆盖标签样式；真实 API 确认非创始人不能新建、修改或删除标签，仍能读取颜色，创始人可维护。 | PASS |
| Server-side table / Sort Chinese and mixed titles consistently；Search and pin beyond the first backend pages；Preserve effective data during review；Revalidate cached pins and query permissions | `TaskTableCollationTest`、172 项真实表单契约及过渡 Web 防旧响应逻辑；105 项流程夹具包括保留管理权时的失效置顶反例，以及跨页顺序与行标记。 | PASS |
| Flutter approvals / Compare only changes；Show initial proposal；Identify a completion application | `approvals_ui_test.dart` 复跑各种类型、状态、无 diff、无旧版、申请人、旧审核人和只读入口；后端 `approval()` 的比较投影和 `records.kind=complete` 已追踪，未扩充接口权限。 | PASS |
| Flutter calendar / Read status without confusing it with a pending schedule proposal；Adjust density without navigating or changing data；Keep the touched week anchored near a month boundary | `calendar_status_style_test.dart`、14 项 pinch 用例及上轮独立探针均通过；零和近零纵差下水平拉开不缩放，纵向增量连续生效，跨月、锚点、取消、`+N` 和无写请求保持。 | PASS |

## Findings

### V-001: 失去置顶资格的仅管理任务仍排在置顶组

- Category: implementation
- Severity: medium
- Requirement: Server-side personal task table query / Revalidate cached pins；Combined task table filters / Find a managed task only in the appropriate relations。
- Evidence: `backend/src/main/java/cn/pandora/task/TaskService.java:164` 按原始偏好分组；同文件 `:2333` 则按实时资格与偏好共同返回 `tablePinned`。真实夹具分别创建 `A normal` 与 `Z formerly assigned` 由同一员工管理，使其在负责 `Z` 时通过 `PUT /tasks/{id}/table-pin` 置顶，再移除该员工执行指派但保留管理关系。
- Expected: 两行都没有置顶资格时，`relation=managed&sort=title&direction=asc` 应按 A、Z 排序。
- Actual: 返回 Z、A，且两行均为 `tablePinned=false`、`canTablePin=false`。
- Repair guidance: 分组应使用与行投影相同的实时有效置顶判定，保留仅管理行而不授予置顶资格。
- Acceptance checks: 重跑真实夹具，检查关系变化后的单页及跨页顺序与行标记一致。
- Repair status: verified-resolved
- Repair notes: `backend/src/main/java/cn/pandora/task/TaskService.java`：`table()` 的置顶分组改为同时要求实时 `canTablePin` 与已存偏好，与行投影 `tablePinned/canTablePin` 使用同一判定，仅管理行保留但不进入置顶组。`backend/scripts/check_apply_refine_task_workflows.py` 新增真实夹具：同一员工先以负责人身份 `PUT /tasks/Z/table-pin`，再删除其执行指派并保留管理关系，断言 `relation=managed&sort=title&direction=asc` 返回 A、Z 且两行 `tablePinned=false`、`canTablePin=false`，单页与 `limit=2` 分页序列一致。运行 `python3 scripts/check_apply_refine_task_workflows.py`（105/105，含新增 2 项）、`mvn -o -B -ntp test`（259 项）、`python3 scripts/check_employee_contracts_upgrade.py --skip-witness --only table`（172/172，含旧置顶不复权用例）均通过。

- Reverification notes: 真实 MySQL/API 夹具重建置顶后移除指派的前置条件，保留管理任务，且单页 A、Z 顺序、跨页拼接与行标记一致。

### V-002: Flutter 负责人列混入管理人和审核人

- Category: implementation
- Severity: high
- Requirement: Authorized task table page / 有序负责人；Current task manager / 执行指派与管理权独立。
- Evidence: `flutter/lib/features/tasks/presentation/task_table_page.dart:483` 按 `participants` 拼接；`backend/src/main/java/cn/pandora/task/TaskService.java:2350` 给参与者增加当前管理人，并包含创建人和审核人。真实 `/tasks/table` 反例只指派 `alpha-two-employee`，参与者载荷还含 `alpha-one-employee`、`alpha-one-head`、`founder`。
- Expected: 负责人列按 `assigneeIds` 原序显示姓名，不能把参与者摘要当作指派。
- Actual: Flutter 会把四人列为负责人，且显示顺序来自参与者摘要。旧列已读取整个摘要，本次新增管理人投影直接扩大了错误显示。
- Repair guidance: 按有效 `assigneeIds` 查人名并保序，保留独立的管理关系和正常详情投影。
- Acceptance checks: Flutter 使用真实契约形状的夹具，断言单个/多位负责人姓名及顺序，且不含管理人、创建人或审核人（除非他们确为负责人）。
- Repair status: verified-resolved
- Repair notes: `flutter/lib/features/tasks/presentation/task_table_page.dart`：负责人列改为按 `task.assigneeIds` 原序从参与者投影取姓名，缺失显示「未知人员」，不再把 `participants`（含当前管理人/创建人/审核人）整体当作指派。`flutter/test/features/task_table_ui_test.dart` 新增夹具：`assigneeIds=['u2','u1']`、participants 还含管理人/创建人 u3，断言单元格恰为「柏拉图、亚里士多德」，u3 只出现在原创建者列。`flutter test --no-pub --reporter compact`（298 通过、32 跳过）与 `flutter analyze --no-pub`（无问题）通过。

- Reverification notes: Flutter 全套重跑中，`task_table_ui_test.dart:316` 确认两位负责人的顺序与 `assigneeIds` 一致，额外管理/创建人不混入；当前渲染按 ID 映射姓名。

### V-003: 管理端历史定时排期使用浏览器时区

- Category: implementation
- Severity: medium
- Requirement: Readable administrative task history values / Inspect dated and timed history without raw codes。
- Evidence: `admin.html:704` 的格式化未指定 `timeZone`，`admin.html:728` 的历史排期直接调用它；`backend/src/main/java/cn/pandora/common/Db.java:21` 将时间输出为 UTC Instant。
- Expected: 对 `Asia/Shanghai` 公司，输入 `2026-11-30T01:00:00Z` 至 `2026-11-30T10:00:00Z` 总显示公司当地 11 月 30 日 09:00 至 18:00。
- Actual: Node 执行现有 `scheduleText`，上海时区得到上述正确值；`America/Los_Angeles` 得到 `2026/11/29 17:00:00 — 2026/11/30 02:00:00`，日期也错误。现有 Chrome 检查只匹配时间格式，不验证公司时区。
- Repair guidance: 使管理员历史定时版本及相关结构化起止时间按服务端权威公司时区格式化；原存储全天日期仍原样展示。
- Acceptance checks: 在不同时区的浏览器打开同一历史，断言端点与日期一致；同时保留缺值和全天用例。
- Repair status: verified-resolved
- Repair notes: `admin.html`：新增 `companyTimeZone()` 读取 `state.structure.organization.timeZone`（服务端 `GET /admin/organization` 的权威公司时区），`formatTime(value, zone)` 显式传入 `timeZone`，`scheduleText`、`structuredValue`、`entryValues` 均按该时区格式化定时起止；原存储全天日期仍原样展示。`backend/scripts/check_apply_refine_task_workflows_browser.js` 在真实 Chrome 中先断言公司时区端点，再以 CDP `Emulation.setTimezoneOverride` 切到 `America/Los_Angeles` 重开同一历史，断言定时端点与全天日期不变；Node VM 以 `TZ=America/Los_Angeles` 运行页面 `scheduleText` 仍为 `2026/11/30 09:00:00 — 2026/11/30 18:00:00`。`python3 scripts/check_apply_refine_task_workflows.py` 105/105 通过。

- Reverification notes: 同一真实历史在 Chrome 切到 `America/Los_Angeles` 后仍显示 `Asia/Shanghai` 的精确起止时间和相同全天日期。Node 执行实际 `scheduleText` 确认全天和定时的部分或全部缺值均有中文占位。

### V-004: 未知历史结构化值被原样显示

- Category: implementation
- Severity: medium
- Requirement: Readable administrative task history values / 未知内部值使用可读占位、业务原文原样保留。
- Evidence: `admin.html:743` 至 `:755` 的 `structuredValue` 最终无条件返回 `text`，且 `entryValues` 把普通历史条目的原值交给它；表结构允许旧记录含未识别的 `field_name`。Node VM 运行页面实际函数 `structuredValue('legacyField', 'legacy_internal_enum', {}, [])` 返回 `legacy_internal_enum`。
- Expected: 未识别的结构化字段前后值使用中文占位，已知正文栏的同名原文仍显示原样。
- Actual: 字段名虽可显示「其他字段」，原始内部值仍进入历史详情；现有浏览器检查只枚举了已知代码。
- Repair guidance: 按字段语义区分业务原文与未知结构化值，而非统一替换文本。
- Acceptance checks: 在历史中同时放入未知结构化值和字面相同的评论或描述，Chrome 断言仅后者保留原文。
- Repair status: verified-resolved
- Repair notes: `admin.html`：`structuredValue` 增加 `FREE_TEXT_FIELDS`（title/description/acceptanceCriteria/progressNote/deleteReason/exemptionReason）白名单，业务正文原样返回；已知结构化字段继续翻译；未识别的字段统一返回中文「未知字段值」，不再回显旧内部值。夹具在历史中同时写入 `fieldName=legacyField` 的 `legacy_internal_enum` 与同字面 `description` 前后值；真实 Chrome 断言未知字段行前后值为「未知字段值」且不含该字面，说明行保留 `legacy_internal_enum` 与原文。`python3 scripts/check_apply_refine_task_workflows.py` 105/105 通过。

- Reverification notes: 新打包页面在 Chrome 显示「其他字段」及两个「未知字段值」，相同原文在说明行保持不变；Node 单独执行当前 `structuredValue` 得到同样结果。

### V-005: 纯水平起手仍改变月历周高

- Category: implementation
- Severity: medium
- Requirement: Flutter calendar task indicators and pinch density；`design.md` 决策 6 与任务 6.1。
- Evidence: `flutter/lib/features/schedule/presentation/task_calendar_page.dart:1233` 在起手纵差小于 1 逻辑像素时选用直线距离。本轮用 `calendar_pinch_test.dart` 的 `pumpDense` 与周高测量辅助函数，在 `2026-12-07` 日头高度处，以 `(195 ± 40, y)` 落指，双指各向外水平移动 20 逻辑像素并等待补偿帧；中心不动，纵差一直为 0。
- Expected: 纵向间距和中心固定时，水平分离不改变周高；斜向运动中的纵差改变仍连续响应。
- Actual: 横距从 80 变为 120，实测周行高度从 91.67 增至 134.67 逻辑像素，偏差 43。已有回归起手纵差为 80，不能覆盖此退化分支。
- Repair guidance: 按已确定的连续纵向度量驱动高度，并保留实测周内位置、滚动边界和取消行为。
- Acceptance checks: 零及近零纵差起手的水平分离不改变周高，入手后发生纵向变化时仍按纵向间距连续调整；保留现有非零纵差、斜向、跨月、移动中心和释放测试。
- Repair status: verified-resolved
- Repair notes: `flutter/lib/features/schedule/presentation/task_calendar_page.dart` 仅按纵差增量调整周高，以最小参考间距限制近零起手的灵敏度；保留周内锚点、滚动边界和结束处理。`flutter/test/features/calendar_pinch_test.dart` 新增 0 和 0.5 逻辑像素起手回归，修复前横向拉开均使周高增长约 43 像素，修复后周高不变，随后的等量纵差增量连续生效，释放不偏移。`flutter test --no-pub --reporter expanded test/features/calendar_pinch_test.dart test/features/task_table_ui_test.dart` 26 通过，含既有斜向、跨月、移动中心、释放和取消回归；完整 `flutter test --no-pub --reporter expanded` 301 通过、32 跳过，`flutter analyze --no-pub` 无问题。

- Reverification notes: 未改断言复跑上轮独立探针，横距 80→120、纵差为 0 时周高保持在 0.5 逻辑像素容差内。仓库 0.0 和 0.5 起手回归确认纯横移不缩放，随后两次等量纵差增量响应一致；斜向、跨月、移动中心、取消和释放回归通过。

### V-006: 姓名长度把补充平面汉字算成两个字

- Category: implementation
- Severity: medium
- Requirement: Employee name and login phone write validation / 姓名只含汉字或英文字母且沿用现有长度限制。
- Evidence: 旧通用规则 `backend/src/main/java/cn/pandora/admin/OrganizationService.java:521` 用 `codePointCount`，新校验 `backend/src/main/java/cn/pandora/admin/EmployeeProfileFields.java:27` 和 `admin.html:425` 用 UTF-16 长度。在隔离 API 以 51 个 `U+20000` 汉字更正员工姓名，实测 `400 姓名最多100字`。
- Expected: 51 个汉字满足现行 100 字上限；大于上限才拒绝。
- Actual: 51 个汉字被计算为 102 个 UTF-16 单元，在前后端均被拒绝。
- Repair guidance: 按原有字符计数口径保留长度限制，前后端一致，不改变旧值兼容。
- Acceptance checks: 对补充平面汉字分别验证 51、100、101 个字符，并复跑普通旧值与原子拒绝回归。
- Repair status: verified-resolved
- Repair notes: `backend/src/main/java/cn/pandora/admin/EmployeeProfileFields.java` 的长度校验改用 `codePointCount`，与旧通用规则的字符口径一致；`admin.html` 的 `employeeNameFieldError` 改用 `Array.from(text).length` 计数码点。`backend/src/test/java/cn/pandora/admin/EmployeeProfileFieldsTest.java` 新增 U+20000 的 51/100/101 字符用例；集成脚本对补充平面汉字 51、100 字符入职成功、101 字符原子拒绝（400，无部分写入）；真实 Chrome 断言页面字段规则 100 字符通过、101 字符提示「最多100字」。`mvn -o -B -ntp test` 259 通过，`python3 scripts/check_apply_refine_task_workflows.py` 105/105 通过。

- Reverification notes: 真实入职端点和资料 `PATCH /admin/employees/{id}` 均接受 51、100 个 U+20000，拒绝 101；PATCH 拒绝后姓名及行版本不变。Chrome 字段边界与普通旧值兼容回归通过。

### V-007: 组织调整是否允许新增员工存在规范冲突

- Category: planning
- Severity: medium
- Requirement: 增量 Employee name and login phone write validation /「组织调整新增员工」；主规格 Organization and administration / 组织调整排除入职。
- Evidence: 增量与任务 5.1 写出独立入职和组织调整新增两个路径；`openspec/specs/pandora-requirements-aligned-prototype/spec.md:1080` 明文禁止组织调整页面/保存接口接受入职。`backend/src/main/java/cn/pandora/admin/OrganizationPlans.java:50` 仅允许结构字段；内部 `save` 受独立入职复用，不是外部新增入口。
- Expected: 明确该措辞指内部共享写入，还是确实修改公开契约和界面。
- Actual: 当前对外只提供独立入职，内部复用格式校验；增量未修改主规格的禁止条款，也未指明仅指内部实现。
- Repair guidance: 先在规划模型中明确入口边界，不推定应该开放组织调整入职。
- Acceptance checks: 增量、主规范受影响条款、设计和任务一致声明入口及授权，再对决定后的对外行为复验。
- Repair status: verified-resolved
- Reverification notes: 产品确认组织调整不允许新增员工；四份规划与主规格对齐。`check_apply_offboarding.py` 真实接口实测 `POST /admin/organization-plans` 拒绝含 `newEmployees` 的请求且不写入或变更组织版本，纯结构保存及独立入职均成功。

### V-008: Flutter 只调整排期后返回表单仍显示旧排期

- Category: implementation
- Severity: high
- Requirement: Authorized task table page / Open detail and return without losing context；成功写入后按当前有效数据重算，保留条件和可用页码。
- Evidence: 修复前仅普通编辑发送表单刷新信号，详情→仅调整排期→返回表单的独立控件探针可复现旧截止。本轮 `flutter/lib/features/tasks/presentation/task_form_page.dart:558` 在现有任务编辑的成功共用路径发送信号，`flutter/test/features/task_table_ui_test.dart:705` 以真实三页导航、带 `ETag` 的隔离 HTTP 夹具验证回表。
- Expected: 保留查询条件及可用页码，成功保存后表单读取最新有效排期；普通关闭保持浏览位置。
- Actual: 复跑时仅调整排期保存后回表的 `GET /tasks/table` 增至 2 次，第二次保留上一查询的关系、完成状态、搜索、降序、偏移 50；页码仍为第 2 页，新截止显示 `2026-11-11（全天）`，旧定时截止消失。
- Repair guidance: 确保只调整排期的成功路径也能向表单传递写入信号，保留普通关闭、进展保存、删除后失效页回退的行为。
- Acceptance checks: 从表单进入只允许改排期的任务，保存定时转全天，再经详情返回；验证按原查询重读并显示新有效排期。保留已有普通关闭、进展保存和末页删除回归。
- Repair status: verified-resolved
- Repair notes: `flutter/lib/features/tasks/presentation/task_form_page.dart` 将表单刷新信号移至现有任务编辑的共用成功路径，覆盖普通编辑及仅调整排期，不改变新建、取消或失败行为。`flutter/test/features/task_table_ui_test.dart` 新增真实表单→详情→编辑三页回归：在第二页将定时转为全天并直接生效。修复前详情已显示全天但表单仍只有一次读取；修复后回到表单按原查询（含筛选、降序、偏移 50）重读，保留第二页并用全天截止取代旧定时截止。`flutter test --no-pub --reporter expanded test/features/task_table_ui_test.dart test/features/task_actions_web_parity_test.dart` 22 通过，含普通关闭、进展保存和末页删除回退；完整 `flutter test --no-pub --reporter expanded` 302 通过、32 跳过，`flutter analyze --no-pub` 无问题。
- Reverification notes: 上轮失败的独立排期探针未改断言复跑通过；仓库用例额外确认原查询和有效第二页保持。进展更新保留有效第二页、末页唯一行删除按 `50 → 0` 回退并持久化，以及普通关闭不重查，均在本轮复跑通过。
