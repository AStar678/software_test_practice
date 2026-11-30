## ADDED Requirements

### Requirement: Current task manager in normal Flutter details

Flutter 的正常任务详情 SHALL 分别显示原创建人、当前管理人及有序执行负责人，当前管理人以现有授权返回的姓名展示，即使与原创建人或负责人相同也明确标注。接管 SHALL 不改写创建来源、执行指派或审核人；详情展示 SHALL 不扩大历史通知、下属只读来源或申请详情的访问权或操作权限。

#### Scenario: Identify the current manager after takeover
- **WHEN** 员工从本人表单打开一项已接管且自己既非创建人也非执行负责人的任务
- **THEN** 详情 SHALL 显示原创建人、接管人为当前管理人以及原有效执行负责人；任务操作仍按现有资格判定，原创建人和创建时间不变

### Requirement: Readable administrative task history values

管理端任务历史 SHALL 以中文业务文案呈现已知结构化状态、动作、来源、字段及其前后值。受控历史中的人员引用 SHALL 使用有权解析的姓名，不可解析时使用中文占位；未知内部值 SHALL 不原样呈现。评论、审核意见、原因和其他业务正文 SHALL 原样保留，不按内部值规则转换。历史版本 SHALL 显示存储的全天起止日期或公司时区的实际定时排期；缺失部分 SHALL 明示不可用，不只渲染分隔符、不重算历史。正常与软删除任务的历史及审计权限保持不变。

#### Scenario: Inspect dated and timed history without raw codes
- **WHEN** 管理员打开含全天和定时版本、状态变更、改派和交接的历史，并且部分旧数据缺失或含未知结构化值
- **THEN** 有记录的起止排期 SHALL 完整展示，缺值可辨；已知状态、变更、来源和人员引用 SHALL 用业务词和姓名显示，未知值不显示为内部字段、枚举或人员 ID，原始意见与正文不变

### Requirement: Actionable inactive assignee feedback when reopening

已完成任务 SHALL 保留历史执行负责人记录。授权 Flutter 重开表单 SHALL 在可用性查明后标出已离职的历史负责人，要求移除或更换，保留其他有效选择，不自动指派接管人或替换人员；状态未查明 SHALL 不误报离职。服务端 SHALL 在既有重开校验阶段拒绝无效人选，并以可执行中文提示区分已离职员工、其他不可用人员和管理员账号；失败 SHALL 不更改任务、原负责人、排期或执行轮次。

#### Scenario: Reopen work formerly assigned to a departed employee
- **WHEN** 接管人打开重开表单并尝试保留已离职负责人，随后移除或替换其人选并提交至少一位有效负责人及完整合法排期
- **THEN** 前次 SHALL 在表单指出需移除或更换；直接提交同样无效且不误报为管理员。后次 SHALL 按现有重开审批和免审规则办理，原历史不改写

#### Scenario: Revalidate selection after an employee leaves
- **WHEN** 原有效人选在表单打开后离职，或提交的人选是管理员账号或其他不可用人员
- **THEN** 服务端 SHALL 拒绝无效人选并区分原因，不因客户端先前通过检查而提交或生效

### Requirement: Employee name and login phone write validation

在管理端独立入职和管理员更正员工资料时，系统 SHALL 在截除首尾空白后校验新增或实际改变的姓名及登录手机号。组织调整页面和保存接口 SHALL 继续仅办理组织结构变更，不接受新增员工。姓名 SHALL 受现有必填及长度限制，且只允许汉字和英文字母 `A–Z`、`a–z`；登录手机号 SHALL 恰为 11 位 ASCII 数字，不额外限制号段。管理端 SHALL 提供面向字段的中文提示，服务端 SHALL 拒绝绕过前端的非法输入而不部分写入。手机号唯一性、登录键同步、会话安全处理及权限不变。已有资料 SHALL 不因规则调整被重写，未变更的旧值不阻断其他资料更新；登录、搜索、管理员账号和身份证号现有行为保持不变。

