# Implementation Verification

- Change: clarify-contract-renewals-and-customer-details
- Schema: spec-driven
- Verdict: PASS
- Verified at: 2026-12-25T08:51:56+08:00
- Implementation roots: /Users/watuji/MyGitDev/software_test_practice
- Verified revision: d0c147cc2195873742f0df0614fc4ff1305beccd，含未提交修改和新增文件，详见快照。

## Summary

两项修复均经独立复验，V-001 与 V-002 已关闭。补录和续签的文档冲突在写入前被拒绝，同日协议在更正后继续决定期限和提醒。未发现待修偏差。本结论限定于记录的工作区快照。

## Verification Basis

| Path or scope | Revision / content fingerprint / file inventory |
| --- | --- |
| 本地规划和实施共用项目根目录 | verification-state.json，4059 个文件，SHA-256 `4ef54bf80a9ff258857527b20b5cddd179154c4071163d55a11aca881c7ab0ae` |
| 变更目录 | .openspec.yaml、proposal.md、design.md、tasks.md、specs/hr-workspace/spec.md、specs/customer-business-workspace/spec.md。status 与 instructions apply 返回 all_done，16/16 |
| 代码和测试 | admin.html、admin/、backend/、flutter/。Git 跟踪及非忽略新增文件均纳入。无额外 --exclude，脚本自动排除交接和验证文件，忽略的构建产物、临时库及外部 SDK 未计入 |

增量复验。旧快照 SHA-256 5e9f2167380c6b6c6de34f1d1b22896c451b88cf337c24392b365df8b3b149be 与原报告一致。对比返回 1，范围不变，仅 admin/hr.js、HrService.java、H 脚本及 B 的 Python 和 JS 脚本有修改。重建后端并重跑受影响的真实写入、浏览器和提醒链路，补跑 Flutter 选人和表单测试。CRM 服务、导入、配置、依赖与测试未变，修复没有触达 CRM 写入路径，复用上轮 C 和分析记录。以下命令从根目录执行，首个 compare 使用更新前的状态。前后 compare 返回 0，复制 after.json 后复核摘要一致。

```sh
S=.agents/skills/openspec-e13-verify-change/scripts/verification_snapshot.py
D=openspec/changes/clarify-contract-renewals-and-customer-details
T=$(mktemp -d)
python3 "$S" capture --root "$PWD" --output "$T/before.json"
python3 "$S" compare "$D/verification-state.json" "$T/before.json"
# 执行下表检查
python3 "$S" capture --root "$PWD" --output "$T/after.json"
python3 "$S" compare "$T/before.json" "$T/after.json"
```

## Apply Handoff Review

同目录 implementation-notes.md 的变更、根目录、基线提交及脏工作区与本次相符。交接中的 81 和 58 为修复前数量，现以独立复测为准。

- 1.1–1.5、2.1–2.3。ContractTimelineTest 验证终止裁剪未来协议，HR 隔离库覆盖分步缩小重叠、新增交集回滚、前件版本、并发、同键重放、撤权后合同读取及模拟网关领取。下载入口 HrService.java:471–481 每次鉴权并限定公司，撤权后直接下载未单独重放。同日协议和签署文件核对分别见已解决的 V-002 和 V-001。
- 3.1–4.3。复用 CRM 隔离库结果，本轮组件测试复核了字段校验、草稿、类型切换、刷新、撤权、窄屏收起、时间轴分页。未用实体机，未发送真实短信。
- 5.1–5.2。构建前确认 /tmp/renew-before.jar 已存在，复跑 baseline、upgrade、rollback、restore，验证原件摘要、事件、旧电话、日期与各版本提醒名单稳定。旧包确切提交未知。新 JAR 含 PC 静态资源，Chrome 测当前包。配套发布和刷新旧页面属于部署提醒，本轮未部署。

## Checks

| Command or inspection | Result | Notes |
| --- | --- | --- |
| `openspec validate clarify-contract-renewals-and-customer-details --type change --strict --json --no-interactive` | 通过 | 1/1，零问题 |
| `git diff --check`、`node --check admin/hr.js`、`node --check backend/scripts/check_apply_customer_business_hr_browser.js` | 通过 | 无诊断 |
| backend 下 `mvn -o -q -Dtest=ContractTimelineTest,HrContractPdfServiceTest,ContractSmsServiceTest test`、`mvn -o -q -DskipTests package`、`mvn -o test` | 通过 | 聚焦 16 项，全套 308 项，失败、错误、跳过均为 0 |
| H · backend 下 `HR_BASELINE_JAR=/tmp/renew-before.jar python3 scripts/check_apply_hr_onboarding_contracts.py` | 106/106 | 本机 MySQL 沙箱受限后获准隔离库复跑，含模拟短信及版本切换 |
| C · 上轮复用，backend 下 `python3 scripts/check_apply_simplify_store_crm_final.py` | 76/76 | 真实接口、商城重导和字段写入 |
| B · backend 下 `python3 scripts/check_apply_customer_business_hr_browser.py` | 71/71 | Chrome，部分竞态由脚本控制 |
| F · flutter 下 `flutter test --no-pub -r expanded test/features/assignee_picker_test.dart test/features/crm_workspace_test.dart test/features/task_form_test.dart` | 68/68 | 本轮联合运行，覆盖选人搜索、表单和详情。组件使用模拟后端 |
| 上轮复用，flutter 下 `flutter analyze --no-pub` | 退出 1 | 4 条 info 均在未改动的 integration_test/android_performance_test.dart:1,95,102 与 test_driver/android_performance_driver.dart:13，未见 CRM 诊断 |

