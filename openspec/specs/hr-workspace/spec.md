# hr-workspace Specification

## Purpose

让获授权的人事员工在电脑上维护员工补充档案、保存劳动合同和查看到期预警，同时沿用现有员工身份与组织资料，并保持独立管理员、普通员工和人事可读写的范围相互隔离。

## Requirements

### Requirement: Import a labor contract during onboarding

办理入职页面 SHALL 提供版本化的可填写 PDF 劳动合同模板。模板 SHALL 包含用人单位、劳动者、合同期限、工作内容和地点、工时和休息休假、劳动报酬、社会保险、劳动保护及双方签署项。导入 SHALL 按模板读取姓名、身份证号、登录手机号、实际入职日、合同编号、固定或无固定期限及合同起止日，将识别结果填入本次办理表单。实际入职日与合同开始日 SHALL 独立处理。组织身份、部门、团队和展示职位 SHALL 由有权办理人从现有组织选择。

提交前 SHALL 明确要求人工核对员工资料和已签合同。无法读取的字段 SHALL 允许手填，已识别的有效字段与提交值或归档文件不一致时 SHALL 指明冲突并要求重新核对。系统 SHALL 支持在同一流程手填并上传已签扫描 PDF，且要求相同的人工确认和字段校验。损坏、超限或实际格式不符的文件 SHALL 提示更换。解析、预览与取消 SHALL 无正式写入。预览解析结果和待归档文件只在当前授权办理中使用，不得出现在人事目录、普通员工投影、日志、通知、公共错误或幂等响应缓存。取消、退出、失权或成功后 SHALL 清除办理页面中的预览和录入数据。

#### Scenario: Prefill and review a supported contract
- **WHEN** 办理人导入有效模板，实际入职日与合同开始日不同，并核对后选择组织位置提交
- **THEN** 对应值分别回填，员工和合同各保存自己的日期，签署原件关联到创建的员工

#### Scenario: Complete onboarding with a signed scan
- **WHEN** 办理人上传有效扫描 PDF，并手填、核对和确认身份、合同及组织资料
- **THEN** 页面提供与模板导入相同的确认入口，提交应用同等校验；缺签署件、资料缺项或未确认签署状态均不能完成

#### Scenario: Handle mismatches, invalid documents and cancelled previews
- **WHEN** 识别结果与提交资料不一致、预览后换文件、上传损坏或超限文件，或取消办理
- **THEN** 系统指出需核对或更换的文件和字段，失效的预览不能被提交；档案、账号、组织与下载列表均无新增项

### Requirement: Establish the first authorized HR employee

没有有效授权人事的公司 SHALL 允许本公司独立管理员办理首位人事入职。该入口 SHALL 使用同一合同导入、核对和签署件归档规则，并将新员工、组织位置、首份合同和人事授权原子保存。有效授权 SHALL 同时要求员工及登录账号有效、组织身份合法和授权有效。尚未完成首登改密的已授权员工 SHALL 计入有效授权。管理员在该入口仅可处理本次文件及办理数据，正式归档后由授权人事查询、下载和维护。

独立管理员 SHALL 保有给现有员工授权和撤权的入口。选择在职现有员工担任首位人事 SHALL 复用其账号、组织位置和合同档案。已有有效授权人事时首位人事入口 SHALL 不可用。授权、撤权、停用及并发提交 SHALL 在服务端按公司复核，避免使用过期页面或并发提交连续创建多名首位人事。

#### Scenario: Onboard the first authorized HR employee
- **WHEN** 暂无有效授权人事的公司中，管理员使用有效合同完成首位人事入职
- **THEN** 新员工、合同和授权同时保存，员工改密后可进入人事工作区，独立管理员不能用档案接口读回这份签署件

#### Scenario: Grant an existing employee and reject a concurrent bootstrap
- **WHEN** 管理员为已有员工授予人事权限，或同公司两个首位人事请求并发
- **THEN** 已有员工继续使用原账号和档案，首位人事提交至多成功一次；已有有效人事时旧页面提交被拒绝且未建号


### Requirement: A dedicated HR workspace in the PC console

`/admin.html` SHALL 使用同一登录入口并显式区分独立管理员账号名和员工手机号两种凭据，不跨类型回退。仅当前具备人事工作区权限的本公司有效员工可用员工身份进入 PC 人事区。人事 SHALL 从工作区办理授权范围内的入职、既有离职交接、档案与合同操作以及本人改密。组织调整、普通账号密码重置、任务历史、公司信息和通知管理继续由独立管理员办理。独立管理员 SHALL 可授予或撤销人事权限，并仅在首位人事或符合创始人初始化条件时办理带合同的新增员工；管理身份不授予人事合同查询、下载或维护权。人事在 Flutter SHALL 无人事入口，PC 人事权限也不授予客户与业务权限。