#### Scenario: Validate new and changed employee fields
- **WHEN** 管理员提交只含汉字或英文字母的非空姓名和 11 位数字手机号，或尝试提交带数字、内嵌空格或标点的姓名，以及长度不为 11、带区号、字母或分隔符的手机号
- **THEN** 合法格式 SHALL 继续执行现有唯一性和组织校验；非法格式在管理端按字段提示，直接调用服务端同样被拒绝且不产生部分写入

#### Scenario: Preserve older login and unrelated edits
- **WHEN** 员工已有不符合新格式的旧姓名或旧手机号且本次未更改这些字段，管理员更正其他资料，或员工使用原登录号登录
- **THEN** 旧值 SHALL 保留且不阻断原有合法操作；实际更改该字段时才要求新格式，身份证号的录入、权限、脱敏和展示不变

## MODIFIED Requirements

### Requirement: Authorized task table page

系统 SHALL 从视图提供“任务表单”二级页面，使用一行一项任务、表头与网格对齐的表格展示本人原始创建、当前有效负责或当前管理且有正常查看权的任务。表格 SHALL 支持纵向及窄屏横向滚动，并使表头、任务名称、返回和分页操作可定位及操作。每项 SHALL 显示任务名称、本人关系、有序负责人、原创建者、创建时间、说明、历史任务已有的完成标准（新建无此字段）、开始/截止日期时间、全天标记、执行状态、是否完成、紧急程度、进展备注、当前待审类型/冻结、逾期标记及有权查看的上级任务；长文本可预览并从详情查看全文，全天 SHALL 不伪造时刻，无权父任务 SHALL 不泄露标识或标题。

列表、搜索及计数 SHALL 只纳入本人原始创建、当前有效负责或当前管理、当前有正常查看权且已有有效版本的任务；先排除仅下属/组织可见任务，再执行完整结果的搜索、筛选、排序、计数和分页，按任务标识去重。已生效任务待审 SHALL 展示旧有效版及待审标记，不泄露提议或专用 diff；待创建及其他未发布申请、仅有历史通知只读访问权的任务 SHALL 不纳入。任务操作 SHALL 进入原鉴权详情及审核流程，不提供单元格直接改写。返回日历 SHALL 保留此前模式和日期；关闭详情 SHALL 保留表单条件及当前位置。

任务表单 SHALL 删除可见的“当前授权正常任务”及“任务名称固定在左侧，列头可排序；点击任务名称打开原任务详情。”；删除分类统计栏不改变固定名称列、可排序列头、当前有效版字段、原详情入口及筛选/浏览位置恢复。

#### Scenario: Browse the authorized spreadsheet on a narrow screen
- **WHEN** 用户从任一日历模式进入任务表单并滚动表格
- **THEN** 页面 SHALL 展示全部规定字段，表头和名称可定位、所有行可访问，底部仍只有五个主导航，返回 SHALL 恢复原模式和日期

#### Scenario: Inspect effective data while review is pending
- **WHEN** 当前范围中同时存在已生效修改待审、完成待审、待创建及仅历史通知可读任务
- **THEN** 表格 SHALL 仅展示前两类的有效资料和待审类型/冻结，后两类 SHALL 不进入列表、搜索及计数，普通查看者 SHALL 不获得提议或 diff

#### Scenario: Open detail and return without losing context
- **WHEN** 用户在表单筛选并翻页后打开任务详情，关闭或完成一次允许的业务操作
- **THEN** 系统 SHALL 保留条件及可用页码，普通关闭保持浏览位置，成功写入后按当前有效数据重算；受限父任务 SHALL 不因表格展示而泄露

#### Scenario: Prioritize mobile columns without changing the data pipeline
- **WHEN** 手机打开任务表单横向浏览，再筛选、排序、计数或分页
- **THEN** 首屏 SHALL 优先任务识别及主要处理信息，低优先级详情靠右仍完整可达，表头行对应、详情易点；筛选排序计数 SHALL 基于完整的本人创建、有效负责或管理结果后再分页，同一任务满足多种关系仍只有一行