## Requirement Coverage

以下按两份增量规格的要求和场景列示。Java 文件位于 backend/src/main/java/cn/pandora/ 的 hr 或 crm 包，Flutter 文件位于 flutter/lib/features/crm/。

| Requirement / scenario | Evidence | Result |
| --- | --- | --- |
| Authorized contract records and private attachments · Preserve previous contract and downloadable material on renewal / Preserve separate contract terms and privacy | HrController:112–136、HrService:471–481,543–583，H 双原件下载、独立工资、跨公司及失权读取，B 页面不含文件内容 | 归档隔离和授权路径有证据，直接下载拒绝仅静态核对。DOCX 一致性已通过 V-001 |
| Correct a record and archive contractual changes | admin/hr.js:508–560，HrService:308–453，B 先更正后协议，H 原件及事件保留 | 反向操作通过 H:201–235，补正关联及替换标记见 HrService:401–413 |
| Preserve employment records after departure | HrService:219–220,384–385，H 离职历史、终止材料 | 历史可查，操作限制符合。离职后再上传终止件未单独重放 |
| Reject invalid or stale contract changes | HrContractPdfService、HrContractPdfServiceTest、H 前件版本、缺失关联、重叠、不完整入职 | 已测拒绝路径通过，识别值与提交值冲突见 V-001 |
| 从员工合同办理续签 · 提前签署 / 有空档的续签 | admin/hr.js:368–428，HrService:148–243，ContractExpiry，H、B、ContractTimelineTest、ContractSmsServiceTest | 补录、分组、连续与空档、短信复核、切人和取消通过。跨年按区间单测及状态逻辑核对，未跨真实午夜。签署核对见 V-001 |
| 期限冲突与存量保护 · 截止日重叠与并发 / 未来变更 / 旧档案存在重叠 | HrService:162–190,272–305，ContractTimeline，H:440–502，B:164 起 | 同日拒绝、双提交一份、未来延长或无固定期回滚、旧重叠逐步消除通过。同日协议后更正见 V-002 |
| Customer profiles and generic business records · Review several sources and continue a follow-up / 名称和日志授权 | crm_customer_page.dart、crm_follow_up_timeline.dart，F 四区、联系人切换新增、任务预览和完成项、授权和空日志 | 组件通过 |
| Model a salon involving multiple companies / Summarize the store without double counting | C 退役数据检查、两订单累计及重复导入，F 退役入口和摘要 | 重导通过。补查 V56 迁移清退非商城授权并限制来源，CrmController 无旧来源写入路由，CrmService:287–288 只投影商城，摘要查询按 store 过滤。退役规则与客户数量无关，未另造双客户沙龙库 |
| Enforce field visibility in summaries / 额外信息的层次和交互 · 仅部分授权 | crm_store_summary.dart、crm_customer_page.dart:388,597–794，F:290,495,563 | 缺失、零、刷新、撤权、换客户及 320 宽大字体通过 |
| 在长详情末端收起 | crm_customer_page.dart:605–615，crm_follow_up_timeline.dart，F:290,3357,3551 | 两端操作、标题可见、分页和独立展开已测，F:3357 起明确验证折叠前后保留 10 条、再加载至 12 条；时间轴保活及按记录 ID 保存展开状态见 crm_follow_up_timeline.dart:109–132,238–264 |
| Choose business staff across teams | crm_customer_page.dart:537、app_router.dart:269、task_form_page.dart:179,597–619,758,1214、TaskController:155–159、TaskService:632–645，F | 分段验证通过。客户 ID 透传至普通表单，选人测试命中其他团队，提交测试断言唯一 POST 和幂等键，服务端按键创建。未另跑整段真机发布 |
| 客户及联系人联系方式格式 · 保存与纠错 / 联系人与旧数据 | crm_contact_validation.dart、crm_profile_dialog.dart、crm_customer_page.dart:892–902、CrmService:151–228,464–478，C、F | 双字段错误、类型切换、合法格式、旧值、清空、原子拒绝通过 |

## Findings