首登强制改密、会话撤销及账号停用门禁 SHALL 同等适用；未改密时、撤权或停用后 SHALL 拒绝人事数据请求，不向旧页面或迟到响应返回已失权内容。

#### Scenario: Separate console work by authenticated identity
- **WHEN** 获授权人事、普通员工和独立管理员分别进入同一 PC 入口
- **THEN** 人事从人事区办理日常入职及获授权的工作，普通员工无法进入管理端，管理员可管理人事授权和符合条件的初始化且无法读取人事合同档案；账号类型错误不回退

#### Scenario: Enforce first change and revoke HR access
- **WHEN** 首登待改密的人事尝试访问档案，之后合法登录的人事在浏览中被撤销权限并请求下载、预览合同或提交保存
- **THEN** 待改密身份只能完成改密或退出，撤权后相关请求被拒绝，旧缓存和迟到响应不继续显示人事数据

### Requirement: Employee files built on current employee identities

人事 SHALL 可按姓名、部门和在职状态查询同公司员工（含离职员工），查看现有姓名、部门、团队、展示职位、入职日及在职状态，并维护独立的人事工作职责说明。正式人员字段 SHALL 内读、引用同一员工 ID，不复制维护或改写现有员工账号、姓名、登录手机号、入职日、组织位置和职位；部门和职位更改后应回读最新。人事目录及档案接口 SHALL 不返回登录手机号、普通员工私用邮箱或身份证号字段；人事备注与合同也不得出现在员工资料、任务、日志、统计或普通管理列表中。历史员工档案不因离职删除；保存补充资料 SHALL 版本校验并记录变更事实。

HR 搜索 SHALL 仅展示当前账号和最新筛选的结果。条件改变时停用旧行操作，失败提示重试。

#### Scenario: Read updated organization information without expanding identity access
- **WHEN** 管理员完成员工调岗，人事刷新、修改工作职责说明并尝试提交对该员工登录号或职位的修改
- **THEN** 档案显示最新组织和职位，职责更新留痕，敏感字段不返回。人事档案仅展示职位，旧的职位写入接口也拒绝请求。修改正式字段被拒绝且不部分保存

#### Scenario: 搜索乱序
- **WHEN** 先搜索张，再搜索张三，旧请求最后完成
- **THEN** 仅可操作张三的最新结果，旧错误也不覆盖当前状态

### Requirement: Authorized contract records and private attachments

每位员工 SHALL 支持多份合同及续签历史。人事可登记合同标识、开始日、固定期限的截止日或无固定截止日、续签关系及归档材料。截止日不得早于开始日，续签只能引用同员工合同且不能形成循环。新登记的劳动合同及续签 SHALL 随同至少一份已签 PDF 原子归档。一份合同可附多份 PDF，授权人事可按合同查看或下载。

已归档合同及原附件 SHALL 保留。人事 SHALL 可按原件更正登记信息，记录更正字段、前后值、原因、操作者和时间。已签条款的变更 SHALL 另行归档签署的书面协议并关联原合同。误传材料 SHALL 通过有原因和留痕的补正增加正确材料并标记原件，已归档字节仍可由有权人事查阅。不完整的存量合同 SHALL 可辨识并可由人事按相同方式补齐。离职 SHALL 保留历史，授权人事可登记解除或终止材料及相关日期。合同资料归档 SHALL 不变更现有离职交接行为。并发、过期页面及重复提交 SHALL 不造成合同与文件部分生效或重复归档。

上传 SHALL 校验文件实际格式及大小。下载每次 SHALL 校验当前身份、同公司范围及目标合同权限，不以公开地址、可猜文件标识或历史链接授予权限。附件内容和身份敏感字段 SHALL 不进入普通日志、审计内容、通知、错误回包或幂等缓存。

#### Scenario: Preserve previous contract and downloadable material on renewal
- **WHEN** 人事为员工归档演示合同及签署 PDF 后另行登记续签和签署件
- **THEN** 两份合同的日期、关系和附件各自保留；有权人事可从各自合同读取，跨公司员工、独立管理员和已撤权旧会话无法直接下载

#### Scenario: Correct a record and archive contractual changes
- **WHEN** 人事更正登记日期、补正误传 PDF，或归档双方签署的条款变更协议
- **THEN** 登记更正和附件补正留痕，签署的协议关联原合同，原签署件仍可按历史读取

#### Scenario: Preserve employment records after departure
- **WHEN** 员工通过既有离职流程停用账号，人事为该员工归档解除或终止材料
- **THEN** 人事可查阅原合同和离职材料，无需重新开通员工账号