#### Scenario: Simplify visible copy while retaining spreadsheet operations
- **WHEN** 用户在窄屏打开任务表单、筛选排序翻页、进入详情并返回
- **THEN** 两句指定说明及分类统计 SHALL 不展示，名称列固定和列头排序仍可用，详情返回保留条件、页码和浏览位置

#### Scenario: Exclude merely visible subordinate tasks before paging
- **WHEN** 上级可见本人创建、本人负责、本人仅管理及仅下属负责四类任务，目标任务分布在多页
- **THEN** 表单 SHALL 纳入前三类，搜索、关系筛选、刷新、总数和分页不能恢复第四类；其他入口的正常查看权不被撤销

### Requirement: Combined task table filters and search

任务表单 SHALL 提供“全部/我负责/我创建/我管理”关系、“全部/未完成/已完成”完成、任务名称及可选起止日期条件，全部条件同时生效。本人为有效执行负责人即“我负责”，本人为原创建者即“我创建”，本人为当前管理权持有人即“我管理”；三种关系互不替代，可同时标记但行不重复。仅管理的任务 SHALL 出现在“全部”和“我管理”，不出现在“我创建”或“我负责”。无上述关系的任务 SHALL 在过滤前排除，不提供“仅可见”选项。完成 SHALL 仅由有效执行状态判断，待完成审核仍属未完成。

名称搜索 SHALL 对整个本人原始创建、当前有效负责或当前管理的授权正常任务集做去首尾空格、不区分大小写的包含匹配，最多 200 字符；日历 SHALL 不保留普通任务搜索。日期默认全部，不继承日历月份，支持只填一端，按公司时区任务首尾日期与所选闭合日期范围相交筛选；全天首尾日期均包含，定时任务用实际开始及截止所属公司日期。结束早于开始 SHALL 提示错误且不发布错误结果。人员、日志及编辑中的关联任务查找 SHALL 保持原有用途及权限。

#### Scenario: Find a task created and assigned to oneself
- **WHEN** 本人同时为一个任务的创建者和负责人，分别选择我负责、我创建或全部
- **THEN** 三个筛选 SHALL 各包含该任务一次且不提供仅可见选项，关系标记 SHALL 可同时显示负责和创建

#### Scenario: Apply relation completion title and date together
- **WHEN** 用户选择我创建、未完成，输入名称片段并设置与任务排期相交的日期
- **THEN** 系统 SHALL 返回同时满足所有条件的完整授权结果，完成待审 SHALL 仍包含于未完成，已完成或任一条件不符的任务 SHALL 排除

#### Scenario: Search beyond the first API page
- **WHEN** 名称匹配任务位于 API 第二页之后或原日历所选月份之外
- **THEN** 默认全部日期的任务表单 SHALL 找到任务，不能仅搜索首 20 条或当前显示页

#### Scenario: Use company dates independently of device timezone
- **WHEN** 设备时区与公司时区不同，用户输入单端或双端日期，或输入结束早于开始的范围
- **THEN** 正常筛选 SHALL 使用公司日期、全天首尾均包含，非法范围 SHALL 显示校验错误并保留上次有效结果

#### Scenario: Find a managed task only in the appropriate relations
- **WHEN** 接管人既未创建任务也不负责执行，切换各关系筛选，并以名称和完成状态查找该任务
- **THEN** 任务 SHALL 在满足其他条件的“全部”和“我管理”各出现一次，不列入“我创建”或“我负责”；仅管理的关系不使任务出现在本人月历、日视图或首页看板，不授予额外置顶资格

### Requirement: Personal task table and founder-only tag maintenance

任务表单 SHALL 仅显示本人原始创建、当前有效负责或当前管理的授权任务，在搜索、计数和分页前排除仅可见的下属任务；不提供仅可见筛选。其他授权入口保持原范围。
公司共用标签目录创建、改名、改色、删除 SHALL 仅固定创始人可执行，服务端校验与canEdit一致；其他人员仅在任务/日志编辑中选择或清除。日程 SHALL 移除标签管理及图例行，任务只使用共用首项和默认颜色，全局移除私人标签及私人颜色覆盖。

