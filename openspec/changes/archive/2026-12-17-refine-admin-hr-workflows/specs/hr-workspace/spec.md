## MODIFIED Requirements

### Requirement: Employee files built on current employee identities

人事 SHALL 可按姓名、部门和在职状态查询同公司员工（含离职员工），查看现有姓名、部门、团队、展示职位、入职日及在职状态，并维护独立的人事工作职责说明。正式人员字段 SHALL 内读、引用同一员工 ID，不复制维护或改写现有员工账号、姓名、登录手机号、入职日、组织位置和职位；部门和职位更改后应回读最新。人事目录及档案接口 SHALL 不返回登录手机号、普通员工私用邮箱或身份证号字段；人事备注与合同也不得出现在员工资料、任务、日志、统计或普通管理列表中。历史员工档案不因离职删除；保存补充资料 SHALL 版本校验并记录变更事实。

HR 搜索 SHALL 仅展示当前账号和最新筛选的结果。条件改变时停用旧行操作，失败提示重试。

#### Scenario: Read updated organization information without expanding identity access
- **WHEN** 管理员完成员工调岗，人事刷新、修改工作职责说明并尝试提交对该员工登录号或职位的修改
- **THEN** 档案显示最新组织和职位，职责更新留痕，敏感字段不返回。人事档案仅展示职位，旧的职位写入接口也拒绝请求。修改正式字段被拒绝且不部分保存

#### Scenario: 搜索乱序
- **WHEN** 先搜索张，再搜索张三，旧请求最后完成
- **THEN** 仅可操作张三的最新结果，旧错误也不覆盖当前状态

### Requirement: HR actions follow the displayed employee

人事档案 SHALL 始终将姓名、展示职位、工作职责、合同及对应操作绑定到同一员工。切换员工时，旧档案的迟到响应 SHALL 不覆盖新选择或恢复已离开的档案。保存工作职责和新建合同 SHALL 以提交时显示的员工为目标。保存完成后的刷新 SHALL 仅更新仍打开的同一份档案。

#### Scenario: Keep the selected employee when responses complete out of order
- **WHEN** 人事先打开甲再打开乙，乙的档案及合同先返回，甲的响应随后到达，然后人事保存职责或新建合同
- **THEN** 页面持续显示乙的资料与合同，每次操作只提交给乙

#### Scenario: Ignore a response after leaving the employee file
- **WHEN** 人事打开档案后返回列表、切换到其他人事页或退出，原请求才完成
- **THEN** 人事继续停留在当前页，旧档案及合同不会重新显示

### Requirement: PC contract expiry reminders

PC 人事工作区 SHALL 提供可筛选的合同到期清单，按公司日期判断，默认提前 30 个自然日（部署可配置）。截止当天列为即将到期，次日进入已到期。签署的协议调整合同期限时，系统 SHALL 按公司日期使用已生效的最新约定计算。到期清单 SHALL 在人事页展示，按现有配置保留自动短信及飞书提醒，不增加 App 或邮件通知。无固定截止日、未生效、已办理终止或已离职员工的合同不报待办。已登记的合法续签覆盖原合同有效截止日次日时，原合同仍可查且不重复提示待续签，无连续覆盖的空档不得被隐藏。

页面 SHALL 优先显示到期清单，按员工直达本人档案，过期显示已逾期天数，通知配置及发送记录收纳在清单之后。手动短信和飞书预览 SHALL 无发送副作用，确认渠道、范围、人数后才能入队。名单改变须重新确认，同一确认重试不得重复入队。

#### Scenario: Distinguish expiry boundaries and renewal coverage
- **WHEN** 公司今天为截止日前第 30 天、截止当天或截止次日，并分别登记无固定期合同、已离职员工合同、无缝续签和有空档的续签
- **THEN** 在职未覆盖的固定期合同前两种日期显示即将到期，截止次日显示已到期；无固定期、已离职及已连续覆盖的合同不提示，有空档的不静默移除

#### Scenario: Use the effective term and termination date
- **WHEN** 归档一份调整截止日的协议，或登记已生效的解除或终止
- **THEN** 系统在协议生效前使用原期限，生效后使用新期限，同时忽略已终止的合同

#### Scenario: 核对提醒
- **WHEN** HR 预览后取消，或名单变化后提交
- **THEN** 不新增发送任务，有变化时要求重新核对，成功时显示入队数并区分实际送达