### V-001: 补录和续签可将与 DOCX 不符的期限或条款归档

- Category: implementation
- Severity: high
- Requirement: Authorized contract records and private attachments 要求与入职一致的 DOCX 识别核对。设计决策 1 要求以新签署件为准。
- Evidence (修复前): HrOnboardingService.java:122 调用 HrContractPdfService.requireMatching（383–410）。HrController.java:112–123 的档案路径进入 HrService.java:258–299，只解析文件，按表单写入期限，537–542 优先取表单条款。admin/hr.js:450–484 预览冲突仅写提示，保存未检查冲突。B:310–311 只断言识别回填。
- Expected: 已识别有效值与提交内容冲突时指明字段并停止写入，允许补填未识别项。
- Actual (修复前): 有效 DOCX 识别截止日后，改填另一个合法且不重叠的日期并勾选确认，提交路径没有比对该日期。期限和提醒可与原件不一致。
- Repair guidance: 补录与续签在服务端按实际提交文件复核合同字段及补充条款，PC 显示可处理的冲突，保留 PDF 手填。
- Acceptance checks: 在隔离库分别对补录、续签提交编号、日期或工资不符的 DOCX，验证 UI 和直接请求均拒绝且合同、附件、条款数量不变。修正后成功，PDF 回归通过。
- Repair status: verified-resolved
- Repair notes: 修复前隔离库补录和续签冲突请求均返回 200。HrService.java 复用 requireMatching 核对实际 DOCX，含漏传截止日。admin/hr.js 保存前复查识别值。backend/scripts/check_apply_hr_onboarding_contracts.py 新增直接请求、四表数量和纠错回读检查，check_apply_customer_business_hr_browser.{py,js} 新增补录及续签上传前拦截、纠错成功和 PDF 回归。backend 下 mvn -o -q -DskipTests package 成功，HR_BASELINE_JAR=/tmp/renew-before.jar python3 scripts/check_apply_hr_onboarding_contracts.py 106/106，python3 scripts/check_apply_customer_business_hr_browser.py 71/71，mvn -o test 308/308。根目录 node --check admin/hr.js 和 git diff --check 通过。
- Reverification notes: 本轮 HrService:272–278 对实际 DOCX 补齐截止日语义并调用 requireMatching，admin/hr.js:480–492 提交前复核。H:164–199 补录和续签各验证编号、起日、截止日、漏传截止日与工资冲突，均返回 409、字段提示无工资泄露、四表数量不变，修正后成功。B:319–350 验证上传前拦截、纠错各存一次及手填 PDF，全部通过。

### V-002: 仅更正编号会撤销与合同开始日同日起效的期限变更

- Category: implementation
- Severity: medium
- Requirement: Correct a record and archive contractual changes、从员工合同办理续签，设计决策 2 要求依据生效约定计算。
- Evidence (修复前): V49 迁移按合同和生效日唯一。HrService.java:369–372 允许协议与开始日同日，394–407 更新已有期限行。admin/hr.js:508–513 可只传编号和原因，HrService.java:313–315 从原合同读取未提交的截止日，330–335 无条件将其写回最早期限行。B:241–259 仅检查先更正再变更。
- Expected: 更正编号不改变已签协议的有效截止日、接续建议和到期提醒。
- Actual (修复前): 如原件从 1 月 1 日起至 12 月 31 日，同日起效协议改至次年 3 月 31 日，随后只改编号，唯一的首日期限行会被重写为 12 月 31 日。协议附件仍在，当前期限却已回退。
- Repair guidance: 分离登记字段更正与协议期限投影，确保未改期限时保留有效协议，涉及日期时复核实际约定和冲突。
- Acceptance checks: 依次归档同日延期或改无固定期限协议、只更正编号、回读详情与提醒名单，核对建议接续日、协议原件和事件，确认期限未回退。
- Repair status: verified-resolved
- Repair notes: 修复前隔离库只改编号后有效截止日从 2027-03-31 回退至 2026-11-30。HrService.java 仅在登记日期变化时维护期限，保留同日协议或终止版本，开始日提前时单独补入初始区间并复核冲突。backend/scripts/check_apply_hr_onboarding_contracts.py 覆盖同日延期及转无固定期后更正编号、截止日和开始日，核对详情、建议接续日、提醒、事件与协议下载。backend 下 HR_BASELINE_JAR=/tmp/renew-before.jar python3 scripts/check_apply_hr_onboarding_contracts.py 106/106，mvn -o test 308/308。证据见 backend/.runtime/renew-integration.json。
- Reverification notes: 本轮 HrService:336–371 仅日期变化时调整登记期限，保留已有协议或终止行。H:201–235 对延期与无固定期限两类先签协议再依次更正编号、截止日和提前开始日，逐次回读有效日期、续签建议、提醒名单、事件、原件并下载协议，全部通过。