#### Scenario: Inspect a manager's task table
- **WHEN** 上级同时可见本人创建、本人负责、本人仅管理和仅下属负责的任务
- **THEN** 表单 SHALL 只保留前三类，搜索和总数不能恢复第四类

#### Scenario: Reject tag maintenance without removing task colors
- **WHEN** 普通员工通过界面或直接API维护共用标签或尝试创建已移除的私人标签
- **THEN** 系统 SHALL 拒绝维护，任务/日志编辑仍能选择清除；日程任务颜色保持，创始人在我的页面维护标签

### Requirement: Server-side personal task table query

GET `/tasks/table` SHALL 提供原始创建、当前负责或当前管理且有正常读取权的已发布有效任务并集，排除仅组织/下属可见、未发布及历史通知例外。参数支持 relation（all、assigned、created、managed）、completion、q、单端 from/to、六种 sort、direction、limit/offset，默认 all/all/全部日期/startAt/asc/50，limit≤100；未知或非法参数 400。系统先授权/关系限域，再完整筛选/去重，按 tablePinned 分组及六列稳定排序，计数后分页；行含 tablePinned/canTablePin 和当前管理人标识，不含未授权提议/diff。表单置顶资格保持原限制。名称用固定简体中文 Java Collator（TERTIARY、CANONICAL_DECOMPOSITION），数字按文本、同值 ID 升序；Web/Flutter 消费同一顺序，过渡 Web 不再局部重排当前页。

#### Scenario: Sort Chinese and mixed titles consistently
- **WHEN** 多页结果含“阿”“波”“分镜2”“分镜10”、a/A、规范等价文本及同名异 ID，客户端设备语言不同
- **THEN** 同一请求 SHALL 得到固定中文比较器顺序，“阿”在“波”前、“分镜10”在“分镜2”前；降序只反转标题比较，同值 ID 仍升序，置顶分组和分页不改变比较规则

#### Scenario: Search and pin beyond the first backend pages
- **WHEN** 个人任务超过 100 条，名称命中或置顶任务在后续页，并组合关系/完成/日期条件
- **THEN** 服务 SHALL 在完整个人结果处理全部条件和置顶分组，所有页拼合等于全局正确序列，total 不随页大小/排序变化

#### Scenario: Separate creation provenance and normal visibility
- **WHEN** 当前用户可见原创建、当前负责、接管但未创建未负责及仅下属四类任务
- **THEN** 表单 SHALL 包含前三类且并集去重，managed 仅返回当前管理的任务，正式接管不改我创建，普通通用任务读取仍按原权利

#### Scenario: Preserve effective data during review
- **WHEN** 多字段/排期待审、完成待审和未发布创建并存
- **THEN** 已发布行 SHALL 返回旧有效资料及冻结，完成待审仍 unfinished，未发布不入结果，提议和专用 diff 不泄露

#### Scenario: Revalidate cached pins and query permissions
- **WHEN** 负责人、管理关系或正常查看权被移除、账号切换，或客户端重取多页表单
- **THEN** 每次查询 SHALL 使用当前授权和关系；失去表单资格或不再匹配关系筛选的任务应排除，残留偏好不恢复任务，失败不得作为部分全量成功；过渡 Web 丢弃旧账号/旧查询响应

### Requirement: Flutter reviewer-first approval details

Flutter 申请列表和详情 SHALL 醒目显示明确的申请名称（如「新建任务申请」「完成任务申请」），与任务名称和审核状态区分，覆盖所有现有申请类型及可见申请状态。详情 SHALL 先说明本次操作，再展示角色有权查看的申请内容；完成申请 SHALL 明示通过后的状态，并展示获授权的完成说明，不以字段对比代替业务含义。

