# Implementation Notes

- 变更 `clarify-contract-renewals-and-customer-details`，流程 `spec-driven`，本地 OpenSpec。
- 项目根目录 `/Users/watuji/MyGitDev/software_test_practice`，涉及根目录 PC 资源、`backend/` 和 `flutter/`。
- 更新于 2026-12-25T08:37:33+08:00。Git 基线 `d0c147cc2195873742f0df0614fc4ff1305beccd`，工作区有未提交修改及新增文件。变更目录在本次开始前已未跟踪。
- 本次完成 16/16，待独立验证。

## 实现与场景

| 任务 | 实现和测试 | 关键决定 |
| --- | --- | --- |
| 1.1–1.3 | `backend/src/main/java/cn/pandora/hr/{ContractTimeline,HrService,HrController}.java`，同包测试 `ContractTimelineTest`，`backend/scripts/check_apply_hr_onboarding_contracts.py` | 按生效日切分闭区间，最早终止日裁剪所有版本。员工、合同、期限顺序锁定，事务内校验结果。重叠修复比较合同对和交集日期。续签传 renewalOfContractId 和 renewalOfRowVersion。幂等结果只缓存合同 ID，重放时鉴权并读取该合同最新详情。 |
| 1.4–1.5 | 同包 HrService、ContractExpiry、ContractSmsServiceTest 和上述隔离库脚本 | 按公司日期输出状态、未来版本、关系和可用操作。到期清单、预览和发送前复核只对唯一且覆盖次日的连续后件消除提醒。模拟网关从隔离库领取，未发送短信。 |
| 2.1–2.3 | `admin.html`、`admin/hr.js`、`admin/core.js`、`backend/scripts/check_apply_customer_business_hr_browser.{py,js}` | PC 档案按当期、待生效、历史分组。最近到期可直接办理。续签绑定前件，选择文件和取消使旧预览失效。浏览器模拟冲突、并发错误及撤权，真实并发和原件下载在接口脚本覆盖。 |
| 3.1–3.3 | `backend/src/main/java/cn/pandora/crm/CrmService.java`、`backend/scripts/check_apply_simplify_store_crm_final.py`、`flutter/lib/features/crm/{crm_contact_validation,crm_profile_dialog,crm_workspace_page,crm_customer_page}.dart` | 新增、更新共用校验。未修改旧值跳过，空白清除。企业省略个人字段，切换保留草稿。弹窗等待写入，INVALID_PHONE 和 INVALID_EMAIL 映射到输入框。 |
| 4.1–4.3 | 同目录 `crm_customer_page.dart`、`crm_follow_up_timeline.dart`，3、4 组共用 `flutter/test/features/crm_workspace_test.dart` | 展示只用 crmVisibleStoreSummary。会话和客户限定展开状态。底部收起后校验页面再定位标题，时间轴保活。覆盖摘要、缺失和零、权限变更、换客户、长列表及 5+5+2 分页。 |
| 5.1–5.2 | 上述隔离库、浏览器和 Flutter 测试 | 含历史重叠、异常电话、合同事件及附件的同一临时库切换旧包、新包、旧包、新包。对比原件内容摘要、事件、日期、电话和到期名单。PC 资源随 JAR 切换。无需数据重写。 |

## 本次检查

使用 Java 21、项目本地 MySQL、Chrome、Node 和 Flutter SDK。脚本创建独立随机库。首次构建前从根目录运行 `cp backend/target/pandora-backend-0.1.0.jar /tmp/renew-before.jar` 保存已有本机包，旧包来源提交未单独核实。以下均为本次工作区结果。

| 工作目录 | 命令 | 结果与证据 |
| --- | --- | --- |
| backend | `./scripts/start-db.sh` | 启动本机项目 MySQL，端口 13306。 |
| backend | `mvn -q -Dtest=ContractTimelineTest test`、`mvn -q -Dtest=ContractSmsServiceTest,ContractTimelineTest package` | 通过，见 target/surefire-reports。 |
| backend | `mvn test`、`mvn -q -DskipTests package` | 308 项通过，0 跳过。打包包含 PC 资源。 |
| backend | `HR_BASELINE_JAR=/tmp/renew-before.jar python3 scripts/check_apply_hr_onboarding_contracts.py` | 81 项通过，见 .runtime/renew-integration.json。 |
| backend | `python3 scripts/check_apply_customer_business_hr_browser.py` | 58 项通过，见 .runtime/hr-browser.json。Chrome 检查了档案、续签默认次日、两天空档、取消、识别、迟到响应和撤权。 |
| backend | `python3 scripts/check_apply_simplify_store_crm_final.py` | 76 项通过，见 .runtime/renew-crm.json。覆盖商城重导、授权、客户和联系人读写。 |
| flutter | `flutter test test/features/crm_workspace_test.dart`、`flutter test --no-pub test/features/crm_workspace_test.dart` | 57 项通过，见 /tmp/renew-final-test.log。320 逻辑像素、1.6 倍文字下核对金额、长备注、商品和两端收起，底部收起后标题可点击。 |
| flutter | `/opt/homebrew/share/flutter/bin/cache/dart-sdk/bin/dart analyze lib/features/crm test/features/crm_workspace_test.dart` | No issues found! |
| flutter | `flutter analyze`、`flutter analyze --no-pub` | 非零退出。修复本次 CRM 提示后仅余 4 条已有 info，位于 integration_test/android_performance_test.dart 和 test_driver/android_performance_driver.dart，见 /tmp/renew-final-analyze.log。 |
| 项目根目录 | `node --check admin/hr.js`、`node --check backend/scripts/check_apply_customer_business_hr_browser.js`、`git diff --check`、`openspec validate clarify-contract-renewals-and-customer-details --strict` | 通过。 |

初次运行时本机数据库未启动，沙箱还阻止了本地套接字和 Flutter 缓存更新。启动项目库并获准在沙箱外运行相应检查后重试。首次离职夹具遗漏岗位和主体停用，Chrome 初次遇到离开确认框和目录刷新竞态。修正夹具、确认操作和刷新等待后复测。Flutter 自动调整的依赖锁文件已还原。

## 独立验证提醒

- 复测前先保留旧 JAR，再构建新包。若未设置 HR_BASELINE_JAR，脚本不会切换版本。旧包由本机已有构建提供，临时文件和 .runtime 证据均未提交。
- 重点核查已签未来协议与终止交错、冲突缩小和新增冲突的区分、前件版本及同键重放、失权后材料访问、待发送短信复核。PC 和后端应配套发布并刷新旧页面。
- Flutter 在组件环境验收，未使用实体手机。复查轮询、长列表底部收起和字段撤权。实际短信通道未接入。
