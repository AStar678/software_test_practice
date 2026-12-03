# hr-workspace Specification

## Purpose

让获授权的人事员工在电脑上维护员工补充档案、保存劳动合同和查看到期预警，同时沿用现有员工身份与组织资料，并保持独立管理员、普通员工和人事可读写的范围相互隔离。

## Requirements

### Requirement: A dedicated HR workspace in the PC console

`/admin.html` SHALL 使用同一登录入口并显式区分独立管理员账号名和员工手机号两种凭据，不跨类型回退。仅当前具备人事工作区权限的本公司有效员工可用员工身份进入 PC 人事区；独立管理员可通过自己的 PC 权限入口授予或撤销该权限，但不因此获得人事合同或附件的读写权。人事 SHALL 只加载人事页和本人改密，不获得组织调整、组织正式入离职、账号密码重置、任务历史、公司信息或通知管理权。独立管理员的原工作区与旧接口权限 SHALL 保持不变。人事在 Flutter SHALL 无人事入口，PC 人事权限也不授予客户与业务权限。

首登强制改密、会话撤销及账号停用门禁 SHALL 同等适用；未改密时、撤权或停用后 SHALL 拒绝人事数据请求，不向旧页面或迟到响应返回已失权内容。

#### Scenario: Separate console work by authenticated identity
- **WHEN** 获授权人事、普通员工和独立管理员分别进入同一 PC 入口
- **THEN** 人事只加载人事和本人改密入口，普通员工被拒绝进入控制台，管理员保留原管理入口并可管理人事访问但不能读取完整人事档案或合同；账号类型错误不回退

#### Scenario: Enforce first change and revoke HR access
- **WHEN** 首登待改密的人事尝试访问档案，之后合法登录的人事在浏览中被撤销权限并请求下载或提交保存
- **THEN** 待改密身份只能完成改密或退出，已撤权请求无法下载或保存，旧缓存不继续显示人事数据

### Requirement: Employee files built on current employee identities

人事 SHALL 可按姓名、部门和在职状态查询同公司员工（含离职员工），查看现有姓名、部门、团队、展示职位、入职日及在职状态，并维护独立的人事工作职责说明。正式人员字段 SHALL 内读、引用同一员工 ID，不复制维护或改写现有员工账号、姓名、登录手机号、入职日、组织位置和职位；部门和职位更改后应回读最新。人事目录及档案接口 SHALL 不返回登录手机号、普通员工私用邮箱或身份证号字段；人事备注与合同也不得出现在员工资料、任务、日志、统计或普通管理列表中。历史员工档案不因离职删除；保存补充资料 SHALL 版本校验并记录变更事实。

#### Scenario: Read updated organization information without expanding identity access
- **WHEN** 管理员完成员工调岗，人事刷新、修改工作职责说明并尝试提交对该员工登录号或职位的修改
- **THEN** 档案显示最新组织和职位，职责更新留痕，敏感字段不返回，修改正式字段被拒绝且不部分保存

### Requirement: Authorized contract records and private attachments

每位员工 SHALL 支持多份合同及续签历史。人事可登记合同标识、开始日、固定期限的截止日或无固定截止日、续签关系及归档材料；截止日不得早于开始日，续签只能引用同员工合同且不能形成循环。一份合同可附多份 PDF，并按合同查看或下载。历史 SHALL 不被新合同覆盖，信息更正或更换附件保留变更事实。并发、过期页面及重复提交 SHALL 不造成合同与文件部分生效或重复归档。

上传 SHALL 校验文件实际格式及大小；下载每次 SHALL 校验当前身份、同公司范围及目标合同权限，不以公开地址、可猜文件标识或历史链接授予权限。附件内容和身份敏感字段 SHALL 不进入普通日志、审计内容、通知、错误回包或幂等缓存。

#### Scenario: Preserve previous contract and downloadable material on renewal
- **WHEN** 人事为员工归档演示合同及 PDF 后另行登记续签
- **THEN** 两份合同的日期、关系和附件各自保留；有权人事可从各自合同读取，跨公司员工、独立管理员和已撤权旧会话无法直接下载

#### Scenario: Reject invalid or stale contract changes
- **WHEN** 人事上传非 PDF、超限文件，或提交无效期间、跨员工续签引用或旧版本编辑
- **THEN** 系统拒绝本次操作、给出可处理反馈，不产生可下载孤立文件，也不改动已归档资料

### Requirement: PC contract expiry reminders

PC 人事工作区 SHALL 提供可筛选的合同到期清单，按公司日期判断，默认提前 30 个自然日（部署可配置）；截止当天列为即将到期，次日进入已到期。首版 SHALL 在人事页内显示到期状态，不发 App、短信或邮件通知。无固定截止日、未生效或已离职员工的合同不报待办；已登记的合法续签覆盖原合同截止日次日时，原合同仍可查但不再重复提示待续签，无连续覆盖的空档不得被隐藏。

#### Scenario: Distinguish expiry boundaries and renewal coverage
- **WHEN** 公司今天为截止日前第 30 天、截止当天或截止次日，并分别登记无固定期合同、已离职员工合同、无缝续签和有空档的续签
- **THEN** 在职未覆盖的固定期合同前两种日期显示即将到期，截止次日显示已到期；无固定期、已离职及已连续覆盖的合同不提示，有空档的不静默移除

### Requirement: Synthetic HR demonstrations only

受控演示 SHALL 使用已有合成员工账号、合成合同及示例 PDF，覆盖临近到期、已到期、续签和无固定截止日。普通启动、升级和未明确要求的演示准备 SHALL 不创建或替换人事授权、合同、附件或现有员工资料。

#### Scenario: Prepare an isolated HR demonstration
- **WHEN** 显式准备二期合成演示，再刷新或重复准备，且另有普通库升级
- **THEN** 演示能切换独立管理员和有权人事，重复准备不覆盖已编辑记录，普通库升级不注入人事授权或合成档案