#### Scenario: Reject invalid or stale contract changes
- **WHEN** 人事上传非 PDF、超限文件，或提交无效期间、跨员工续签引用、旧版本编辑或缺失签署件的新合同
- **THEN** 系统拒绝本次操作并给出可处理反馈，不产生可下载孤立文件，也不改动已归档资料

### Requirement: PC contract expiry reminders

PC 人事工作区 SHALL 提供可筛选的合同到期清单，按公司日期判断，默认提前 30 个自然日（部署可配置）。截止当天列为即将到期，次日进入已到期。签署的协议调整合同期限时，系统 SHALL 按公司日期使用已生效的最新约定计算。到期清单 SHALL 在人事页展示，按现有配置保留自动短信提醒，移除飞书通知入口、账号绑定、发送接口和定时发送任务，不增加 App 或邮件通知。无固定截止日、未生效、已办理终止或已离职员工的合同不报待办。已登记的合法续签覆盖原合同有效截止日次日时，原合同仍可查且不重复提示待续签，无连续覆盖的空档不得被隐藏。

页面 SHALL 优先显示到期清单，按员工直达本人档案，过期显示已逾期天数，通知配置及发送记录收纳在清单之后。手动短信预览 SHALL 无发送副作用，确认渠道、范围、人数后才能入队。名单改变须重新确认，同一确认重试不得重复入队。

#### Scenario: Distinguish expiry boundaries and renewal coverage
- **WHEN** 公司今天为截止日前第 30 天、截止当天或截止次日，并分别登记无固定期合同、已离职员工合同、无缝续签和有空档的续签
- **THEN** 在职未覆盖的固定期合同前两种日期显示即将到期，截止次日显示已到期；无固定期、已离职及已连续覆盖的合同不提示，有空档的不静默移除

#### Scenario: Use the effective term and termination date
- **WHEN** 归档一份调整截止日的协议，或登记已生效的解除或终止
- **THEN** 系统在协议生效前使用原期限，生效后使用新期限，同时忽略已终止的合同

#### Scenario: 核对提醒
- **WHEN** HR 预览后取消，或名单变化后提交
- **THEN** 不新增发送任务，有变化时要求重新核对，成功时显示入队数并区分实际送达

### Requirement: Synthetic HR demonstrations only

受控演示 SHALL 使用合成员工账号、合成合同及示例 PDF，覆盖临近到期、已到期、续签和无固定截止日。当前演示包含人事部及可登录人事页的人事部长账号。普通启动、升级和未明确要求的演示准备 SHALL 不创建或替换人事授权、合同、附件或现有员工资料。

显式准备 SHALL 校验指定目标库和标记。准备脚本 SHALL 支持种子生成的当前清单版本，成功输出 SHALL 报告库中的实际清单版本。在同一当前版本演示库重复准备 SHALL 保留员工账号、人事授权及已有编辑。历史版本演示库需要通过显式受控重建或另建隔离演示库使用新种子，重复准备 SHALL 不自动升级或覆盖旧库。

#### Scenario: Prepare an isolated HR demonstration
- **WHEN** 显式准备当前版本的空演示库，用人事部长登录并编辑一条演示记录，然后在同一库用相同标记重复准备
- **THEN** 能切换独立管理员和该人事部长，前后两次输出一致的实际清单版本，人事部、账号和授权不重复，已有编辑保留

#### Scenario: Protect older and ordinary databases
- **WHEN** 对旧版演示库或标记不符的库尝试重复准备，或正常启动及迁移普通业务库
- **THEN** 不在这些库中注入演示人事资料，不覆盖已有数据，准备被拒时反馈原因

### Requirement: HR actions follow the displayed employee

人事档案 SHALL 始终将姓名、展示职位、工作职责、合同及对应操作绑定到同一员工。切换员工时，旧档案的迟到响应 SHALL 不覆盖新选择或恢复已离开的档案。保存工作职责和新建合同 SHALL 以提交时显示的员工为目标。保存完成后的刷新 SHALL 仅更新仍打开的同一份档案。

#### Scenario: Keep the selected employee when responses complete out of order
- **WHEN** 人事先打开甲再打开乙，乙的档案及合同先返回，甲的响应随后到达，然后人事保存职责或新建合同
- **THEN** 页面持续显示乙的资料与合同，每次操作只提交给乙

#### Scenario: Ignore a response after leaving the employee file
- **WHEN** 人事打开档案后返回列表、切换到其他人事页或退出，原请求才完成
- **THEN** 人事继续停留在当前页，旧档案及合同不会重新显示