Flutter 审核详情 SHALL 优先展示服务端授权的实际变化字段，逐项显示原值在上、新值在下，负责人或标签纯重排可辨；审核人可按接口实际返回权限展开查看本次完整提议和原有效版本。有旧版但无可比变化时 SHALL 如实显示并允许查看获授权内容，不显示空对比表；没有旧版的新建申请 SHALL 直接显示提议，不显示误导性的「没有字段差异」。申请人仍可看自己的提议及结果但没有审核对比或原有效快照；其他角色、旧审核人、只读来源不因 UI 补齐增加权限；允许裁决与否仍由现行服务规则决定。

#### Scenario: Compare only changes while retaining authorized context
- **WHEN** 当前审核人打开有字段差异或仅负责人顺序变化的待审申请，随后申请人用自己的账号打开同一申请
- **THEN** 审核人的默认对比 SHALL 只列变化，可按权展开查看完整版本；申请人看自身提交而不会看到审核对比、旧快照或审核操作

#### Scenario: Show initial proposal without a phantom comparison
- **WHEN** 当前审核人打开尚无有效旧版的创建申请
- **THEN** SHALL 明示为新建任务申请，直接展示本次获授权的提议内容，不显示空对比或虚构旧值，保留既有合法裁决操作

#### Scenario: Identify a completion application without needing to inspect a diff
- **WHEN** 用户从申请列表打开有权查看的完成申请，包括未返回可比变化的情形
- **THEN** 列表及详情 SHALL 清楚显示「完成任务申请」及独立的状态与任务名称，详情明示业务后果，仅在获授权时展示完成说明和实际变化，不出现空对比或新增的裁决入口

### Requirement: Flutter calendar task indicators and pinch density

本人和下属任务日历 SHALL 用任务名删除线识别已完成，且在月历条、日轴、全天区及清单中保持完成状态可辨；每日事项既有完成样式保持。进入待审冻结的任务 SHALL 有虚线边框及可辨待审状态，不以有无排期变化决定是否画虚线。有合法待审排期时仍只绘制提议占位，否则按有效日期绘制；正常详情、实际截止与提醒仍使用有效数据。

本人和下属的 Flutter 任务月历 SHALL 支持双指纵向改变周行高度与可见任务容量，在现有合理上下限内平滑调整，不缩放整页文字或横向网格。双指中心落在周行内时，手势开始时中心下的同一周及周内相对位置 SHALL 在缩放中跟随当前中心的纵向位置，除非实际滚动边界限制。斜向捏合 SHALL 不因手指角度改变而突跳；结束或取消 SHALL 不跳回视口顶部日期。`+N` SHALL 按新容量反映当天真实隐藏数量。单指惯性滚动、普通短按、本人长按排期与双指调密度 SHALL 互不串扰，密度改变不触发任务详情、清单或排期写入。月历任务范围、密度偏好隔离及旧 Web 手势保持不变。

#### Scenario: Read status without confusing it with a pending schedule proposal
- **WHEN** 在本人及下属的日程查看已完成、待审但排期不变、待审且排期改变三类任务
- **THEN** 完成任务 SHALL 显示删除线；两类待审均显示虚线，分别在有效位置和提议位置出现，不复制同一任务，不扩大写权限

#### Scenario: Adjust density without navigating or changing data
- **WHEN** 在拥有多条重叠任务且滚动离开初始位置的月历双指拉开、收拢并释放，再单指滚动或短按
- **THEN** SHALL 改变周高、可见行数和正确的隐藏数，维持双指中心下的内容，释放时无额外位移；不会误开页面或提交排期，后续单指操作保持正常

#### Scenario: Keep the touched week anchored near a month boundary
- **WHEN** 在同时显示相邻两个月的月历中，双指中心落在某个月的周行内，用户在不同视口位置拉开、斜向收拢或移动两指中心，再释放或取消
- **THEN** 同一月块中的同一周及周内相对位置 SHALL 跟随中心的纵坐标（实际滚动边界除外）；月标题、横向网格及文字不被缩放，不因斜向手势、跨月布局或结束手势而突然跳位
