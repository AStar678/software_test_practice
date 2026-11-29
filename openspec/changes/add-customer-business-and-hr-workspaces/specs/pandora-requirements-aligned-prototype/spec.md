## MODIFIED Requirements

### Requirement: Organization and administration

系统 SHALL 提供 PC 浏览器 Web 控制台（`/admin.html`）。仅独立管理员可维护员工正式资料与账号、部门、团队、负责人、展示职位和人员位置，并查询完整任务历史、维护公司信息与通知；有独立人事权限的员工可进入同一控制台的人事工作区，其可操作范围由人事规格限定。组织 SHALL 固定为一位 Founder → 每部门一位 Department Head → 每团队一位 Team Head → Employee；每人仅一个位置，不兼任、副职、联合负责人或多管理链，普通员工必须归团队、团队必须归部门。直属上级和层级 SHALL 从位置唯一推导，创始人身份有明确固定依据，不用任意无上级根节点猜测；普通管理流程不提供创始人交接、调任或停用。创始人为公司层、部门负责人为部门层、团队负责人及普通员工为部门团队层；所有业务员工职位必填且仅用于展示，不作为授权来源。每公司一位独立管理员，不占员工位置且无默认员工业务权。

员工 App SHALL 保持五个主导航且不嵌入完整管理员维护模块或人事工作区，管理员入口提示 SHALL 指向真实 PC 管理端。控制台能在窄屏打开不改变其 PC Web 交付定位；独立管理员身份 SHALL 不自动授予员工业务权限，有权人事及其余业务员工直连原有管理员 API SHALL 仍被拒绝。

创建部门/团队 SHALL 同时安排有效负责人，负责人可为首位且唯一成员；可在编辑草稿准备完整结构方案，正式保存不得出现无人负责单位。新员工 SHALL 从独立入职流程同时提交合法位置与职位。调岗直接切换，更换负责人同时安排新旧负责人和下属，删除单位先安排人员去向。跨多人/单位调整 SHALL 校验完整最终结果后原子提交，失败保留原组织；并发版本与唯一性校验 SHALL 防止双负责人、无人负责、跨部门团队、环和悬空链，权限版本及待审刷新同事务完成，读取只观察合法旧/新状态。

组织调整页面和保存接口 SHALL 只受理部门、团队、岗位负责人和人员位置等组织结构变更，SHALL NOT 接受入职、停用、任务执行交接、任务管理权接管或撤销申请的指令。组织调整 SHALL NOT 自动重写已发布任务的执行负责人、任务管理权或已办结审批；有效待审审核人和可见范围仍 SHALL 随当前组织关系更新。页面 SHALL 只在存在组织异常时展示具体问题和可执行下一步，不常驻「正常」卡或停用、接管、撤销草稿摘要。

旧“角色与授权”、旧自定义业务范围及员工团队管理入口 SHALL 保持移除，不以可编辑旧角色、能力、等级作为任务、日志、分析或原人员查询的第二权限来源；固定四层标记仅可展示。独立的人事访问和客户业务授权不复用旧入口或旧授权规则，也不改变组织岗位或旧模块权限。员工直接调用旧团队/组织/授权写入口 SHALL 被后端拒绝。

管理员 SHALL 在正式 PC 员工独立入职和既有员工编辑入口维护真实 `hireDate`，各入口保留各自既定必填或可空约束。允许缺省的字段适用既有规则：合法 ISO 日期不得晚于公司今天；省略字段保留既有值，允许清除时显式 `null` 表示未设置。存量未知日期 SHALL 保持 `null`，不由账号创建时间填造。日期提交 SHALL 与其他创建/资料字段一起版本校验、原子保存；员工本人和业务管理者不得维护，非法或旧版本输入不部分写入、不半建账号。

#### Scenario: Maintain an employee through the administrator interface
- **WHEN** 管理员创建不同位置员工并设置合法组织与必填展示职位
- **THEN** 保存 SHALL 持久化唯一合法位置及推导上级，创始人不要求部门团队、部门负责人不要求团队；缺职位、普通员工无团队、第二创始人/管理员或非法引用拒绝

#### Scenario: Maintain teams independently of departments
- **WHEN** 管理员创建部门与团队并同时安排有效负责人，负责人是新单位首位成员
- **THEN** 系统 SHALL 允许无普通员工但有合法负责人单位，团队必属部门，每单位一负责人且每人一位置，正式保存无负责人拒绝

#### Scenario: Transfer updates independent scopes
- **WHEN** 管理员调岗或替换负责人，且一个待审申请的申请人直属上级因此改变
- **THEN** 合法完整结构 SHALL 原子生效，旧版本冲突不写入；有效待审 SHALL 改派并撤销旧审核人的权限，可见范围按新结构更新，任务负责人、任务管理权和已办结审批不改

#### Scenario: Refuse lifecycle and task writes in organization adjustments
- **WHEN** 旧客户端向组织调整提交入职、停用、执行交接、管理权接管或撤销安排
- **THEN** 接口 SHALL 拒绝整次保存，不部分执行结构或业务变更；页面只在有组织阻断时显示可处理的问题

#### Scenario: Maintain and reorder company information
- **WHEN** 管理员增改删公司信息或调整展示顺序
- **THEN** App SHALL 只读展示管理顺序，默认按创建时间排序；并发新增也 SHALL NOT 超过十条，业务账号的维护请求 SHALL 被拒绝

#### Scenario: Use the independent PC administration interface
- **WHEN** 管理员在电脑浏览器建号并完成组织、公司信息、离职交接、任务历史和通知管理，或人事和其他员工尝试访问原有管理 API
- **THEN** 管理端 SHALL 承接原管理员流程；人事只能进入独立人事工作区，员工 SHALL 无法越权调用原有管理员 API，App 不出现管理员或人事工作区，管理员误入业务页提示 SHALL 指向 `/admin.html`

#### Scenario: Manage teams from a restricted employee web entry
- **WHEN** 员工以任意固定身份调用旧团队维护及角色授权写 API
- **THEN** 页面 SHALL 无该入口，后端拒绝写入；只有独立管理员可维护组织，无旧授权范围可扩大其业务权

#### Scenario: Manage notifications in the formal PC console
- **WHEN** 管理员在正式通知栏目查询接收、已读、撤回和保留期并执行撤回
- **THEN** 页面 SHALL 使用真实管理接口，严格少于 180 秒才可撤回，说明不撤销任务申请且不删历史；普通员工直连拒绝，受限上级原内容只读不恢复跳转审核

#### Scenario: Keep the founder fixed and positions independent of titles
- **WHEN** 管理员改职位名、试图转交/停用创始人或造出第二负责人
- **THEN** 职位改名 SHALL 仅影响展示；固定创始人管理操作和非法负责人结果拒绝，身份和业务权始终由合法位置推导

#### Scenario: Maintain hire dates through every formal PC employee path
- **WHEN** 管理员独立入职或编辑既有员工的入职日期
- **THEN** 各路径 SHALL 保持既有可空性并采用同一日期校验；回读与本人/授权下属详情一致，组织/位置不变量和初始密码一次回显不变

#### Scenario: Keep hire-date updates atomic and administrator-only
- **WHEN** 管理员以旧版本提交姓名/日期，独立建号含非法日期，或员工（包括人事）/其他公司请求维护
- **THEN** 系统 SHALL 拒绝越权或非法请求且不部分修改或建号，既有凭证、原始时间及组织关系不被日期字段绕过，员工读取接口保持只读
