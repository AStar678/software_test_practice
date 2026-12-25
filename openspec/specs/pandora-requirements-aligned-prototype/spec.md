# pandora-requirements-aligned-prototype Specification

## Purpose

本规格用于约束潘多拉移动端交互原型只呈现需求文档定义的任务协作、工作日志、分级权限与统计信息，并以可操作的示例流程验证关键业务规则。

## Requirements

### Requirement: Five-page navigation
员工 Web SHALL 仅提供“首页”“公司”“日志”“统计”“我的”五个主业务页面，其中“首页”替代“工作台”（历史名称“导图”），“公司”替代“日程”（历史名称“视图”），“统计”对应历史“AI地图”。导航、当前页标题、页面可访问名称及登录/加载等仍引用这两个入口的静态文案 SHALL 使用新名称；不得批量改写业务正文中的相同文字。

固定导航切换 SHALL 保持真实认证身份；通知中心承接审核而非第六个主页面，任务创建/派发、现有任务日历与本人申请入口属于公司页，日志页只写看日志。任务表单 SHALL 作为公司页下的二级页面而非第六主导航，详情关闭后返回表单，表单返回保留日历模式与日期。演示身份选择 SHALL 经过实际认证且不得改变服务端权限。公司页改名 SHALL 不将任务日历扩大为全公司任务，也不改变其上下连续月视图、月/日模式、排期权限或原有任务详情流程；首页每日事项使用独立日期和浏览状态。

#### Scenario: Navigate with an authenticated identity
- **WHEN** 用户依次切换五页或从通知进入审核
- **THEN** 系统 SHALL 保持真实账号及组织权限，主导航为首页、公司、日志、统计、我的，仅选中当前页；通知不成为第六页

#### Scenario: Navigate across the prototype
- **WHEN** 用户从旧工作台入口进入首页，再切到原日程入口
- **THEN** 可见导航和标题 SHALL 显示新名称，原日程功能在公司页继续可用，任务范围及权限不因“公司”名称扩大

#### Scenario: Enter the task table as a secondary view
- **WHEN** 用户从公司页日历打开任务表单、进入任务详情并依次返回
- **THEN** 主导航 SHALL 始终仅有五项并选中公司，详情返回表单，表单返回此前日历模式、日期及浏览位置

#### Scenario: Keep independent calendars and business text
- **WHEN** 用户横向浏览每日事项后切到公司页，再返回首页，或业务正文包含“工作台”“日程”
- **THEN** 两处日期与滚动状态 SHALL 各自恢复，公司页月历仍上下连续浏览，业务正文原样保留

### Requirement: Three-section home dashboard
首页 SHALL 仅保留事件纪、任务看板、每日事项三个内容模块；事件纪上方左侧，任务看板上方右侧，每日事项通栏位于两者下方。首页 SHALL 无个人日志卡片或第四块空占位，不删除日志及日志页功能。上方两卡 SHALL 各显示约三条普通条目的少量预览，不提供内部纵向滚动；长标题可换行，在卡片上纵向滑动 SHALL 滚动整个首页。点击卡片含预览内容 SHALL 先打开对应完整二级清单，更多内容在弹窗内滚动，不增加明显“更多”入口或“点击查看清单”等教学文案。每日事项 SHALL 使用独立纵向连续月历，短屏全部模块、标题栏加号及导航可达，不以缩小交互目标获得空间。

事件纪 SHALL 沿用员工首页原公司事项的业务归属；公司信息仍最多十条、按管理端设置顺序只读展示，包括上层无员工端维护入口。除独立标题退役及正文展示调整外，管理员的新增、修改、删除及调序规则保持。

任务看板 SHALL 展示本人当前为有效负责人、已正常发布且未完成的任务，不考虑创建者是谁，包含本人创建并负责的任务；仅创建而非当前负责、负责人已移除、已完成、待创建/未发布及仅有历史通知只读访问的任务 SHALL 排除。结果 SHALL 在完整符合条件的任务集中按当前有效版本的真实截止时刻升序、相同截止按紧急/高/中/低顺序、再按任务标识升序稳定排序后取最多十项；每任务只出现一次。全天任务 SHALL 使用公司时区和既有全天截止规则对应的真实截止时刻，不伪造午夜；待审提议不替换有效截止，派发/创建时间、个人置顶及单独逾期分组不参与排序。条目 SHALL 只显示标题和右对齐紧急程度，点击卡片预览先进入清单，再点击清单任务进入原鉴权详情，返回恢复原清单位置。长标题及窄屏 SHALL 不遮挡紧急程度。

首页日期区域 SHALL 不恢复重复的“新建任务”按钮或其占位；公司页原任务创建加号保持，每日事项加号只创建每日事项。每日事项 SHALL 由下述独立要求约束，替代原个人信息列表及十条上限。

员工 Web 的事件纪首页预览每条 SHALL 最多展示两行正文，超出以省略号截断；预览卡片仍先开完整二级清单。清单各条 SHALL 默认最多两行并省略，单击本条展开完整正文、再单击收起，独立于其他条目；键盘可同等操作并识别展开状态，滚动不触发展开。换行及纯文本安全呈现 SHALL 保留。两张首页卡片和相应清单的正文 SHALL 统一字体、字号、字重及行距，紧急程度保留独立层次；首页 SHALL 不显示“统一发布”或 n/10，内部管理权限、最多十项和前三项预览不变。

任务看板完整清单中，当前时刻严格超过有效截止的未完成任务 SHALL 用淡玻璃红整条底色体现逾期，文字及右侧紧急度清晰并有可访问逾期语义；非逾期条目不使用该背景，首页预览无逾期红底。看板响应 SHALL 提供真实有效截止及状态判定所需信息，不依赖通用任务缓存已加载。

#### Scenario: Render three modules in their intended positions
- **WHEN** 用户进入首页
- **THEN** 事件纪和任务看板 SHALL 保留原左右位置，每日事项位于下半部分并横跨两列，无个人日志卡片或旧第四模块占位

#### Scenario: Scroll home modules independently
- **WHEN** 上方内容超过预览数量或用户在卡片上纵向滑动后点击预览
- **THEN** 本轮 SHALL 以首页整体滚动和独立二级清单替换原卡片内部滚动：滑动滚动首页且不误开内容，点击卡片先开对应完整清单，卡片无内部滚动，紧凑屏幕全部内容可达

#### Scenario: Include self-created assigned work
- **WHEN** 本人既有自己创建并负责的任务，也有他人创建并派发给自己的任务
- **THEN** 两类符合条件的任务 SHALL 一起按截止时间、紧急程度及任务标识参与前十项，不能按创建者排除其中一类

#### Scenario: Exclude work outside the board contract
- **WHEN** 本人有仅创建未负责、已移除负责关系、已完成、未发布及仅历史通知可读的任务
- **THEN** 这些任务 SHALL 不进入任务看板，其详情访问权仍分别遵循原规则

#### Scenario: Rank by deadline then urgency then identifier
- **WHEN** 本人任务的派发时间和截止时间顺序不同，并有相同截止而紧急度不同及截止/紧急度均相同的任务
- **THEN** 结果 SHALL 先截止升序，再紧急/高/中/低，最后标识升序；派发时间或个人置顶不改变顺序，预览为同一前十项结果的前三条

#### Scenario: Rank a newly assigned old task
- **WHEN** 旧任务今天新增本人为负责人，但其截止晚于昨天已派发的新任务，并存在同截止及同紧急度的任务
- **THEN** 截止更早的新任务 SHALL 排在前面，不因旧任务刚派发而提前；相同截止再按紧急程度及标识稳定排序，刷新后最多十项且无重复

#### Scenario: Show concise tasks and read only company information
- **WHEN** 上层或普通员工进入首页并滚动长标题任务
- **THEN** 任务项 SHALL 仅展示标题和完整右侧紧急程度，经清单进入原详情，事件纪无员工编辑删除入口

#### Scenario: Reject company information above the limit
- **WHEN** 公司信息已十条且管理员新增，包括并发新增
- **THEN** 系统 SHALL 拒绝第十一条且提示上限；每日事项取消上限不影响该规则

#### Scenario: Remove only the home log presentation
- **WHEN** 用户已有本人日志并访问首页及日志页
- **THEN** 首页 SHALL 不再展示日志，日志页仍可按原权限查看和维护，日志正文和冻结规则不变

#### Scenario: Separate creation actions
- **WHEN** 用户点击首页每日事项加号或公司页任务加号
- **THEN** 前者 SHALL 创建独立每日事项，后者进入原任务表单；首页日期区不增加任务创建按钮

#### Scenario: Reserve three complete rows in both upper cards
- **WHEN** 事件纪和任务看板均有至少四条普通单行条目，用户在320×740、390×844、1440×900或390×600窗口进入首页
- **THEN** 两张上方卡片 SHALL 各显示约三条完整普通预览，标题不计入条目数，更多内容在二级清单访问；短屏可滚动首页访问事项月历及导航

#### Scenario: Keep the daily header compact
- **WHEN** 用户查看每日事项标题和日历
- **THEN** 标题及其右侧新增按钮与月份工具 SHALL 在同一标题行，标题下无重复年月副标题，卡片右下无悬浮新增按钮及其专用空白区

#### Scenario: Restore the board list after detail
- **WHEN** 用户从任务看板清单中间进入详情、返回后关闭清单
- **THEN** 系统 SHALL 恢复原清单及首页位置，使用最多十项范围和截止/紧急程度/标识顺序，不扩大为全部任务表单

#### Scenario: Clamp and independently expand company bodies
- **WHEN** 事件纪有两条多行长正文，用户预览、打开清单、展开两条再收起第一条
- **THEN** 首页和清单折叠态 SHALL 各最多两行且超出显示省略号；第二条保持展开，第一条恢复两行，完整正文未被截写或作为HTML解释，键盘可完成相同操作

#### Scenario: Sort the complete board before limiting
- **WHEN** 授权未完成集合超过十项，最早截止任务不在旧派发顺序前十项，且有同截止/同紧急度项
- **THEN** 后端 SHALL 先完成三键排序再取十条，包含该最早截止任务，不先取旧前十项再局部排序；全天及定时截止均使用真实有效时刻

#### Scenario: Tint overdue board rows only in the complete list
- **WHEN** 看板有已逾期、尚未到期及恰等于当前时刻截止的任务，用户从预览打开清单再返回
- **THEN** 仅清单中严格超过有效截止的条目 SHALL 有淡玻璃红背景及可读逾期语义；预览无该红底，恰好截止不提前算逾期，详情返回保留清单位置

#### Scenario: Keep home typography and remove redundant badges
- **WHEN** 用户在窄屏或桌面查看两张首页卡片及其清单
- **THEN** 事件纪与任务正文 SHALL 使用统一排版，右侧紧急度不受遮挡，无“统一发布”及 n/10，三个模块及原入口仍可操作

### Requirement: Independent personal daily items

每日事项 SHALL 仅属于创建它的本人，以开始日期、截止日期、全天或定时模式、一段非空纯文本及完成状态保存，首尾日均包含且截止不得早于开始；定时事项 SHALL 另带同一公司时区下的精确开始时刻和截止时刻。默认未完成，支持完成和取消完成。业务详情 SHALL 只展示起止日期、定时模式下必要的起止时刻、完整文本、完成状态控件及编辑/删除/返回等必要操作，不增加标题、负责人、紧急程度、标签、提醒、审批、关联任务、评论或日志字段。正文 SHALL 保留换行，以纯文本安全呈现，去除首尾空白后限 1–2000 字符。

本人 SHALL 可为过去、今天或未来的合法日期创建多条事项，可编辑起止日期、全天/定时模式和正文、删除指定事项，不受原个人事项总共十条、每天一条或日志补写/冻结窗口限制。字符串日期 SHALL 使用明确的公历日期，不因设备时区与公司时区不同而漂移；定时时刻 SHALL 按公司时区解释；默认今天以公司业务日期为准。旧客户端只提交日期时 SHALL 继续作为全天事项处理，既有日期接口语义保持兼容。

事项 SHALL 与任务及日志无关联，维护和完成事项不得创建任务、审核申请、任务通知、日志或改变其状态、计数和排期。任何其他员工、上级及独立管理员 SHALL 不因组织管理权读取或维护他人每日事项；列表、日期计数、详情及写入均须执行本人及同组织限制。无日期的退休个人首页事项不恢复；现有已持久化的单日每日事项 SHALL 无损映射为全天记录，startDate=endDate=原日期，保留 ID、正文、完成、版本及真实创建/更新时间。跨日事项 SHALL 是同一记录，任一覆盖日完成一次则整条完成；不得复制为多条单日记录。

事项状态 SHALL 为 completed/open/overdue：完成优先；全天未完成事项在公司 businessDate 超过 endDate 后逾期；定时未完成事项在公司当前时刻严格超过其截止日期与截止时刻后逾期，在此之前即使已过截止日 00:00 也不提前逾期。日历、日期计数和摘要 SHALL 继续按天显示事项覆盖范围，不改变天级展示精度；表单、详情和状态判定 SHALL 使用真实时刻。过去/今天/未来合法起止日期均可使用，查询窗口上限不得限制事项自身可跨的月份。日志填充仅复制文本，不改变事项与日志无关联规则。

#### Scenario: Create more than ten independent items
- **WHEN** 本人累计或同一天已有十条每日事项，再创建第十一条
- **THEN** 合法输入 SHALL 保存成功且可重新读取，任务及日志数据不变，不触发旧个人事项十条上限或日志日期规则

#### Scenario: Edit the date and body of a specific item
- **WHEN** 本人在同日多条事项中选择一条，修改起止日期、全天/定时模式及多行正文后保存
- **THEN** 系统 SHALL 仅更新该标识事项，不再覆盖的日期清单移除、新覆盖日期清单出现，涉及日期事项条、状态及清单同步，刷新保持，其他事项不受影响

#### Scenario: Complete and reopen an item
- **WHEN** 本人将事项设为完成后刷新，再取消完成
- **THEN** 完成状态 SHALL 持久化并可逆，日期摘要按完成状态更新，起止日期、时刻和正文保持，任何任务状态不变

#### Scenario: Keep dates stable across time zones
- **WHEN** 设备与公司时区不同，或事项日期或定时时刻跨月、跨年及闰日
- **THEN** 默认日期 SHALL 使用公司今天，明确保存的日期和时刻按公司时区原样往返，非法日期、非法时刻或空白/超长正文拒绝且不部分保存

#### Scenario: Enforce private ownership on every operation
- **WHEN** 同公司其他员工、上级或管理员及跨公司用户请求某人的事项列表、计数、详情或维护接口
- **THEN** 系统 SHALL 不返回他人事项、正文、时刻或计数，越权写入被拒绝，不因组织管理或任务可见关系扩大访问

#### Scenario: Keep daily-item details minimal and safe
- **WHEN** 用户打开包含长文本、换行和类似 HTML 内容的事项详情
- **THEN** 详情 SHALL 安全显示完整日期、定时事项的必要时刻和纯文本，提供完成状态及必要维护操作，不展示额外任务/日志字段，文本不作为脚本执行

#### Scenario: Preserve one ranged record across dates
- **WHEN** 本人创建跨周、跨月或跨年的全天或定时事项并从多个覆盖日读取，再在其中一天完成
- **THEN** 各日 SHALL 返回同一 ID 及完整原起止日期和模式，完成/取消完成在所有覆盖日一致，其他任务/日志/审核不变

#### Scenario: Expire after the inclusive end date
- **WHEN** 公司今天分别在未完成全天事项的开始前、范围内、结束日及结束次日，或事项已完成
- **THEN** 未完成全天项 SHALL 仅在超过结束日后为 overdue，完成项始终 completed，设备时区不改变判定

#### Scenario: Expire a timed item at its exact deadline
- **WHEN** 公司当前时刻分别在未完成定时事项的开始前、范围内、截止日当天截止时刻之前、恰好等于截止时刻及超过截止时刻
- **THEN** 仅严格超过截止时刻后才 SHALL 为 overdue，恰好等于截止时刻仍为 open；完成项始终 completed，设备时区不改变判定

#### Scenario: Migrate dated daily items without data loss
- **WHEN** 含已完成、未完成和多行正文的既有单日或跨日记录升级
- **THEN** 原记录 SHALL 保持全天模式、原起止日期、原 ID、所有权、内容、完成、版本与真实时间不变，私有访问限制仍有效

### Requirement: Daily-item lists details and reliable editing

点击日期数字、空白、事项条或溢出入口 SHALL 先打开命中日期事项清单弹层，显示日期、覆盖当天全部事项的可分页/滚动列表、完成控件、必要新增及关闭操作；无事项 SHALL 显示空态并可按该日新增。清单 SHALL 含完成及未完成事项，按创建时间升序、同值按事项标识稳定排序，按真实ID去重，切换完成不跳位。跨日条 SHALL 以实际命中位置对应日期开清单，不固定使用开始日；文本点击才进入详情，完成控件不误触详情。

每日事项标题右侧的加号 SHALL 只打开每日事项创建界面，默认开始日和结束日均为选中日期、尚无选中日期时均用公司今天；起止日期可修改。新建 SHALL 默认沿用全天模式，可切换定时；定时模式 SHALL 要求合法的开始和截止日期时刻，截止不得早于开始。表单 SHALL 在非全天时只接受公司时区下的有效日期和时刻。加号 SHALL 与标题同一行，采用与年月/今天工具一致的圆角按钮形态，以有玻璃感的半透明薄荷绿填充及清晰高光/边框呈现，提供可读名称和可见键盘焦点；不得使用白色填充或继续悬浮在卡片右下方。标题栏入口 SHALL 在320宽窄屏仍可见可操作，不遮挡日期、导航或清单内容，日历底部不保留为旧悬浮按钮专用的空白区。详情可完成/取消完成、编辑起止日期、模式与时刻/正文、经确认删除。所有操作 SHALL 使用真实事项标识。

详情返回及完成操作后 SHALL 恢复原日期清单及滚动位置，清单关闭恢复原日历日期、纵向月份位置及触发焦点；支持按钮、返回/Esc及遮罩关闭且焦点不留在隐藏内容。事项移日后 SHALL 返回原日期清单，更新原范围与新范围的事项条、状态和清单，不无提示跳到目标日。新增、编辑或完成失败 SHALL 保留草稿/原状态并提供重试，取消删除不写入。

更新与删除 SHALL 使用打开目标时取得的版本，版本冲突明确拒绝覆盖并允许回读处理；提交中防重复操作，响应丢失后的相同载荷重试 SHALL 不产生重复事项或重复状态变化。退出、会话失效或切账号 SHALL 清理每日事项缓存、草稿和弹层，旧请求不得覆盖新账号或新的日期查询。

清单/详情 SHALL 展示记录完整起止范围、全天/定时模式及 completed/open/overdue 状态，定时记录可显示必要时刻，单日可简写；从覆盖日进入不把记录改成该日。新日期写入 SHALL 使用显式日期对，正文/完成独立更新不丢范围；旧式 date 改期遇跨日项明确冲突且不缩短。本人隐私、版本、幂等、纯文本和返回/焦点规则继续适用。本要求适用于本次员工Web，Flutter独立验收。

#### Scenario: Open an empty day and create with the floating button
- **WHEN** 用户选择无事项日期，再通过清单或每日事项标题右侧加号新增
- **THEN** 创建界面 SHALL 默认该日期为全天，或由用户切换为定时并填写有效时刻，成功后清单和事项条更新；从未选日期时默认公司今天，不创建任务

#### Scenario: Read every item and return through the layers
- **WHEN** 某日有超过一页事项，用户加载后打开详情并依次返回和关闭
- **THEN** 全部条目 SHALL 可达且不重复，完成项仍在原稳定位置，返回恢复列表滚动、日历纵向位置和焦点

#### Scenario: Edit and delete only the selected item
- **WHEN** 多条内容相同的事项中用户编辑或确认删除一条，或取消删除
- **THEN** 保存/删除 SHALL 仅作用于所选真实标识，取消无写入；移日后返回原日期清单，原范围与新范围各日期事项条及状态正确

#### Scenario: Create and edit a timed daily item
- **WHEN** 用户把每日事项切换为定时，选择开始和截止日期时刻，保存后在截止前、截止时刻及截止后查看
- **THEN** 系统 SHALL 原样回读同一记录的开始/截止时刻和定时模式，日历仍按覆盖日期显示，状态按精确截止时刻判定，非法或截止早于开始的输入不保存

#### Scenario: Preserve drafts and reject stale versions
- **WHEN** 保存遇到网络错误、版本冲突或其他会话已修改/删除目标
- **THEN** 系统 SHALL 保留当前草稿并明确反馈，不静默覆盖新版本、不把编辑转为新增，相同请求重试不会重复创建或重复执行

#### Scenario: Isolate sessions and out-of-order responses
- **WHEN** 用户快速切换日期或在请求未完成时退出、失效及切换账号
- **THEN** 系统 SHALL 清除旧账号事项及草稿，丢弃过时响应，当前日期清单不会被另一日期结果覆盖

#### Scenario: Keep controls usable on compact screens
- **WHEN** 用户在320、390及1440宽度、较矮窗口使用日历、清单、详情和表单
- **THEN** 七列星期及纵向月份 SHALL 可达，长文本可换行，全天/定时、日期时刻控件及标题栏加号和保存/返回不遮挡内容及导航，键盘操作与焦点恢复可用

#### Scenario: Create from the mint glass header control
- **WHEN** 用户在320、390或1440宽度查看每日事项，并通过点击或键盘激活标题右侧的新增按钮
- **THEN** 按钮 SHALL 与标题同一行，使用与年月/今天一致形态及可辨的半透明薄荷绿填充，打开原每日事项创建表单；取消或保存后按原流程返回并恢复正确焦点，不在卡片底部留下浮动按钮或专用空白区

#### Scenario: Preserve a range when completing from a middle day
- **WHEN** 用户从跨日事项中间某天清单完成、取消完成、编辑正文或返回
- **THEN** 操作 SHALL 使用同一真实 ID 并保留完整起止日期、模式及定时时刻，所有覆盖日同步状态，返回仍是原命中日清单与位置

#### Scenario: Reject a stale single-date reschedule on a ranged item
- **WHEN** 未更新的旧页用 date 字段提交对当前跨日事项的改期
- **THEN** 服务 SHALL 返回 409 DAILY_ITEM_RANGE_REQUIRED，不改日期/正文/完成/版本，允许用户回读后使用完整日期对处理

#### Scenario: Open a continued item at its actual hit date
- **WHEN** 用户点击跨周或跨月事项续接条中间某天，再完成事项或进入详情返回
- **THEN** 系统 SHALL 先开实际命中日完整清单，完成只改变同一真实记录，文本点击才进入详情，完成及返回保持清单位置

### Requirement: Calendar task views
日历 SHALL 仅有月、日两种模式，默认月模式，月模式按月、日模式按天前后导航；日模式可保留可点的一周日期行，但 SHALL 不新增独立周模式或整周滑动。Flutter 月模式内的单周展开按 Flutter monthly calendar week expansion and drop feedback 执行，不构成独立周模式。所有月格、日轴、全天区、跨日任务及当日清单 SHALL 仅展示本人当前为有效负责人的正常任务，含已完成任务；本人仅创建、仅组织可见、待创建、未发布和历史通知只读例外 SHALL 不进入日历。日历 SHALL 移除下属日程切换，其他入口合法权限 SHALL 不被收窄。

顶部 SHALL 提供左侧展开、可点年月日期选择及明确“任务表单”入口，侧面板 SHALL 承载月/日切换和本人申请；右下悬浮加号 SHALL 打开原创建表单且不遮挡导航或关键内容。收起后 SHALL 以日历为主体，日模式可回今天，不增加普通名称搜索及统计区。表单返回 SHALL 保留日历模式和日期。

月视图 SHALL 周一至周日排列，保留可调整月格高度、键盘调整、本地保存及最多两行标题截断和时间辅助信息。容量不足 SHALL 显示真实隐藏数量并可打开完整当日清单；月格及清单 SHALL 本人置顶优先，同组开始升序、任务标识稳定排序。置顶 SHALL 不改紧急度、他人顺序或真实时段。跨日/跨周跨度 SHALL 可辨。

月模式任务瀑布流 SHALL 可上下连续浏览前后月份及跨年，按位置补充相邻月份并显示边界，不以月份选择器作为跨月唯一入口；年月选择、回今天及日期导航 SHALL 继续可用。补载 SHALL 保持滚动位置，不重复相邻月边界日内容、不遗漏跨月任务；失败 SHALL 可重试，不把部分数据标为完整。

日模式默认 SHALL 提供可横滚的 00:00—24:00 横向排期轴，每个任务独立一行、整日覆盖也在该轴展示且不重复；同时保留纵向时间轴切换。纵向模式 SHALL 提供可竖滚的 00:00—24:00 完整时间轴及独立全天区，可保留辅助清单。非全天跨日任务 SHALL 按日真实覆盖分类，完整覆盖某业务日者仅进该天全天区，其余逐日在时间轴显示真实覆盖时段，午夜截止不生成次日副本，零时长任务可识别。重叠任务 SHALL 在当天宽度内全量横向分栏，全天任务 SHALL 全量逐项展示或滚动访问，不以五项上限或“+N”隐藏。短任务点击区域 SHALL 不遮挡其他任务或改写真正时段；置顶仅强调。任务背景 SHALL 仅使用有序共用标签集合中第一个标签颜色，不提供私人标签或颜色覆盖，无任何有效或保留标签时统一使用色板外的默认粉色非白底，文字、非纯色关系提示及无障碍名称 SHALL 可读。

左上角 SHALL 打开从左侧进入、仅覆盖日程区域约 40%—45% 宽度的抽屉，不挤压或改变底层日历尺寸，窄屏仍在右侧保留明显日历；内容换行/纵向滚动，不自动全屏。抽屉 SHALL 提供月/日切换、“我的申请”和关闭入口，删除“日历只显示本人当前负责的正常任务，可使用任务表单查看其他授权任务。”；遮罩、返回、Esc 和关闭入口均可收起。打开期间 SHALL 阻止底层误点/误滚动，键盘焦点限制在可操作抽屉内，关闭恢复原日历位置及触发入口焦点，不把焦点留在隐藏内容。

除已完成识别的整条/端点拖动及其键盘操作外，月格日期数字、空白、任务条和 `+N` 的普通点击 SHALL 统一从底部打开当天完整任务清单，不直接进入详情或日模式；跨日条 SHALL 根据实际命中日期而非任务开始日或条首日定位，滚动、调高与双指手势不得触发点击。底部清单 SHALL 展示日期、“查看日视图”和关闭入口，按任务标识去重、含已完成任务，沿用本人置顶/开始时间/稳定标识顺序；空态可按该日期创建。仅清单内点任务打开原详情，关闭详情 SHALL 返回原清单及滚动位置；查看日视图进入该天。关闭清单 SHALL 恢复原月历日期、密度及滚动位置。手柄下拖或正文已在顶部继续下拉 SHALL 可关闭，普通正文滚动不误关；同时保留按钮、遮罩、返回及 Esc 关闭和正确焦点恢复。

在纵向模式，原始全天任务以及起止区间完整覆盖当前公司业务日 `[00:00, 次日00:00)` 的定时任务 SHALL 紧凑展示在当天全天区，且不在该天时间轴重复。首尾不足整天的覆盖仍在时间轴；午夜截止无次日副本，零时长不得误判整天。此归类 SHALL 仅为显示，不更改原始 `allDay`、开始、截止、工期、提醒节点或详情排期，全天区全量可访问，剩余定时任务仍按真实覆盖及完整并发关系分栏。

日历排期交互 SHALL 遵循按视图区分的拖动规则：月历按日绘制并按天调整，日轴按小时，拖动仅在本人视图提供。已发布任务在后续审核中 SHALL 使用独立日历展示投影并显示虚线；申请含新排期时只在提议位置显示，普通详情、任务表单及提醒仍使用有效版，不提前发布提议。

#### Scenario: Filter the calendar without revoking other access
- **WHEN** 管理层有下属任务查看权，本人有仅创建、待创建、历史访问和有效负责的任务
- **THEN** 所有日历区域 SHALL 仅显示本人有效负责的正常任务且无人员切换；其他入口按自身权限可访问，负责人变化生效后 SHALL 刷新日历投影

#### Scenario: Reach sidebar creation applications and task table
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Scroll across month and year boundaries
- **WHEN** 从十二月末向下浏览一月再返回，或选择远处月份继续滚动
- **THEN** 月份边界 SHALL 明确，日程无漏项或重复日内容，跨月跨度和滚动位置稳定，加载失败可重试且当前内容保留

#### Scenario: Preserve adjustable cells and complete overflow access
- **WHEN** 用户用手柄、双指或键盘调整月格高度，查看超出容量的长标题任务
- **THEN** 密度和两行标题 SHALL 可用并持久化设置，真实隐藏数和完整清单始终可达；竖滚 SHALL 不误触调高、开任务或切日

#### Scenario: Show timed cross-day midnight and point tasks
- **WHEN** 某任务从前日 20:00 到次日 10:00，另有午夜截止和零时长任务
- **THEN** 纵向日轴 SHALL 按当天实际覆盖时段竖向绘制，午夜截止无次日副本，零时长可点且不伪造工期，完整覆盖该业务日的定时任务进入当天全天区，部分覆盖仍在时间轴

#### Scenario: Show more than five overlapping and all-day tasks
- **WHEN** 同时段有超过五个定时任务且另有超过五项全天任务
- **THEN** 定时任务 SHALL 全量分栏逐个可点，全天任务可逐项滚动访问，日轴可滚至 24:00；日内不以聚合替代任务，月格仍可保留容量及溢出入口

#### Scenario: Pin and color without moving time
- **WHEN** 用户置顶有标签或无标签任务并切换月/日模式
- **THEN** 月格及清单 SHALL 本人置顶优先，时间轴保持真实时段，标签色或默认粉色跨页面一致，颜色 SHALL 不是关系的唯一提示

#### Scenario: Use the required calendar entry points
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Read a month and open a complete day list
- **WHEN** 用户用手柄、双指或键盘调整月格高度，查看超出容量的长标题任务
- **THEN** 密度和两行标题 SHALL 可用并持久化设置，真实隐藏数和完整清单始终可达；竖滚 SHALL 不误触调高、开任务或切日

#### Scenario: Pin only one's own ordering
- **WHEN** 用户置顶有标签或无标签任务并切换月/日模式
- **THEN** 月格及清单 SHALL 本人置顶优先，时间轴保持真实时段，标签色或默认粉色跨页面一致，颜色 SHALL 不是关系的唯一提示

#### Scenario: Split a timed cross day task
- **WHEN** 某任务从前日 20:00 到次日 10:00，另有午夜截止和零时长任务
- **THEN** 纵向日轴 SHALL 按当天实际覆盖时段竖向绘制，午夜截止无次日副本，零时长可点且不伪造工期，完整覆盖该业务日的定时任务进入当天全天区，部分覆盖仍在时间轴

#### Scenario: Display every overlapping and all day task
- **WHEN** 同时段有超过五个定时任务且另有超过五项全天任务
- **THEN** 定时任务 SHALL 全量分栏逐个可点，全天任务可逐项滚动访问，日轴可滚至 24:00；日内不以聚合替代任务，月格仍可保留容量及溢出入口

#### Scenario: Switch a whole week while preserving weekday
- **WHEN** 用户在日模式按前后日期导航或竖滚时间轴
- **THEN** 导航 SHALL 按天且竖滚不改日期，不再要求整周滑动或独立周视图；一周日期行可点选当天

#### Scenario: Count mutually exclusive relationships
- **WHEN** 管理层有下属任务查看权，本人有仅创建、待创建、历史访问和有效负责的任务
- **THEN** 所有日历区域 SHALL 仅显示本人有效负责的正常任务且无人员切换；其他入口按自身权限可访问，负责人变化生效后 SHALL 刷新日历投影

#### Scenario: Open the default month view
- **WHEN** 用户进入日历
- **THEN** 默认 SHALL 为月模式且仅可在月、日切换，侧栏及日期入口可用，任务仅本人有效负责

#### Scenario: Select a year and month
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Drill from month to week
- **WHEN** 点击月视图日期格
- **THEN** 系统 SHALL 打开当天完整清单，点击独立任务条也打开其点击位置所属日期的当天清单，不下钻独立周视图

#### Scenario: Ignore blank month task space
- **WHEN** 点击月格内无任务条区域
- **THEN** 系统 SHALL 打开当天完整清单，不误创建任务，独立任务条也按点击位置所属日期打开清单

#### Scenario: Drill from week to day
- **WHEN** 用户在保留的一周日期行选择某天
- **THEN** 系统 SHALL 定位该日，日期行不是独立周视图，任务点击不同时触发日期导航

#### Scenario: Ignore blank week task space
- **WHEN** 用户点击日轴空白或在任务区竖滚
- **THEN** 系统 SHALL 不误开任务、创建、切日或切模式，日视图不新增独立周模式或整周滑动

#### Scenario: Switch time granularity
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Keep task clicks distinct from drill-down
- **WHEN** 用户点击日程任务或日期入口
- **THEN** 月格任务点击 SHALL 打开点击位置所属日期的清单，清单内和日模式任务点击仅开详情，日期操作按月/日导航，不误触跨月加载或月格调高

#### Scenario: Navigate and return from a week
- **WHEN** 用户通过一周日期行选日后进入详情并返回
- **THEN** 系统 SHALL 保留所选日和日模式，不新增周模式，回今天及按天导航可用

#### Scenario: Navigate and return from a day
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Render a spanning task bar
- **WHEN** 某任务从前日 20:00 到次日 10:00，另有午夜截止和零时长任务
- **THEN** 纵向日轴 SHALL 按当天实际覆盖时段竖向绘制，午夜截止无次日副本，零时长可点且不伪造工期，完整覆盖该业务日的定时任务进入当天全天区，部分覆盖仍在时间轴

#### Scenario: Render an all-day task
- **WHEN** 同时段有超过五个定时任务且另有超过五项全天任务
- **THEN** 定时任务 SHALL 全量分栏逐个可点，全天任务可逐项滚动访问，日轴可滚至 24:00；日内不以聚合替代任务，月格仍可保留容量及溢出入口

#### Scenario: Distinguish visible tasks
- **WHEN** 用户置顶有标签或无标签任务并切换月/日模式
- **THEN** 月格及清单 SHALL 本人置顶优先，时间轴保持真实时段，标签色或默认粉色跨页面一致，颜色 SHALL 不是关系的唯一提示

#### Scenario: Identify the current user's task relationship
- **WHEN** 管理层有下属任务查看权，本人有仅创建、待创建、历史访问和有效负责的任务
- **THEN** 所有日历区域 SHALL 仅显示本人有效负责的正常任务且无人员切换；其他入口按自身权限可访问，负责人变化生效后 SHALL 刷新日历投影

#### Scenario: Show only task names in bars
- **WHEN** 日历绘制任务卡片
- **THEN** 卡片 SHALL 优先标题及必要关系提示，月格保留最多两行截断与时间辅助信息，不塞入正文进展，详情可读全文

#### Scenario: Order visible task lanes
- **WHEN** 用户置顶有标签或无标签任务并切换月/日模式
- **THEN** 月格及清单 SHALL 本人置顶优先，时间轴保持真实时段，标签色或默认粉色跨页面一致，颜色 SHALL 不是关系的唯一提示

#### Scenario: Fill five monthly task rows
- **WHEN** 用户用手柄、双指或键盘调整月格高度，查看超出容量的长标题任务
- **THEN** 密度和两行标题 SHALL 可用并持久化设置，真实隐藏数和完整清单始终可达；竖滚 SHALL 不误触调高、开任务或切日

#### Scenario: Handle crowded time slots
- **WHEN** 同时段有超过五个定时任务且另有超过五项全天任务
- **THEN** 定时任务 SHALL 全量分栏逐个可点，全天任务可逐项滚动访问，日轴可滚至 24:00；日内不以聚合替代任务，月格仍可保留容量及溢出入口

#### Scenario: Open overflow tasks for one date
- **WHEN** 用户用手柄、双指或键盘调整月格高度，查看超出容量的长标题任务
- **THEN** 密度和两行标题 SHALL 可用并持久化设置，真实隐藏数和完整清单始终可达；竖滚 SHALL 不误触调高、开任务或切日

#### Scenario: Preserve calendar navigation after table return
- **WHEN** 用户展开侧栏、选择日期、切月/日模式、进入表单或本人申请并返回
- **THEN** 对应入口 SHALL 可用，表单返回保留模式日期；悬浮创建可点且不遮挡导航，日模式可回今天，日历无普通名称搜索或统计区

#### Scenario: Overlay a narrow accessible schedule drawer
- **WHEN** 用户在 320px、390px 或桌面打开抽屉并用键盘、遮罩、返回或 Esc 关闭
- **THEN** 抽屉 SHALL 从左侧覆盖日程小半宽，底层尺寸不变且不可误操作；关闭恢复位置和焦点，月/日与我的申请入口可用

#### Scenario: Open a sheet from every part of a monthly date
- **WHEN** 用户分别点日期数字、空白、任务条、+N 及跨日条的中间日期
- **THEN** 系统 SHALL 均只打开实际点击日期的底部完整清单，不直接开详情/日模式，跨日条不固定选开始日

#### Scenario: Return through nested detail and dismiss without losing context
- **WHEN** 用户滚动清单、打开详情再返回，随后普通滚动、在顶部下拉或用手柄关闭
- **THEN** 详情返回 SHALL 保留清单位置，普通滚动不误关；关闭恢复原月历日期、密度、滚动和焦点，查看日视图及空态按日创建可用

#### Scenario: Classify full-day coverage without changing schedules
- **WHEN** 定时任务为周二20:00至周四10:00，另有午夜截止及零时长任务
- **THEN** 纵向模式下周二 SHALL 在轴上显示20:00—24:00、周三仅在全天区、周四在轴上00:00—10:00；午夜截止无次日副本、点任务不全天，原排期、allDay 和提醒不变

### Requirement: Authorized task table page

系统 SHALL 从视图提供“任务表单”二级页面，使用一行一项任务、表头与网格对齐的表格展示本人原始创建、当前有效负责或当前管理且有正常查看权的任务。表格 SHALL 支持纵向及窄屏横向滚动，并使表头、任务名称、返回和分页操作可定位及操作。每项 SHALL 显示任务名称、本人关系、有序负责人、原创建者、创建时间、说明、开始/截止日期时间、执行状态、是否完成、紧急程度、进展备注、当前待审类型/冻结、逾期标记及有权查看的上级任务名称；旧员工 Web 继续展示历史任务已有的完成标准及全天标记，Flutter 表格不展示这两列；长文本可预览并从详情查看全文，全天 SHALL 不伪造时刻，无权父任务 SHALL 不泄露标识或标题。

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

#### Scenario: Flutter 任务表格隐藏退役列并显示父任务名称
- **WHEN** 表格包含无父任务、父任务在其他页、父任务不可见和带历史完成标准的任务
- **THEN** Flutter SHALL 分别显示空占位、父任务有效名称或无权查看提示，绝不回退到内部编号，隐藏完成标准和全天列及对应排序入口，历史记录保留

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

### Requirement: Global task table sorting and counts
表单 SHALL 至少支持按名称、创建时间、开始、截止、紧急程度和执行状态的列头升降序排序并显示方向；默认开始升序，切换新列先升序，同列再次切换降序，同值始终按任务标识升序稳定排列。紧急程度升序 SHALL 为紧急/高/中/低，执行状态升序 SHALL 为待开始/进行中/已完成，原日历置顶 SHALL 不影响表格排序；独立表单置顶 SHALL 先将完整筛选结果分为置顶/非置顶两组，置顶组在前，每组再按当前列/方向和同值 ID 升序排序。筛选、表单置顶分组和组内排序 SHALL 在整个结果集完成后再分页，每页默认 50 条，改变条件/排序回第一页。

表单 SHALL 移除负责、创建、仅可见、待完成审核、已完成、逾期等分类统计展示及仅为该展示进行的无用计算；分页 SHALL 保留完整组合筛选结果总项数、当前页码及翻页操作。总数 SHALL 按任务标识跨日/跨分页去重，不随页大小和排序改变；完成待审仍属未完成，逐行逾期标记仍按当前时刻超过真实有效截止且未完成判断，不因移除统计改变过滤或任务状态。

#### Scenario: Sort all filtered rows before paging
- **WHEN** 超过两页 API 的授权任务分布着不同开始时间、同名、不同紧急程度及状态，用户分别切换六列排序并翻表格页
- **THEN** 各页连起来 SHALL 等于完整筛选结果的表单置顶分组及组内全局排序，同值按任务标识升序，方向可辨；日历置顶不改变该序列

#### Scenario: Count overlapping relationships without duplicate totals
- **WHEN** 唯一筛选结果是一个跨日、本人创建且负责的任务
- **THEN** 分页总数 SHALL 为1，行可保留负责与创建关系标记，不显示各分类统计，不因关系重叠或跨日重复计数

#### Scenario: Recompute counts after all filters
- **WHEN** 用户叠加名称、关系、完成和日期条件，随后翻页或改排序
- **THEN** 分页总数 SHALL 基于完整去重结果，翻页和排序不改变总项数，不展示或单独计算已移除分类统计

#### Scenario: Separate pending completion done and overdue
- **WHEN** 结果中有完成待审、已完成过截止和全天未到/已过有效截止任务
- **THEN** 完成待审 SHALL 仍属未完成，已完成不显示逾期，全天逐行逾期依有效截止判断；分类计数栏不再展示

#### Scenario: Pin a matching task from a later page
- **WHEN** 符合筛选的任务超过两页，用户将后页某项表单置顶并重新读取
- **THEN** 任务 SHALL 按置顶组及组内当前排序参与第一页到末页完整序列，不能只在原页前移，总数不变，不符合筛选的置顶项仍排除

#### Scenario: Keep calendar and table order independent
- **WHEN** 同一任务仅日历置顶、仅表单置顶、两者置顶或取消其中一种
- **THEN** 两种偏好 SHALL 独立保存，表单只受表单偏好分组影响，组内同值 ID 在两个方向均升序，不按最近置顶时间排序

### Requirement: Task table refresh and account isolation
进入表单、主动刷新、应用恢复及成功任务变更后的查询 SHALL 重新取得当前授权正常任务，返回日历 SHALL 按最新有效负责人重建投影；移除负责人但仍有其他权限的任务 SHALL 可留在表单而不留在日历。加载 SHALL 有明确状态，完整加载前不得显示部分结果为完整统计；失败 SHALL 显示错误与重试，无任务与无筛选结果 SHALL 有可区分空态并允许清空条件。

详情及写入 SHALL 使用当前后端权限，失权后的旧详情 SHALL 不能靠缓存继续访问。账号退出、失效或切换 SHALL 清除旧账号表单数据和状态，迟到响应 SHALL 不得覆盖当前会话。未送达/已删除/已撤回/到期消息及历史通知只读入口 SHALL 不向普通表单授予范围。

#### Scenario: Apply effective assignee changes
- **WHEN** 本人被移出已生效负责人但仍为创建者，随后进入表单或刷新并返回日历
- **THEN** 任务 SHALL 仍可在我创建范围找到，且从月/日、全天、跨日条及当日列表全部消失，未批准的负责人提议 SHALL 不提前改变结果

#### Scenario: Revoke all normal access
- **WHEN** 本人正常任务授权被收回但仍保有历史通知，随后刷新或打开旧详情
- **THEN** 普通表单、搜索和计数 SHALL 不含该任务，普通详情 SHALL 拒绝；通知专用只读详情 SHALL 不把任务重新加入列表

#### Scenario: Fail a later page and retry
- **WHEN** 完整任务读取第二页失败，或首次读取结果为空，或条件过滤结果为空
- **THEN** 第二页失败 SHALL 显示可重试错误且不声明部分统计；后两种 SHALL 分别显示无任务和无筛选结果，清空条件 SHALL 可用

#### Scenario: Ignore stale account and refresh responses
- **WHEN** 旧账号或较早刷新尚未完成时切换账号或开始新刷新，旧响应随后返回
- **THEN** 系统 SHALL 只展示当前账号最新有效查询结果，旧行、条件、返回上下文及迟到响应 SHALL 不污染新会话

### Requirement: Role-scoped visibility
系统 SHALL 仅按当前固定组织位置与对象关系检查任务、日志、分析和人员查询，不叠加手工业务角色、授权范围或职位名称。创始人可看公司全部正常任务；部门负责人看至少一位当前有效负责人在本部门的任务、以及本人创建或负责的正常任务；团队负责人按同样规则看本团队及本人创建或负责的正常任务；普通员工仅看本人创建或负责的正常任务。正式业务接管人按接管关系获得接管任务的必要访问/办理权，不冒充原创建者。日志 SHALL 创始人看公司，部门负责人看本人及本部门全部直接/间接下属，团队负责人看本人及本团队员工，普通员工仅本人；同团队或同任务不自动赋予普通员工他人日志权。管理员不自动取得业务权限。列表、详情、搜索、关联、人员筛选、通知跳转及统计明细 SHALL 执行同类权限，待创建隔离优先；历史消息只读例外仅依独立要求生效。

下属资料 SHALL 按实际管理链覆盖全部直接和间接下级，创始人覆盖全公司业务员工；任务选人目录仅提供姓名、部门、团队、职位等必要字段。查看权 SHALL 不自动赋予基础修改、审核或交接代办权。组织调整后所有列表、详情、搜索、关联、计数、分析、候选、审核预览/决定、旧页面提交及幂等重放 SHALL 重新鉴权；旧管理者不得保留旧范围。

#### Scenario: Read a task crossing departments
- **WHEN** 两部门人员共同负责一个已发布任务
- **THEN** 两部门获授权管理者 SHALL 可见，创建者部门 SHALL 不决定任务部门归属；查看权 SHALL 不自动授予派发、修改或审核权

#### Scenario: Separate direct reports from teammates
- **WHEN** 部门负责人查看团队负责人及其员工日志，团队负责人查看本团队日志，普通员工查看同团队同事独立日志
- **THEN** 部门负责人 SHALL 包含直接和间接下级，团队负责人包含本团队员工，普通员工只读本人；其他部门或团队不因共享任务扩权

#### Scenario: Deny unauthorized detail and privacy leakage
- **WHEN** 无权用户直接访问任务、日志、关联、统计明细或他人资料
- **THEN** 系统 SHALL 拒绝或裁剪受限数据；手机号仅本人资料、具备当前资料查看权且层级更高的实际管理链上级所读人员详情，以及本公司独立管理员的员工管理列表/详情 SHALL 可返回，其他 DTO SHALL 不含号码；知晓 ID 或前端角色按钮 SHALL 不授予权限

#### Scenario: Compare role visibility
- **WHEN** 两部门人员共同负责一个已发布任务
- **THEN** 两部门获授权管理者 SHALL 可见，创建者部门 SHALL 不决定任务部门归属；查看权 SHALL 不自动授予派发、修改或审核权

#### Scenario: Prevent unauthorized detail access
- **WHEN** 无权用户直接访问任务、日志、关联、统计明细或他人资料
- **THEN** 系统 SHALL 拒绝或裁剪受限数据；手机号仅本人资料、具备当前资料查看权且层级更高的实际管理链上级所读人员详情，以及本公司独立管理员的员工管理列表/详情 SHALL 可返回，其他 DTO SHALL 不含号码；知晓 ID 或前端角色按钮 SHALL 不授予权限

#### Scenario: Retain own cross-scope tasks and deny teammate access
- **WHEN** 部门/团队负责人创建任务但全部负责人在其他部门/团队，普通员工搜索同团队无关任务
- **THEN** 管理者 SHALL 仍可读本人创建的正常任务，普通员工无关任务不在列表、详情、计数和分析中

#### Scenario: Revoke management access after an atomic move
- **WHEN** 人员调岗后旧上级用缓存、旧请求、旧分析及相同幂等键访问
- **THEN** 所有入口 SHALL 按新组织拒绝旧范围，不返回旧数据或旧成功载荷，新的合法管理链可按当前矩阵访问

### Requirement: Role-scoped task creation and assignment
任何本公司有效员工创建、重提创建申请及后续合法修改负责人时 SHALL 可选择本公司全部有效员工，包括其他部门、直属上级和创始人；候选、提交及批准检查 SHALL 一致，不受旧角色、同团队或旧创建派发配置限制。独立管理员、失效及跨公司人员 SHALL 不作为员工候选。部门 SHALL 使用真实部门，选人 SHALL 按创始人、部门负责人、团队负责人、普通员工的实际直属关系构成可展开树，并支持部门和姓名搜索、有序多选、跨部门保留、确认及取消还原。展开节点不自动选择该人员或其下属，勾选人员不改变展开状态；搜索展示命中人员及必要祖先路径，隐藏或折叠不清空已选人员。

普通员工创建初始负责人 SHALL 为本人，创始人、部门负责人、团队负责人 SHALL 初始为空；用户可移除本人且不自动加回，提交仍至少一位有效负责人。创建审核 SHALL 按创建人及其直属上级规则，不按负责人管理链。需审创建批准前 SHALL 不发布，批准或有理由免审后 SHALL 发布为待开始。候选扩大 SHALL 不授予手机号、日志、全部任务或管理员查看权，不扩大专用交接等非创建权限。

#### Scenario: Assign across departments and upward
- **WHEN** 普通员工给同事、其他部门、直属上级或创始人创建任务
- **THEN** 候选与提交 SHALL 允许本公司有效员工并按创建人直属关系审核，跨公司和失效人员 SHALL 拒绝

#### Scenario: Remove the creator and preserve selection order
- **WHEN** 用户移除初始本人、仅选其他员工并换序或取消选择
- **THEN** 系统 SHALL 不强制加回本人，确认后回读保留顺序、取消还原；创始人、部门负责人、团队负责人初始为空，空列表提交 SHALL 拒绝

#### Scenario: Keep dispatch separate from unrelated access
- **WHEN** 用户选择公司任意员工后访问其手机号、日志、其他任务或提交交接
- **THEN** 系统 SHALL 继续按各对象权限裁决，不因候选可选扩权

#### Scenario: Isolate an unpublished creation
- **WHEN** 需审创建尚未通过、被拒绝、撤销或失效
- **THEN** 任务 SHALL 仅供原申请人跟踪及本次审核人处理，不进入正常列表、日历、首页、搜索、计数和分析；通过或合法免审后才发布

#### Scenario: Select and order authorized assignees
- **WHEN** 用户移除初始本人、仅选其他员工并换序或取消选择
- **THEN** 系统 SHALL 不强制加回本人，确认后回读保留顺序、取消还原；创始人、部门负责人、团队负责人初始为空，空列表提交 SHALL 拒绝

#### Scenario: Enforce dispatch independently from viewing
- **WHEN** 用户选择公司任意员工后访问其手机号、日志、其他任务或提交交接
- **THEN** 系统 SHALL 继续按各对象权限裁决，不因候选可选扩权

#### Scenario: Executive selects assignees across departments
- **WHEN** 普通员工给同事、其他部门、直属上级或创始人创建任务
- **THEN** 候选与提交 SHALL 允许本公司有效员工并按创建人直属关系审核，跨公司和失效人员 SHALL 拒绝

#### Scenario: Manager assigns a departmental task
- **WHEN** 普通员工给同事、其他部门、直属上级或创始人创建任务
- **THEN** 候选与提交 SHALL 允许本公司有效员工并按创建人直属关系审核，跨公司和失效人员 SHALL 拒绝

#### Scenario: Cancel assignee selection
- **WHEN** 用户移除初始本人、仅选其他员工并换序或取消选择
- **THEN** 系统 SHALL 不强制加回本人，确认后回读保留顺序、取消还原；创始人、部门负责人、团队负责人初始为空，空列表提交 SHALL 拒绝

#### Scenario: Search for an unavailable assignee
- **WHEN** 用户搜索不存在、失效或跨公司员工
- **THEN** 候选 SHALL 不提供该人员且有空态，直接提交也拒绝；本公司其他部门、上级及创始人不再因旧角色或范围被排除

#### Scenario: Employee submits a self-created task
- **WHEN** 下层为本人创建任务或移除本人另选他人
- **THEN** 初始 SHALL 选本人但允许移除，至少一位有效负责人；审核按创建人直属上级，仅固定创始人留因免审，其他员工缺直属上级阻断，待审不进入正常区域

#### Scenario: Superior reviews a self-created task
- **WHEN** 当前指定创建审核人批准或拒绝创建
- **THEN** 批准 SHALL 发布为待开始，拒绝保留结果并允许原申请人调整重提，不发布执行任务

#### Scenario: Select company members during a later owner change
- **WHEN** 创建者或正式业务接管人修改已发布任务负责人并选择其他部门或创始人
- **THEN** 候选、提交和生效校验 SHALL 允许公司全部有效业务员工，拒绝独立管理员、失效或跨公司人员，至少一位有效负责人且保持保存顺序

#### Scenario: Expand and select a real hierarchy
- **WHEN** 用户展开多个部门/团队、选择管理人员和员工、折叠祖先后确认或取消
- **THEN** 系统 SHALL 逐层展示真实下级、保留跨分支已选和顺序，确认回写草稿，取消还原；同名人以部门/职位区分，无下级节点不显示展开按钮，目录不包含电话邮箱

#### Scenario: Show candidates without a department or team
- **WHEN** 创建者在负责人树中查看无部门的固定创始人、有部门无团队的负责人及跨团队同名员工
- **THEN** 职位、真实部门和团队 SHALL 分别正确显示；公司层无部门者显示公司层，不将职位或团队冒充部门，不显示空值/多余分隔符，树路径和确认后的选择保持正确

### Requirement: Task structure and attributes
任务 SHALL 展示标题、说明、原创建者、独立创建时间、有序多负责人、起止排期、全天、紧急/高/中/低紧急程度、离散执行状态、当前文字进展、可选父任务及有权读取的相关审核意见。系统 SHALL 不提供抽象任务类型、百分比进度或进度条；父子任务独立执行，父状态不由子任务自动改变或计算百分比。父任务搜索 SHALL 按名称在当前正常可见且无环候选中匹配、允许清空，并独立检查关联详情权限。定时任务 SHALL 使用精确时刻，全天只填写日期且首尾均包含，截止不得早于开始；转交、排期修改与重开 SHALL 不改变原创建者或创建时间。

创建和创建申请重提 SHALL 移除完成标准输入及必填校验，未提供该字段可正常提交；历史完成标准 SHALL 保留展示、合法编辑及审计，不因新建移除而清空。说明区及历史任务仍存在的完成标准编辑区 SHALL 保持至少 234px 最小高度，窄屏其他字段与提交可达。

普通任务详情 SHALL 不展示“当前业务责任方”等内部责任概念，不展示无当前申请对应的固定审核人。实际责任、接管和历史来源仍用于服务端裁决及后台审计。需审提交成功 SHALL 提示该已保存申请的实际审核人；待审申请 SHALL 展示当前审核人，改派后刷新，免审直接显示已生效，阻断时不给出虚构人选。

#### Scenario: Edit task text in expanded fields
- **WHEN** 用户在构建后的实际页面创建或编辑任务
- **THEN** 创建 SHALL 无完成标准输入及必填要求，说明区和历史任务仍存在的完成标准编辑区至少 234px 高，历史内容保留，窄屏其他字段和保存提交可达

#### Scenario: Validate schedules and preserve provenance
- **WHEN** 用户提交定时或全天任务，之后交接、改排期或重开
- **THEN** 系统 SHALL 保存相应时间/日期并拒绝倒置范围，详情只读展示不变的原创建者和创建时间

#### Scenario: Search, clear or reject a parent relation
- **WHEN** 用户搜索父任务、清空或尝试关联自身/任意深度循环/无权任务
- **THEN** 搜索 SHALL 仅返回名称匹配的授权无环候选并提供空状态，清空 SHALL 去除关联，非法关联 SHALL 被拒绝且不可经其详情扩权

#### Scenario: Keep parents independently executable
- **WHEN** 子任务完成或用户打开父子详情
- **THEN** 父任务 SHALL 保持自身状态，可显示有权子任务状态数量但无百分比，任何父/子详情 SHALL 独立授权

#### Scenario: Create a timed task
- **WHEN** 用户提交定时或全天任务，之后交接、改排期或重开
- **THEN** 系统 SHALL 保存相应时间/日期并拒绝倒置范围，详情只读展示不变的原创建者和创建时间

#### Scenario: Create an all-day task
- **WHEN** 用户提交定时或全天任务，之后交接、改排期或重开
- **THEN** 系统 SHALL 保存相应时间/日期并拒绝倒置范围，详情只读展示不变的原创建者和创建时间

#### Scenario: Reject an inverted task range
- **WHEN** 用户提交定时或全天任务，之后交接、改排期或重开
- **THEN** 系统 SHALL 保存相应时间/日期并拒绝倒置范围，详情只读展示不变的原创建者和创建时间

#### Scenario: Preserve task creation time
- **WHEN** 用户提交定时或全天任务，之后交接、改排期或重开
- **THEN** 系统 SHALL 保存相应时间/日期并拒绝倒置范围，详情只读展示不变的原创建者和创建时间

#### Scenario: Search and select a parent task
- **WHEN** 用户搜索父任务、清空或尝试关联自身/任意深度循环/无权任务
- **THEN** 搜索 SHALL 仅返回名称匹配的授权无环候选并提供空状态，清空 SHALL 去除关联，非法关联 SHALL 被拒绝且不可经其详情扩权

#### Scenario: Show no matching parent tasks
- **WHEN** 用户搜索父任务、清空或尝试关联自身/任意深度循环/无权任务
- **THEN** 搜索 SHALL 仅返回名称匹配的授权无环候选并提供空状态，清空 SHALL 去除关联，非法关联 SHALL 被拒绝且不可经其详情扩权

#### Scenario: Inspect a child task
- **WHEN** 子任务完成或用户打开父子详情
- **THEN** 父任务 SHALL 保持自身状态，可显示有权子任务状态数量但无百分比，任何父/子详情 SHALL 独立授权

#### Scenario: Inspect a parent task
- **WHEN** 子任务完成或用户打开父子详情
- **THEN** 父任务 SHALL 保持自身状态，可显示有权子任务状态数量但无百分比，任何父/子详情 SHALL 独立授权

#### Scenario: Inspect an abstract task
- **WHEN** 用户检查任务创建及旧样例
- **THEN** 系统 SHALL 不提供抽象任务类型，旧样例如保留 SHALL 是普通独立可执行任务

#### Scenario: Choose time through a mobile web control
- **WHEN** 手机浏览器内创建、编辑、重开非全天任务，选时分、取消、弹出键盘或切换全天
- **THEN** Web SHALL 统一提供直观时分输入选择，不触发系统大表盘，取消保留草稿且不误提交，跨日、全天、校验和提交值正确；套壳资源同步、容器适配及实际 WebView 验收 SHALL 由接手人另行负责

#### Scenario: Show the saved current reviewer without an internal owner label
- **WHEN** 用户提交后审核人因组织调整变化，或固定创始人合法直接生效
- **THEN** 普通详情 SHALL 无内部责任方及固定审核人行；需审成功提示及待审申请使用当前实际审核人，免审显示已生效，原创建者和创建时间保持真实

### Requirement: Task editing and completion review
系统 SHALL 为正常任务提供统一信息编辑入口，按字段权限显示可编辑内容。当前有效负责人以及创建者在任时的创建者、正式接管后的接管人 SHALL 可申请修改名称、说明、历史已有完成标准、紧急程度、排期、共用标签及父任务；负责人列表的增删、替换及排序 SHALL 仅由创建者在任时的创建者、正式接管后的接管人修改。当前文字进展 SHALL 仍仅当前有效负责人可申请修改，可与其有权修改的其他资料一次提交为一个申请并原子审核生效。创建来源、时间、执行状态及轮次 SHALL 不作为普通编辑字段。仅有正常查看权者保留既有仅排期资格，不因此获得其他字段编辑权；下属浏览上下文 SHALL 依下属工作区要求仅提供评论。完成、交接及重开 SHALL 保持专用流程和原资格，不混入普通信息编辑。

需要他人审核的创建、修改、每次进展、完成、重开及交接 SHALL 先待审；申请人为固定创始人时 SHALL 校验通过后直接生效并保留免审原因，不留本人待审。需审 SHALL 同任务唯一待审并冻结其他任务业务变更（有正常查看权者独立评论除外），只有申请人能撤销；仅停用前未发布创建申请适用专用管理处置撤销并留因，不开放任意业务代撤。修改提议须先撤销再重提。普通详情、任务表单和提醒 SHALL 保留原有效版本，日历仅按待审排期投影显示提议位置与虚线。申请人可看自己的提交内容、状态及结果，只有对应授权审核人可获得原版与提议的专用 diff，服务端必须裁剪字段。

统一编辑 SHALL 对本次实际字段差异逐项检查资格，并在提交、待审刷新和批准时重验；负责人列表未修改不要求其管理权，但无该权者任何换序亦拒绝，不能以纯排期命令夹带其他字段。混合资料与进展修改 SHALL 只建一个申请、一次决定、同事务全部生效或全部保留原版；进展首次合法生效才按原语义从待开始进入进行中，资料单独生效不改变状态。

执行状态 SHALL 为待开始/进行中/已完成，与待审/通过/拒绝或退回/撤销/失效分开。首次进展审核通过或合法直接生效后待开始变进行中；完成通过变已完成、退回变进行中且须意见、撤销恢复提交前状态；当前创建者业务责任方重开可一并提出完整有效排期，通过回到进行中并增加轮次，拒绝/撤销保留已完成。普通修改或进展拒绝/撤销 SHALL 保留原版；待审到期按失效要求保留提交前状态并解冻。

#### Scenario: Freeze and cancel an application
- **WHEN** 多名负责人同时提交进展/完成，或非申请人尝试撤销
- **THEN** 系统 SHALL 最多产生一个待审并冻结其他任务业务变更（独立评论除外），只有申请人可撤销，原创建者或审核人 SHALL 不能替他撤销；仅未发布创建申请适用停用管理处置的受控例外

#### Scenario: Restrict comparison data to the reviewer
- **WHEN** 申请人、审核人及普通任务查看者分别读取同一变更
- **THEN** 审核人 SHALL 可看逐项 diff，申请人仅看提交内容及结果而无专用原版对比字段，普通人在详情/表单 SHALL 只见旧有效版和冻结，日历仅显示允许的排期投影与虚线而不获得完整提议或 diff；固定创始人免审的合法操作 SHALL 已直接生效，不生成待本人决定的申请；历史对比仍仅授权审核身份

#### Scenario: Distinguish completion outcomes
- **WHEN** 负责人提交完成后分别发生通过、退回或撤销
- **THEN** 系统 SHALL 分别进入已完成、进行中或恢复提交前执行状态，退回 SHALL 要求意见，所有路径 SHALL 解除待审冻结并保留结果

#### Scenario: Reopen with a new schedule
- **WHEN** 当前创建者业务责任方对已完成任务提出重开及新排期且全部校验通过
- **THEN** 系统 SHALL 在操作者直属上级批准或固定创始人合法免审后同时发布新排期、进入进行中及下一轮次；任何失败保留原完成状态和排期，其他人无重开权

#### Scenario: Assignee updates progress
- **WHEN** 当前负责人每次新增或修改文字进展
- **THEN** 系统 SHALL 按本次操作者当前直属上级审核；非创始人先待审冻结，固定创始人直接生效并留因，首次进展生效才变进行中，有效负责人可按本要求修改其他资料，但无负责人列表修改权，除非同时具备创建者/正式接管资格

#### Scenario: Show status without numeric progress
- **WHEN** 查看任务状态和进展
- **THEN** 系统 SHALL 展示独立执行/申请状态及文字备注，不提供百分比或进度条

#### Scenario: Creator approves completion
- **WHEN** 当前有效负责人提交完成
- **THEN** 本次操作者的当前直属上级 SHALL 为审核人；操作者为固定创始人时直接生效，否则仅当前审核人可批准，原创建者在正式接管后不再凭原身份决定

#### Scenario: Superior rejects completion
- **WHEN** 指定审核人填写意见退回完成申请
- **THEN** 系统 SHALL 进入进行中并保留意见，不能只因上层身份审核所有任务

#### Scenario: Render authorized field-by-field differences in saved order
- **WHEN** 本次审核人打开仅负责人换序或多字段变更申请
- **THEN** 页面 SHALL 默认只展示后端授权的实际变化字段，每项字段原值在上、新值在下，并完整展示有序负责人，不把换序视为无变化；创建换序不描述为改变创建审核人，申请人及旁观者不因展示扩权

#### Scenario: Reopen an overdue completed task from the web form
- **WHEN** 当前创建者业务责任方对旧截止已过的已完成任务填写重开原因及明确到日期时刻的完整未来排期
- **THEN** Web SHALL 一并提交排期并按操作者直属上级审核及固定创始人免审规则处理，通过则新排期、进行中和新轮次生效且提醒按新轮次排期去重，拒绝撤销失效保留原已完成状态及有效排期

#### Scenario: Resubmit an expired creation as a new request
- **WHEN** 失效创建的原申请人选择修改并重提并调整排期
- **THEN** 页面 SHALL 清楚展示失效及原提议，提交建立新申请并重算创建路线，旧申请保持失效；他人、重复并发重提及旧审核按钮不能复活旧申请或多次生效

#### Scenario: Validate a direct application as strictly as a reviewed change
- **WHEN** 当前创建者业务责任方修改资料或重开，或其作为负责人提交进展/完成
- **THEN** 操作 SHALL 在权限、版本、幂等、有效负责人、排期/截止、冻结、关联全部合法后，由操作者直属上级审核生效；仅固定创始人合法免审时一次生效并留历史和免审原因

#### Scenario: Submit information and progress together
- **WHEN** 当前有效负责人一次修改名称、说明、标签、排期和当前进展，并保留负责人列表
- **THEN** 系统 SHALL 仅创建一个按实际操作者直属上级审核的申请，未批准前普通资料仍为旧版，批准后全部原子生效并保留字段审计及有效进展；拒绝、撤销、失效不得部分发布

#### Scenario: Restrict owner replacement and order
- **WHEN** 非创建者且非接管人的有效负责人更换、增删或重排负责人，或创建者在任/正式接管人合法修改同一列表
- **THEN** 前者 SHALL 在提交和生效阶段均被拒绝且不部分保存，后者 SHALL 按非空、有序、有效员工及原审核规则处理；正式接管不改原创建者

#### Scenario: Preserve special operations and revalidate the applicant
- **WHEN** 用户通过普通信息编辑直接改完成状态、混入交接/重开，或申请人在批准前失去本次变更字段资格
- **THEN** 系统 SHALL 拒绝非法变更或阻断生效，完成、交接、重开仅由各自专用流程办理，免审亦不能跳过字段权限与版本校验

#### Scenario: Stack only authorized changed values
- **WHEN** 审核人查看多字段、仅负责人换序或多标签申请，申请人和普通查看者也读取同一申请/任务
- **THEN** 审核人 SHALL 默认只见变化字段且原值在上新值在下，顺序变化可辨；申请人仅得其提议和结果，普通查看者不得获得专用差异，创建申请无旧版时不伪造原值

### Requirement: Required notifications
系统 SHALL 由真实业务事件产生站内通知，覆盖审核提交/结果、创建生效、基础信息/紧急程度/进展/状态/完成/重开/交接生效、改派、临期、逾期及失效，不用静态样例代替。待创建及未发布结果 SHALL 仅向申请人和对应审核人；已发布任务申请提交 SHALL 只通知本次审核人，申请人可跟踪，不提前告知其他任务人员或提议负责人。已发布结果 SHALL 面向申请人、审核人及相关任务人员，生效通知 SHALL 向当前创建者业务责任方与当前全体负责人；负责人变更还 SHALL 包含新增及被移除人。提醒 SHALL 向当前创建者业务责任方与当前负责人。同次多字段更改 SHALL 一条消息汇总实际变化，保留任务标题、事件、时间及原申请绑定；同事件多身份去重且不排除本人；独立评论通知 SHALL 按评论专用矩阵去重并排除评论者本人。系统推送属于正式要求但本次延期，不得将站内投递声明为系统推送通过。

通知列表 SHALL 默认精简显示所属任务、通知类型、是否已读和通知时间四项，并可切换到含具体摘要的完整模式；正文在详情可读。非任务消息以所属对象或“无关联任务”占位，受限对象不暴露名称。通知类型区分需我审核、结果告知、提醒、评论与其他；需我审核仅包含当前用户仍可办理且未到期的待审消息。手机长标题不遮掉类型、已读和时间。撤回、屏蔽或权限变化 SHALL 不从原始载荷恢复受限内容。

正式接管后 SHALL 以接管人为后续创建者业务责任接收方，原创建者只保留历史来源，不继续承担新的办理/审核责任。固定创始人合法免审 SHALL 不生成待本人审核通知，仍生成真实生效事件和按去重矩阵适用的结果告知。改派与接管 SHALL 更新有效审核通知，旧审核按钮不得恢复失权责任。

#### Scenario: Deliver the submission and result matrix
- **WHEN** 分别提交待创建和已发布修改申请并处理结果
- **THEN** 未发布 SHALL 仅申请人与审核人收到，已发布提交 SHALL 仅本次审核人收到且申请人可跟踪，通过后才通知适用任务人员；他人 SHALL 不获提议内容

#### Scenario: Summarize multiple changes and preserve removed recipients
- **WHEN** 一次批准修改标题、紧急程度和负责人
- **THEN** 同接收人 SHALL 只收到该事件一条含任务标题及实际变动摘要的消息，新旧负责人 SHALL 按事件矩阵接收，被移除人 SHALL 按历史例外查看

#### Scenario: Use actual events without synthetic urgency
- **WHEN** 任务从普通改为紧急或首次发布并产生通知
- **THEN** 系统 SHALL 使用真实标题及实际事件，不添加“临时紧急”类型/标题前缀，站内事件去重 SHALL 不遗漏自通知

#### Scenario: Inspect task change notification coverage
- **WHEN** 分别提交待创建和已发布修改申请并处理结果
- **THEN** 未发布 SHALL 仅申请人与审核人收到，已发布提交 SHALL 仅本次审核人收到且申请人可跟踪，通过后才通知适用任务人员；他人 SHALL 不获提议内容

#### Scenario: Notify on task creation
- **WHEN** 分别提交待创建和已发布修改申请并处理结果
- **THEN** 未发布 SHALL 仅申请人与审核人收到，已发布提交 SHALL 仅本次审核人收到且申请人可跟踪，通过后才通知适用任务人员；他人 SHALL 不获提议内容

#### Scenario: Surface due and emergency notices
- **WHEN** 比例节点到点或紧急程度更改生效
- **THEN** 系统 SHALL 发真实比例临期或实际紧急变更通知，不使用三天重复或临时紧急业务类别

#### Scenario: Notify people affected by assignment changes
- **WHEN** 一次批准修改标题、紧急程度和负责人
- **THEN** 同接收人 SHALL 只收到该事件一条含任务标题及实际变动摘要的消息，新旧负责人 SHALL 按事件矩阵接收，被移除人 SHALL 按历史例外查看

#### Scenario: Surface review and consultation requests
- **WHEN** 产生审核提交或结果
- **THEN** 系统 SHALL 按本次审核人与结果矩阵通知；请示回复按 V2 暂缓，不新增其样例或入口

#### Scenario: Represent urgent work without a synthetic title
- **WHEN** 任务从普通改为紧急或首次发布并产生通知
- **THEN** 系统 SHALL 使用真实标题及实际事件，不添加“临时紧急”类型/标题前缀，站内事件去重 SHALL 不遗漏自通知

#### Scenario: Understand the event without opening its detail
- **WHEN** 查看派发、待审核、进展、完成、退回或逾期通知
- **THEN** 列表 SHALL 在精简模式显示所属任务、类型、已读和时间，完整模式补充实际摘要，待审核动作可辨；受限内容按可见边界裁剪，不由前端重建

#### Scenario: Notify the current business owner after takeover
- **WHEN** 管理员完成正式业务接管，后续有人提交进展或到达提醒节点
- **THEN** 待审核 SHALL 仅送实际申请人的当前直属上级，生效和提醒使用当前业务责任方与有效负责人矩阵，接管人不自动取得审核权；固定创始人合法免审不产生本人待审消息

### Requirement: Personal work logs
日志 SHALL 归作者并按公司业务日期同人同日唯一，新建允许公司今天、昨天、前天，不允许更早或未来；写日志 SHALL 只提供近三天尚未创建且可创建的日期，不提供独立补写按钮；已有日期不进入创建选择，三天均已有日志时提示从详情编辑。编辑 SHALL 通过显式日志标识进入，重复创建冲突不得自动转为编辑或覆盖原记录。日志创建后 SHALL 不改业务日期。冻结 SHALL 为真实首次创建时间加 24 小时，编辑不重置计时，服务端达到冻结点立即只读，跨零点不提前冻结。编辑和删除 SHALL 仅作者且共用该窗口，删除重建 SHALL 不重置首次创建时间或清除同人同日冻结约束。

前后端 SHALL 一致显示可编辑性、冻结时间和重复/到期反馈，旧页面到期提交及并发 SHALL 不绕过限制；存量日志保留真实创建时间，冻结和他人日志不显示正文编辑/删除。新建编辑 SHALL 保留全屏表单、伸展正文和可达保存/返回/关闭，离开恢复其他弹层布局。

日志 SHALL 可选关联一项作者当前正常可见任务，支持名称搜索、空结果和清空，关联详情独立鉴权。创始人看公司、部门负责人看本人及本部门全部直接/间接下属、团队负责人看本人及本团队员工、普通员工看本人，上级不能编辑正文，同团队/同任务不授予日志权；关联任务失权 SHALL 裁剪跳转但保留有权正文。标签 SHALL 同受日志编辑冻结规则，独立评论按评论要求处理。

日志日期转换 SHALL 使用日志模块可访问的统一公司业务日期方法，不依赖日程私有函数或偶然脚本加载顺序。详情“编辑日志” SHALL 传入真实日志标识，写日志及关闭保存入口操作和样式正确；从人员资料进入目标日志 SHALL 使用独立人员工作页/详情按当前日志权限查询，不修改本人日志页范围或恢复旧人员筛选。

Web本人及合法人员阅读入口复用的日志卡片 SHALL 显示完整所属日期（如“2026年11月6日”），今天/昨天/前天按businessDate与公司今天比较。列表 SHALL 按businessDate从新到旧，同日按真实创建时间倒序及ID稳定排序；补写旧日志不因创建较晚提前。详情继续明确显示真实创建时间，首次24小时冻结不变。

#### Scenario: Backfill three dates with a full window
- **WHEN** 今天创建昨天或前天日志且设备与公司时区不同
- **THEN** 日期范围 SHALL 按公司时区判断，日志从真实创建获得 24 小时窗口，三天之外和未来日期 SHALL 拒绝

#### Scenario: Freeze after twenty-four hours instead of midnight
- **WHEN** 昨晚创建日志跨零点但未满 24 小时，随后服务端到达冻结点
- **THEN** 作者前一时刻 SHALL 可编辑删除，到期立即只读且旧页面提交被拒，编辑 SHALL 不延后冻结

#### Scenario: Preserve the daily slot under concurrency and deletion
- **WHEN** 同人同日以不同幂等键并发新建，或窗口内删除重建后跨冻结点重试
- **THEN** 系统 SHALL 最多一篇活动日志且重复反馈明确，重建沿用首次创建时间，冻结后 SHALL 不能重建、编辑或删除绕过

#### Scenario: Preserve full-screen editing and independent links
- **WHEN** 作者全屏写日志、查找清空关联任务、上级阅读或迁移存量数据
- **THEN** 正文和真实创建时间 SHALL 保留，无权关联不泄露信息，上级无正文写权，全屏及退出布局正常

#### Scenario: Write and edit a log in a full-screen sheet
- **WHEN** 作者全屏写日志、查找清空关联任务、上级阅读或迁移存量数据
- **THEN** 正文和真实创建时间 SHALL 保留，无权关联不泄露信息，上级无正文写权，全屏及退出布局正常

#### Scenario: Enforce one log under concurrent distinct keys
- **WHEN** 同人同日以不同幂等键并发新建，或窗口内删除重建后跨冻结点重试
- **THEN** 系统 SHALL 最多一篇活动日志且重复反馈明确，重建沿用首次创建时间，冻结后 SHALL 不能重建、编辑或删除绕过

#### Scenario: Freeze across the midnight boundary
- **WHEN** 昨晚创建日志跨零点但未满 24 小时，随后服务端到达冻结点
- **THEN** 作者前一时刻 SHALL 可编辑删除，到期立即只读且旧页面提交被拒，编辑 SHALL 不延后冻结

#### Scenario: Link, clear or redact tasks independently
- **WHEN** 作者全屏写日志、查找清空关联任务、上级阅读或迁移存量数据
- **THEN** 正文和真实创建时间 SHALL 保留，无权关联不泄露信息，上级无正文写权，全屏及退出布局正常

#### Scenario: Search and link a visible task
- **WHEN** 作者按名称查找日志关联任务
- **THEN** 系统 SHALL 仅返回当前正常有权任务，搜索空结果明确，关联详情独立鉴权

#### Scenario: Clear a linked task
- **WHEN** 未冻结作者清除日志关联
- **THEN** 系统 SHALL 允许无关联并保留正文，冻结后拒绝修改，清除不重置创建与冻结时间

#### Scenario: Show no matching linked tasks
- **WHEN** 日志关联任务搜索无匹配
- **THEN** 系统 SHALL 显示空态且允许不关联，不能泄露无权任务

#### Scenario: Write an unlinked log
- **WHEN** 作者在公司近三天某日新建不关联任务的日志
- **THEN** 系统 SHALL 保存唯一同日日志，不强制关联，自真实首次创建起 24 小时冻结

#### Scenario: Superior reads a subordinate log
- **WHEN** 部门负责人读取间接下属或团队负责人读取团队员工日志
- **THEN** 系统 SHALL 按当前固定组织范围只读正文，上级无正文编辑/删除权，普通同团队成员无他人日志权，关联任务仍独立鉴权

#### Scenario: Regress actual log entry and the selected editor
- **WHEN** 用户在真实服务中通过写日志创建近三天缺失日期、从详情编辑并保存/关闭，随后从人员资料进入某人日志
- **THEN** 系统 SHALL 无 dateKey 作用域异常，真实日志标识及日期正确，人员阅读与本人列表隔离且目标人员不被旧筛选隐藏；三天窗口、同日唯一、首次24小时冻结及删除重建约束仍生效

#### Scenario: Keep creation separate from an existing log
- **WHEN** 今天已有日志、昨天和前天未写，或创建时同日记录被另一请求抢先创建
- **THEN** 写日志 SHALL 仅提供缺失可创建日期，已有记录从显式详情编辑；重复创建保持草稿和明确冲突，不覆盖已有日志、不自动切换编辑，全部日期已写时不打开编辑界面

#### Scenario: Display and sort a backfilled log by business date
- **WHEN** 今天晚些时候补写前天日志，从本人或合法人员阅读入口查看
- **THEN** 卡片 SHALL 显示前天完整所属日期和相对日，排在昨天和今天之后，详情显示真实创建时间，编辑窗口仍从真实首次创建起算

### Requirement: Log page single-content filtering and scroll return
日志功能的Web导航、标题、首页和相关入口 SHALL 统一称日志。日志页 SHALL 仅列当前登录者本人日志，不混入任务创建、审核、申请、请示或他人日志；移除部门、团队、人员及范围内全部筛选。计数、刷新、回顶、账号切换及历史筛选状态 SHALL 始终使用本人范围。

人员资料的已有合法日志阅读 SHALL 使用独立弹层，不切换日志页作者或扩大当前权限；详情回读和返回不得将他人记录混入本人列表。上级只能按服务端现有范围阅读，不能修改他人正文；任务关联与评论仍独立鉴权。无本人日志 SHALL 显示明确个人空态。

日志卡片 SHALL 移除查看与评论按钮，直接点击正文/空白或聚焦后按Enter/Space进入原详情与评论。卡片内编辑及关联任务按钮 SHALL 仅执行自身动作，不能重复打开日志详情。编辑、冻结和评论权限仍由服务端校验。

创建和编辑日志的日期、标签 SHALL 使用一致的字段标题、间距和控件高度；桌面同排对齐，窄屏同列边缘对齐，无截断或横溢。写日志继续沿用先前变更的三天内缺失日期创建入口，已有记录从明确编辑入口进入。

#### Scenario: Search each hierarchy within authorization
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Reset invalid children and restore self
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Use consistent names and the selected log date
- **WHEN** 用户从导航或首页进入日志或执行日志创建命令
- **THEN** 页面 SHALL 统一称日志并只列本人，写日志沿用近三天缺失日期创建，编辑从明确编辑入口进入

#### Scenario: Enter with self and filter a direct report
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Return to the top without mixing workflows
- **WHEN** 用户滚动本人日志并回到顶部
- **THEN** 系统 SHALL 保留本人列表与滚动功能，不恢复人员筛选或混入其他工作流

#### Scenario: Enter the log page
- **WHEN** 用户从导航或首页进入日志或执行日志创建命令
- **THEN** 页面 SHALL 统一称日志并只列本人，写日志沿用近三天缺失日期创建，编辑从明确编辑入口进入

#### Scenario: Select pending reviews
- **WHEN** 用户寻找待我审核事项
- **THEN** 审核 SHALL 从通知中心进入，日志页只写看本人日志，不混入待审标签

#### Scenario: Switch between role-specific content filters
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Invoke a log-page command
- **WHEN** 用户从导航或首页进入日志或执行日志创建命令
- **THEN** 页面 SHALL 统一称日志并只列本人，写日志沿用近三天缺失日期创建，编辑从明确编辑入口进入

#### Scenario: Toggle own logs
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Restore the visible log scope
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Search logs by author
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Show no matching authors
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Keep log finding separate and scoped
- **WHEN** 用户进入日志页，或旧状态仍保存他人、部门、团队与作者搜索条件
- **THEN** 页面 SHALL 不提供作者层级筛选，只显示当前本人日志和正确计数；无本人日志显示个人空态，合法他人阅读仅从资料独立进入

#### Scenario: Return to the top of log content
- **WHEN** 用户滚动本人日志并回到顶部
- **THEN** 系统 SHALL 保留本人列表与滚动功能，不恢复人员筛选或混入其他工作流

#### Scenario: Reset old filters when opening logs from a person profile
- **WHEN** 用户从人员资料进入有权阅读的日志
- **THEN** 日志 SHALL 在独立弹层按当前权限读取，旧筛选不隐藏目标，返回日志页仍只有本人日志

#### Scenario: Keep the log page personal after reading another person
- **WHEN** 上级旧状态指向下属，或通过人员资料阅读下属日志后返回、刷新
- **THEN** 日志页 SHALL 只列本人日志且无人员筛选，条数与本人集合一致，合法人员阅读保留在独立弹层

#### Scenario: Show a personal empty state
- **WHEN** 当前用户无本人日志但有阅读下属日志权限
- **THEN** 日志页 SHALL 显示暂无个人日志，不展示下属正文或提示调整已不存在的人员筛选

#### Scenario: Open details and comments directly
- **WHEN** 点击日志正文/空白或用Enter/Space激活卡片
- **THEN** 系统 SHALL 打开对应日志详情和评论，合法用户可按原权限发表评论

#### Scenario: Preserve nested controls
- **WHEN** 作者点击卡片编辑按钮或有权用户点击关联任务按钮
- **THEN** 系统 SHALL 分别打开该日志编辑或关联任务详情，不额外触发日志详情

#### Scenario: Align metadata in creation and editing
- **WHEN** 在320、390和1440宽度创建或编辑日志
- **THEN** 日期和标签 SHALL 相同控件高度、同排顶边或同列左右边对齐，无溢出；正文及保存关闭入口可用

#### Scenario: Keep workflow and identity boundaries
- **WHEN** 用户回顶、刷新或切换账号后进入日志页
- **THEN** 页面 SHALL 只写看当前用户日志，审核从通知进入，旧账号数据和筛选不能保留

### Requirement: Role-scoped AI map
AI 地图 SHALL 使用当前权限内的真实任务统计、关键词词云和规则建议。创始人公司统计/词云/建议，部门负责人本部门统计/词云及本人任务建议，团队负责人本团队统计/词云及本人任务建议，普通员工本人统计/词云/建议；管理员无默认业务分析权。统计 SHALL 包含任务总数、执行状态、独立待完成审核、逾期未完成及四档紧急程度分布，排除待创建及历史例外。词云 SHALL 从该范围任务标题/说明实际提取，不能固定词表或默认读取私人日志；建议 SHALL 包括与比例临期一致的临期/逾期、排期冲突及高紧急任务，进入或主动刷新 SHALL 更新并标明范围、方法和时间。明细及旧分析读取 SHALL 再检查当前权限。

#### Scenario: Generate personal and department results separately
- **WHEN** 中层进入或刷新 AI 地图，员工查看同页
- **THEN** 部门负责人 SHALL 得到本部门统计/词云与个人建议，团队负责人得到本团队统计/词云与个人建议，员工 SHALL 仅本人数据；均展示真实范围、生成方法及更新时间

#### Scenario: Extract new words and required metrics
- **WHEN** 权限内任务标题出现原固定字典不存在的中文文本，并有待完成、已完成、逾期及不同紧急程度任务
- **THEN** 词云 SHALL 反映真实文本，统计 SHALL 分开待完成与已完成，已完成不算逾期，并展示四档紧急程度分布，日志 SHALL 不作为默认来源

#### Scenario: Refresh suggestions and deny stale details
- **WHEN** 临期/冲突/高紧急任务变化或来源任务授权撤销
- **THEN** 进入或刷新 SHALL 重算相应规则，旧结果明细 SHALL 不泄露撤权任务，历史通知例外 SHALL 不加入分析

#### Scenario: View employee AI map
- **WHEN** 下层进入 AI 地图
- **THEN** 系统 SHALL 使用本人统计、本人词云与个人建议，不再提供部门聚合词云

#### Scenario: View executive AI map
- **WHEN** 上层进入 AI 地图
- **THEN** 系统 SHALL 从当前公司授权真实任务生成统计、词云及公司建议并标明范围/方法/时间

#### Scenario: Scope team analytics independently from personal suggestions
- **WHEN** 团队负责人查看 AI 页面且其本人还创建/负责跨团队任务
- **THEN** 统计词云 SHALL 使用本团队正常授权任务范围，建议针对本人任务；跨团队本人关系不扩展团队聚合范围，私人日志不作为默认来源，撤权旧聚合及明细不得泄露

### Requirement: Minimal profile page
“我的” SHALL 展示本人姓名、部门、职位、独立团队、直属上级和手机号，隐藏与职位混淆的组织身份展示，提供编辑本人头像/邮箱、修改密码、退出；姓名与手机号 SHALL 仅由管理员修改，本人字段不可借混合请求越权修改。组织及授权字段 SHALL 只能通过管理流程维护。管理层下属资料入口 SHALL 覆盖当前实际管理链全部直接和间接下级，不扩大资料范围或开放公司通讯录、资料卡派发按钮。人员详情 SHALL 按账户与联系方式规则独立检查手机号权限。日志 SHALL 继续独立鉴权，部门负责人含本部门全部下级、团队负责人含本团队员工，创始人含全公司。

页面 SHALL 移除员工团队管理入口，不展示员工用户名；创始人公司层、部门负责人部门层、团队负责人/普通员工部门与团队层 SHALL 分别按实际位置展示，不伪造缺失组织字段。手机号与邮箱仅本人及当前实际管理链上级在通过原资料详情授权后可读；目录不得成为全公司联系方式目录。

本人及下属人员资料 SHALL 在单公司场景移除“公司”资料行，仍按真实位置表达公司层/部门/团队。内部身份、职位、部门 SHALL 分别取实际组织数据，不能以职位推导身份、用团队替代部门或展示伪造的“员工 · 部门负责人 · —”。组织或资料更新后重新读取 SHALL 刷新已有人员，只有姓名的摘要不得覆盖完整资料，退出/切换账号及失权不得复用原人员联系方式或旧范围。

本人及授权下属详情 SHALL 增加由管理员维护的可空 hireDate 及统一 tenure（years/months/days/asOfDate）投影；员工只读，不用账号创建时间代替。缺失日期时显示“入职日期未设置”，不能虚构时长；公司今天计算完整经过的年、月、日，闰日/月末按合法周年和月锚点截月末，不用 365/30 换算。普通目录、下属树摘要、负责人候选 SHALL 不附带电话、邮箱、入职日或时长。

员工资料界面 SHALL 隐藏组织身份，包括本人组织信息、下属树、下属资料卡及人员日程/日志工作页。下属树姓名下、资料卡原分散组织/职位信息和人员工作页姓名下 SHALL 统一为真实“部门 ▸ 团队 ▸ 职位”路径；分隔符为朝右小实心三角，末端为实际职位名，缺层省略，不伪造部门、团队、公司层占位或身份，不显示原始空值，不提供路径逐级跳转，窄屏长路径可读。本人组织信息其余不冲突字段继续可读。内部组织身份与位置继续用于授权，不能改用职位名。

本人联系电话、邮箱下方 SHALL 显示“已入职”时长；下属资料卡 SHALL 同样显示联系电话、邮箱、已入职，合法可读字段缺失时显示对应未填写/未设置空态，不因空值隐藏整行，不把联系方式放进人员树。

员工 Web 本人的“入职日期”和“已入职时长” SHALL 仅在“我的”上方本人信息卡各展示一次，不在组织信息折叠区重复出现；组织信息仍展示真实部门、团队、职位和直属上级等原有合法字段。日期缺失的本人信息卡 SHALL 继续显示原未设置空态；除下述时长后缀调整外，授权下属资料卡的入职日期、时长、联系方式、空态及查看权限保持原行为。

员工 Web 本人及授权下属资料卡的“已入职” SHALL 只展示真实年/月/日时长，不附带“（截至 xxx）”或等价日期后缀；入职日期行及缺失日期空态仍保留，后端asOfDate投影及公司业务日期算法 SHALL 不变。

#### Scenario: Read tenure without an as-of suffix
- **WHEN** 本人和授权上级打开有入职日期或日期缺失的本人/下属资料卡
- **THEN** 有值时 SHALL 只显示按原公司日期算法计算的时长，无截至后缀，入职日期仍可读；缺失仍显示原未设置空态，不删除后端asOfDate或扩大权限

#### Scenario: Read and edit the required profile
- **WHEN** 本人打开“我的”并修改联系方式
- **THEN** 系统 SHALL 不显示公司行，显示独立部门/职位/团队字段并保存允许的本人字段，组织/权限修改 SHALL 被拒绝，改密及退出 SHALL 可用

#### Scenario: Open a subordinate within both profile scope and the management chain
- **WHEN** 管理层从“我的”查看直属或间接下属资料和日志
- **THEN** 列表 SHALL 仅含当前资料权限与实际管理链同时允许的下属；详情 SHALL 重新检查资料权和手机号权，不提供派发按钮；间接下属日志 SHALL 按当前固定组织矩阵独立裁决，非管理链人员 SHALL 不出现在该入口

#### Scenario: View profile
- **WHEN** 本人打开“我的”并修改联系方式
- **THEN** 系统 SHALL 不显示公司行，显示独立部门/职位/团队字段并保存允许的本人字段，组织/权限修改 SHALL 被拒绝，改密及退出 SHALL 可用

#### Scenario: Keep identity fields read-only to employees
- **WHEN** 员工尝试从页面或直接 API 改姓名/手机号，同时打开头像、邮箱、改密入口
- **THEN** 姓名/手机号修改 SHALL 被拒绝，其余合法本人维护可用，无员工用户名和团队管理入口；职位改名不改变任何业务权限

#### Scenario: Refresh a known person without losing organization fields
- **WHEN** 已缓存某人员后其组织身份、职位或部门更新，随后收到仅姓名摘要、读取完整资料并刷新
- **THEN** 人员展示 SHALL 使用最新合法完整资料，摘要不将身份重置为员工、不丢真实部门，空值安全表达，手机号邮箱不进入普通摘要缓存；本人及下属资料无公司行

#### Scenario: Read contact details only inside the actual management chain
- **WHEN** 本人、实际直接/间接上级、同级、其他管理链或跨公司人员请求详情或普通摘要
- **THEN** 仅本人及通过原详情授权的实际链上级 SHALL 得到电话/邮箱和入职投影；其他人员不新增读取权，摘要及候选不带这些字段，失去链上资格后旧读取不得继续

#### Scenario: Calculate completed tenure at calendar boundaries
- **WHEN** 入职日为闰日/月末，今天位于周年前后或不同设备时区，或入职日为空
- **THEN** tenure SHALL 使用公司今天及约定的周年/月锚点算法，年/月/日均为完整经过量且不越过今天，缺失为 null，不采用固定天数折算

#### Scenario: Hide identity while retaining actual organization and permissions
- **WHEN** 本人或下属资料、下属树和人员工作页存在完整或缺层组织数据
- **THEN** 界面 SHALL 无组织身份，下属相关位置显示真实部门 ▸ 团队 ▸ 职位，缺层省略，不以身份冒充职位，内部授权和管理员维护权限不变

#### Scenario: Show empty subordinate contacts and tenure
- **WHEN** 合法上级打开电话、邮箱或入职日期为空的下属资料
- **THEN** 详情 SHALL 分别显示对应未填写/未设置空态，有入职日时沿用本人统一算法，普通树摘要仍无联系方式

#### Scenario: Show own employment fields once
- **WHEN** 本人展开或收起组织信息，且入职日期有值或为空
- **THEN** 本人信息卡 SHALL 各保留一行入职日期和时长及相应空态，组织信息中无这两行，合法组织字段仍可读

#### Scenario: Preserve subordinate employment details
- **WHEN** 当前有权上级查看有入职日或缺失入职日的下属资料
- **THEN** 下属卡 SHALL 保留原入职日期、时长值和空态，仅去掉时长的截至后缀，不能因本人去重一起删除下属字段或扩大查看权

### Requirement: Strict prototype scope
本次员工Web改造 SHALL 以2026-11-08更改指导及本增量为准，替换横向事项日历、数量标记、卡片内滚动及其他本轮冲突呈现，未修改业务继续有效。历史PRD、归档A与旧PASS仅作追溯，不代替当前证据；既有Flutter change不作为本次Web交付前置条件。

系统 SHALL 使用真实认证、持久化及事件调度验收，保留五页、任务表单二级页、两种独立置顶、冲突建议、账户维护、停用及正式接管。实施范围 SHALL 为根目录员工前端及确有必要的backend服务修复、演示数据、检查和资源打包；flutter/、android/、android-shell/、桥接、APK构建签名、系统推送均不修改，不重做PC管理端。时间控件 SHALL 使用Web实现，在桌面与手机浏览器验证；震动能力、实际触摸和WebView/APK交付分别报告，无震动能力时保留视觉反馈并记录设备限制，不新增桥接。桌面模拟、API调用成功和Web截图不证明真机震动或套壳交付。请示回复、一人多团队、任务私人草稿、任务取消、公司草稿/定时发布、日志转待办、外部模型与MBTI继续不在本轮。

本轮 SHALL 保持A已交付共享契约兼容，退休员工username登录不得恢复；确有后端修复才最小调整并回归受影响原业务，不把日视图边界施加到通用排期。不改历史归档或现有Flutter change，不以本次Web验收宣称完整Flutter迁移完成。规划、数据准备说明及任务勾选 SHALL 不代替当前独立验证。

本次员工Web SHALL 按本增量交付12项指导的范围内行为，不再以A阶段保留过渡外观作为缺失交互的豁免；本轮未实施的Flutter、桥接和安装包能力继续独立交付。系统推送仍延期，完整站内通知保留。

#### Scenario: Validate against the selected checklist
- **WHEN** 实施者或验证者检查本变更
- **THEN** 验收 SHALL 使用更改指导和本增量规格，不能要求旧周视图、受限创建派发或午夜冻结，也不能宣称尚未实施的 Flutter 已通过；静态示例、旧报告及任务勾选 SHALL 不替代当前真实服务证据

#### Scenario: Keep native Android outside the change
- **WHEN** 检查修改文件和交付记录
- **THEN** `android/` 和 `android-shell/` SHALL 均不在修改范围，资源同步、容器/桥接适配、APK 构建签名、升级及设备验证 SHALL 由后续 B 或各自明确的交付范围负责；共用后端兼容影响 SHALL 如实记录，不将移出范围的事项标为已交付或已验证

#### Scenario: Validate the real service and declared scope
- **WHEN** 实施者或验证者检查本变更
- **THEN** 验收 SHALL 使用更改指导和本增量规格，不能要求旧周视图、受限创建派发或午夜冻结，也不能宣称尚未实施的 Flutter 已通过；静态示例、旧报告及任务勾选 SHALL 不替代当前真实服务证据

#### Scenario: Inspect available actions
- **WHEN** 实施者或验证者检查本变更
- **THEN** 验收 SHALL 使用更改指导和本增量规格，不能要求旧周视图、受限创建派发或午夜冻结，也不能宣称尚未实施的 Flutter 已通过；静态示例、旧报告及任务勾选 SHALL 不替代当前真实服务证据

#### Scenario: Open the split static prototype
- **WHEN** 从文件系统打开旧静态页面或直接读取未构建脚本
- **THEN** 验收 SHALL 使用真实服务、认证、持久化及事件路径，静态内容不视为通过，本次按更改指导及本增量规格判定

### Requirement: Organization and administration

系统 SHALL 提供 PC 浏览器 Web 控制台（`/admin.html`）。独立管理员维护既有员工正式资料与账号、部门、团队、负责人、展示职位和人员位置，并查询完整任务历史、维护公司信息与通知。授权人事可从同一控制台的人事工作区办理获授权的生命周期及档案操作。组织 SHALL 固定为一位 Founder → 每部门一位 Department Head → 每团队一位 Team Head → Employee。每人仅一个位置，不兼任、副职、联合负责人或多管理链，普通员工必须归团队、团队必须归部门。直属上级和层级 SHALL 从位置唯一推导，创始人身份有明确固定依据，不用任意无上级根节点猜测。普通管理流程不提供创始人交接、调任或停用。创始人为公司层、部门负责人为部门层、团队负责人及普通员工为部门团队层。所有业务员工职位必填且仅用于展示，不作为授权来源。每公司一位独立管理员，不占员工位置且无默认员工业务权。

员工 App SHALL 保持五个主导航且不嵌入完整管理员维护模块或人事工作区，管理员入口提示 SHALL 指向真实 PC 管理端。控制台能在窄屏打开不改变其 PC Web 交付定位。独立管理员身份 SHALL 不自动授予员工业务权限。后端 SHALL 仅向人事会话开放办理获授权工作所需的接口，其余原有管理员 API 继续拒绝人事和普通员工。

创建部门或团队 SHALL 同时安排有效负责人，负责人可为首位且唯一成员。可在编辑草稿准备完整结构方案，正式保存不得出现无人负责单位。新员工 SHALL 从独立入职流程同时提交合法位置、职位和首份合同。调岗直接切换，更换负责人同时安排新旧负责人和下属，删除单位先安排人员去向。跨多人或单位调整 SHALL 校验完整最终结果后原子提交，失败保留原组织。并发版本与唯一性校验 SHALL 防止双负责人、无人负责、跨部门团队、环和悬空链，权限版本及待审刷新同事务完成，读取只观察合法旧状态或新状态。

组织调整页面和保存接口 SHALL 只受理部门、团队、岗位负责人和人员位置等组织结构变更，SHALL NOT 接受入职、停用、任务执行交接、任务管理权接管或撤销申请的指令。组织调整 SHALL NOT 自动重写已发布任务的执行负责人、任务管理权或已办结审批。有效待审审核人和可见范围仍 SHALL 随当前组织关系更新。页面 SHALL 只在存在组织异常时展示具体问题和可执行下一步，不常驻「正常」卡或停用、接管、撤销草稿摘要。

旧「角色与授权」、旧自定义业务范围及员工团队管理入口 SHALL 保持移除，不以可编辑旧角色、能力、等级作为任务、日志、分析或原人员查询的第二权限来源。固定四层标记仅可展示。独立的人事访问和客户业务授权不复用旧入口或旧授权规则，也不改变组织岗位或旧模块权限。员工直接调用旧团队、组织或授权写入口 SHALL 被后端拒绝。

获授权的入职办理人 SHALL 在独立入职时提交真实 `hireDate`，独立管理员 SHALL 可在既有员工编辑入口维护该字段。合法 ISO 日期不得晚于公司今天。既有资料编辑时省略保留，允许清除时显式 `null` 表示未设置。存量未知日期 SHALL 保持 `null`，不由账号创建时间填造。日期提交 SHALL 与其他创建或资料字段一起版本校验、原子保存。员工本人和普通业务管理者不得维护，非法或旧版本输入不部分写入或半建账号。

#### Scenario: Maintain an employee through the administrator interface
- **WHEN** 获授权办理人在 PC 办理合法位置的入职并提交首份合同，或提交错误的位置或引用
- **THEN** 合法申请 SHALL 持久化唯一合法位置及推导上级，创始人不要求部门团队，部门负责人不要求团队。缺职位、普通员工无团队、第二创始人或管理员位置及非法引用均被拒绝

#### Scenario: Maintain teams independently of departments
- **WHEN** 管理员创建部门与团队并同时安排有效负责人，负责人是新单位首位成员
- **THEN** 系统 SHALL 允许无普通员工但有合法负责人单位，团队必属部门，每单位一负责人且每人一位置，正式保存无负责人拒绝

#### Scenario: Transfer updates independent scopes
- **WHEN** 管理员调岗或替换负责人，且一个待审申请的申请人直属上级因此改变
- **THEN** 合法完整结构 SHALL 原子生效，旧版本冲突不写入。有效待审 SHALL 改派并撤销旧审核人的权限，可见范围按新结构更新，任务负责人、任务管理权和已办结审批不改

#### Scenario: Refuse lifecycle and task writes in organization adjustments
- **WHEN** 旧客户端向组织调整提交入职、停用、执行交接、管理权接管或撤销安排
- **THEN** 接口 SHALL 拒绝整次保存，不部分执行结构或业务变更。页面只在有组织阻断时显示可处理的问题

#### Scenario: Maintain and reorder company information
- **WHEN** 管理员增改删公司信息或调整展示顺序
- **THEN** App SHALL 只读展示管理顺序，默认按创建时间排序。并发新增也 SHALL NOT 超过十条，业务账号的维护请求 SHALL 被拒绝

#### Scenario: Use the independent PC administration interface
- **WHEN** 管理员在电脑浏览器办理组织、公司信息、离职交接、任务历史与通知管理，或人事和其他员工尝试访问授权范围外的原有管理 API
- **THEN** 管理端 SHALL 承接原管理员流程，人事只能进入人事工作区，员工 SHALL 无法越权调用原有管理员 API，App 不出现管理员或人事工作区，管理员误入业务页提示 SHALL 指向 `/admin.html`

#### Scenario: Manage teams from a restricted employee web entry
- **WHEN** 员工以任意固定身份调用旧团队维护及角色授权写 API
- **THEN** 页面 SHALL 无该入口，后端拒绝写入。只有独立管理员可维护组织，无旧授权范围可扩大其业务权

#### Scenario: Manage notifications in the formal PC console
- **WHEN** 管理员在正式通知栏目查询接收、已读、撤回和保留期并执行撤回
- **THEN** 页面 SHALL 使用真实管理接口，严格少于 180 秒才可撤回，说明不撤销任务申请且不删历史。普通员工直连拒绝，受限上级原内容只读且不恢复跳转审核

#### Scenario: Keep the founder fixed and positions independent of titles
- **WHEN** 管理员改职位名、试图转交或停用创始人，或造出第二负责人
- **THEN** 职位改名 SHALL 仅影响展示。固定创始人管理操作和非法负责人结果被拒绝，身份和业务权始终由合法位置推导

#### Scenario: Maintain hire dates through every formal PC employee path
- **WHEN** 获授权办理人提交新员工入职日期，或管理员编辑既有员工的入职日期
- **THEN** 新入职日期必填，既有资料入口继续允许空值。两个入口采用同一日期校验，回读与本人和授权下属详情一致，并保留组织位置校验和初始密码一次回显

#### Scenario: Keep hire-date updates atomic and administrator-only
- **WHEN** 管理员以旧版本提交姓名或日期，办理人提交非法入职日期，或人事、普通员工及跨公司账号请求维护既有员工入职日期
- **THEN** 系统 SHALL 拒绝越权或非法请求且不部分修改或建号，保留既有凭证、原始时间和组织关系，员工读取接口保持只读

### Requirement: Account password lifecycle
员工账号 SHALL 由获授权的办理人按独立入职流程创建，自助注册关闭；员工使用本人手机号登录，独立管理员使用独立管理员账号名和密码模型。手机号 SHALL 统一规范化并在认证可识别范围唯一，不得歧义登录；非演示升级迁移保留员工 ID、原凭据和业务历史，组织关系按显式合法位置映射转换；非演示不得以新建任意账号替代原身份，演示库可按受控流程重建。获授权办理人创建账号和管理员合法改号 SHALL 同步登录标识，空号与重复号有明确处理反馈。系统 SHALL 生成随机初始密码并强制首次改密；管理员重置密码 SHALL 再次强制改密。新密码 SHALL 至少 10 个字符、含字母与数字且 UTF-8 长度不超过 72 字节。强制改密会话 SHALL 仅可办理本人改密及退出，不能读取或修改业务数据；日常改密 SHALL 校验旧密码，成功后撤销包括当前会话在内的全部会话并要求重新登录。获授权办理人可在本次入职核对登录手机号；管理员 SHALL 可维护已有员工手机号，并在本公司专用员工管理列表及详情读取完整登录手机号；普通目录和审计不得回显他人手机号；本人仅可编辑头像、邮箱和密码，姓名与手机号仅管理员可改。

按 2026-10-19 调整，员工业务中的手机号 SHALL 仅本人及实际管理链上的上级可见；本公司独立管理员另可通过员工管理列表及详情读取完整登录手机号；他人读取 SHALL 同时满足当前资料查看权、同组织有效人员关系及更高组织层级，且仅通过鉴权人员详情返回。邮箱 SHALL 仅本人，以及同时满足当前资料查看权、同组织有效人员关系和更高组织层级的实际管理链上级，在授权人员详情中可见；不因管理员身份自动开放业务邮箱。同级、下属、其他管理链或仅有公司/部门资料范围 SHALL 不因此取得手机号权；管理员仅通过专用同组织员工管理接口读取，不能扩散到业务目录。目录、任务人员摘要、日志筛选、通知、分析、审计、outbox 及普通人员缓存 SHALL 不含号码；历史通知只读例外 SHALL 不授予手机号权。

员工 SHALL 用明确手机号字段登录，以姓名展示、稳定内部标识关联任务/日志/组织/通知，最终员工结构、索引、当前接口字段/解析、生成器、搜索、展示、准备脚本及当前测试不再依赖员工用户名。历史已应用迁移和历史文档不机械删改，但通过新迁移清除最终结构中的用户名及映射残留；不得用手机号充当公开用户名。手机号建号必填、不可清空、规范化且在无租户选择的员工认证范围唯一；管理员改号同步登录键且员工 ID 不变。

管理员凭据 SHALL 独立于员工用户名存储，每公司一个账号，在“管理员账号”区域维护，不出现在员工名单、组织树、任务候选、日志目录或业务审核，不要求员工部门/团队/职位。登录 SHALL 显式区分 employee/admin，不跨类型回退；缺失类型或旧员工 username 载荷返回明确契约错误且不创建会话，拒绝歧义身份及重复员工手机号，保留显式管理员修复入口。改号 SHALL 撤销该员工既有会话，管理员凭据更新也撤销其原会话；首登和密码策略、重置、日常改密规则继续生效。

管理员员工列表、详情及编辑回读 SHALL 显示真实完整登录手机号以核对账号，缺失时明确未设置，不以普通联系电话或公开用户名替代。改号 SHALL 仍规范化并校验唯一性、保留员工 ID、更新登录键及撤销原会话。管理手机号 SHALL 不进入普通人员缓存、任务参与人、候选、日志、通知、分析、审计或事件载荷；读取管理权限和同组织范围必须由服务端校验。

#### Scenario: Initial login cannot enter business pages
- **WHEN** 新员工用生成的初始密码登录并尝试直接访问业务接口
- **THEN** 系统 SHALL 提示必须改密并拒绝业务访问，改密成功后旧会话失效，使用新密码重新登录后方可进入

#### Scenario: Password validation and reset
- **WHEN** 本人提交错误旧密码、少于 10 字符、缺字母/数字或超过 72 UTF-8 字节的新密码
- **THEN** 系统 SHALL 拒绝修改；管理员重置后 SHALL 生成新初始密码、撤销旧会话并恢复首次改密门禁

#### Scenario: Edit contacts without exposing another employee phone
- **WHEN** 管理员录入员工号码或其他用户读取目录、人员摘要、日志筛选、通知及分析
- **THEN** 系统 SHALL 允许管理员授权写入并在员工管理列表/详情读取登录号，其他上述读取结果 SHALL 不含号码；本人资料接口 SHALL 可读取自己姓名/手机号并编辑邮箱、头像，姓名和手机号由管理员维护

#### Scenario: Read phones only through authorized person details
- **WHEN** 本人、直属上级、间接上级、同级、下属、其他管理链上级及管理员读取人员详情
- **THEN** 本人 SHALL 可读自己的手机号；直属或间接上级 SHALL 仅在具有当前资料权且组织层级更高时可读下属号码；本公司管理员 SHALL 仅从专用员工管理列表/详情读取登录号，其余人不获得号码，业务资料权不足 SHALL 拒绝整个详情，邮箱 SHALL 仅本人及上述有权实际链上级在授权详情读取，同级、下属、其他管理链及普通目录不得获得邮箱

#### Scenario: Recheck the management chain after an organization change
- **WHEN** 员工转岗、管理关系变化、链上中间账号失效，或管理链出现环/跨公司引用
- **THEN** 后续人员详情请求 SHALL 按当前有效关系鉴权，旧上级及无法证明有效上级关系者 SHALL 不再获得号码或邮箱；旧页面或缓存 SHALL 不构成继续读取的凭据

#### Scenario: Authenticate the original employee by phone after migration
- **WHEN** 存量员工以手机号及原密码登录，之后合法改号
- **THEN** 登录 SHALL 始终对应原员工 ID 和业务关系，新手机号可登录，旧手机号不再作为其员工登录标识，重复手机号被拒；独立管理员以新独立账号模型和明确身份契约可登录

#### Scenario: Do not publish phone identifiers as usernames
- **WHEN** 读取普通目录、创建候选、日志筛选或通知
- **THEN** 手机号 SHALL 不因成为登录标识而作为公开用户名泄露，手机号邮箱继续遵守资料详情隐私规则

#### Scenario: Use the new phone contract and isolate administrator credentials
- **WHEN** 员工以 phone/密码及 employee 类型登录，管理员以独立账号名/密码及 admin 类型登录；再交换类型或传旧员工 username
- **THEN** 各自合法凭据 SHALL 只建立指定身份会话；错误类型无回退，旧载荷或缺类型明确拒绝，标识/密码跨类型相同不静默选身份

#### Scenario: Reject duplicate phones and preserve administrator repair access
- **WHEN** 导入数据出现重复有效员工手机号且数字管理员账号名与之相同
- **THEN** 员工登录 SHALL 拒绝歧义，显式管理员登录仍只查独立管理员凭据用于修复，不因重复员工号码被阻断或降级到员工

#### Scenario: Remove employee username without breaking internal references
- **WHEN** 新结构生成、当前接口/搜索/脚本执行及存量升级完成后检查员工数据
- **THEN** 员工用户名字段/索引和当前运行依赖 SHALL 不存在，稳定员工 ID、任务日志及操作来源可追溯，目录和审计不泄露手机号

#### Scenario: Let only administrators change employee identity
- **WHEN** 员工提交姓名/手机号修改或管理员合法改号并重置密码
- **THEN** 员工越权修改 SHALL 被拒，管理员改号后新号可登录、旧号失效且 ID 不变，旧会话撤销；重置后重新强制改密

#### Scenario: Verify the stored login phone after an administrator change
- **WHEN** 本公司管理员读取员工管理列表和详情，合法改号并重新读取，同时普通员工或跨组织管理员直连同一数据
- **THEN** 合法管理员 SHALL 在两处看到当前完整登录号，改号后登录键和会话处理按原规则；其他人越权请求拒绝，公共DTO及审计不含新增号码字段

#### Scenario: Keep subordinate email out of summaries
- **WHEN** 实际链上级读取授权下属详情，再读取树、负责人候选、任务参与人摘要，或同级/其他链用户读取该人员
- **THEN** 邮箱 SHALL 仅在当前有权详情出现；所有普通摘要和候选不附带邮箱，其他链/同级无邮箱读取权，账号或组织变化后不得从旧缓存恢复

### Requirement: Ordered reviewer routing and reassignment
创建、创建重提、基础/负责人/标签修改、每次进展、完成、重开及交接 SHALL 统一按实际触发操作的申请人当前直属上级审核。创建者、业务接管人、交接来源人、负责人排序或提议负责人 SHALL 不替代实际申请人。固定创始人的合法操作记录原因免审；其他员工缺少有效直属上级、上级停用/不可审核/跨公司、关系循环或损坏 SHALL 阻断，不跨级、不由创建者兜底、不自审。创始人身份 SHALL 取明确固定组织位置，管理员及任意无上级账号不因此免审。

预览、提交、详情、通知、待审刷新和实际决定 SHALL 使用同一规则并重新检查当前关系。权限范围、单待审冻结、排期/截止、版本、幂等、负责人及关联检查 SHALL 在免审路径同样执行；操作者是任务创建者或业务责任方不构成免审。

现有有效待审以及组织调整后的待审 SHALL 按保存的原申请人当前直属上级重算，记录前后审核人、时间、原因并更新通知；原申请人不因接管而改写。旧审核人立即失权，新增审核人仅取得该申请必要查看及比较权。申请人已停用/失去操作资格或其上级不可用时保持阻断，已终结/过期申请不得复活。已办结决定与历史审核人 SHALL 保留，不追溯改写。

#### Scenario: Preview all creator-based routes
- **WHEN** 任意固定职级员工预览任意类型合法操作
- **THEN** 系统 SHALL 非创始人返回其当前直属上级；固定创始人返回明确免审原因

#### Scenario: Block an unavailable configured manager
- **WHEN** 实际申请人的直属上级不存在、失效、不可审核、跨公司或关系损坏
- **THEN** 系统 SHALL 提交/决定返回可识别阻断，不跨级、不自审、不兜底

#### Scenario: Revalidate after an organization change
- **WHEN** 预览后或待审期间申请人的直属关系变化
- **THEN** 系统 SHALL 按当前上级重算并留痕，旧页面与通知不能授予旧审核人决定权

#### Scenario: Preserve ordered non-creation routes
- **WHEN** 非创建操作更换、排序或跨部门选择负责人
- **THEN** 系统 SHALL 保存负责人顺序，但审核人始终按实际申请人直属上级

#### Scenario: Require explicit non-creation self-review
- **WHEN** 非创始人创建者或业务责任方修改自己的任务
- **THEN** 系统 SHALL 必须交由其直属上级审核，不因创建者/责任方身份直接生效

#### Scenario: Persist order and route the first highest peer
- **WHEN** 同层负责人换序保存
- **THEN** 系统 SHALL 持久化顺序，任何负责人排序不影响申请人审核路线

#### Scenario: Review one's own application explicitly
- **WHEN** 固定创始人提交合法操作
- **THEN** 系统 SHALL 完整校验后直接生效且记录免审原因，不产生本人待审

#### Scenario: Change assignees using the proposed route
- **WHEN** 修改负责人或上级代办下属交接
- **THEN** 系统 SHALL 审核依据为本次点击提交的操作者，上级代办取该上级自己的直属上级；批准前原有效版不变

#### Scenario: Fall back or apply with a documented reason
- **WHEN** 非创始人无有效上级或仅业务责任方可用
- **THEN** 系统 SHALL 阻断并要求修复，不回退创建者/接管人；固定创始人例外须留因

#### Scenario: Reassign after organization changes
- **WHEN** 待审改派、停用、正式接管或截止与旧审核决定并发
- **THEN** 系统 SHALL 只提交一个合法最终结果，按原申请人重算权限并更新通知，不复活终态；接管不更换申请人

#### Scenario: Refresh preexisting pending requests
- **WHEN** 部署新规则时仍有旧规则有效待审
- **THEN** 系统 SHALL 按原申请人直属上级显式刷新并留痕，旧审核人失权，已办结记录保持原样

#### Scenario: Block an inactive applicant
- **WHEN** 原申请人已停用或失去该操作权限
- **THEN** 系统 SHALL 不以当前浏览者或接管人冒充申请人，不免审发布，不复活旧申请

### Requirement: Dedicated task handover
本人或其直属领导 SHALL 可预设交接对象并为其当前负责的任务发起专用交接申请；该权限 SHALL 仅改变负责人及其有序列表，不得用于修改任意基础字段。交接 SHALL 由实际发起交接操作者的直属上级审核，操作者为固定创始人时直接生效，否则审核通过生效，保留原创建者、创建时间、交接来源和全部历史。

专用交接 SHALL 仅允许被交接人本人或其直属上级发起，间接上级不自动代办；预设和接收候选 SHALL 以被交接人的工作关系圈为准：同部门、直属上级、直属下属，固定创始人可选公司全部有效业务员工。独立管理员、跨公司和无效人员不可作为接收人。普通负责人修改可全公司选人 SHALL 不扩大专用交接接收范围。

#### Scenario: A direct manager hands over a subordinate task
- **WHEN** 非原创建者的直属领导为下属的有效任务提交交接
- **THEN** 系统 SHALL 接受负责人交接并按操作者直属上级审核及固定创始人免审规则办理，夹带标题、排期等字段 SHALL 被拒绝；非直属领导 SHALL 无此专用权限

#### Scenario: Handover approval preserves provenance
- **WHEN** 实际操作者的当前直属上级批准交接或合法固定创始人免审直接生效
- **THEN** 系统 SHALL 切换负责人及权限并通知新旧相关人员，原创建者、创建时间及交接来源 SHALL 保留；未通过时 SHALL 保持原有效版本

#### Scenario: Distinguish direct manager handover from indirect management
- **WHEN** 间接上级和直属上级分别为同一下属发起交接，并尝试选择工作圈之外人员
- **THEN** 间接上级 SHALL 被拒，直属上级仅可选被交接人合法关系圈；管理员不代办业务，合法交接也不得夹带标题/排期修改

### Requirement: Deadline expiration of pending applications
系统 SHALL 在提交、决定及定时扫描入口检查适用截止。创建及含排期变更的修改/重开使用提议截止，其他申请使用有效截止；服务端当前时刻达到或超过适用截止 SHALL 不再允许旧申请生效，也不得提交已到期排期。待审跨截止 SHALL 原子地变为已失效、解除冻结、保留原有效内容及提交前状态；未发布任务仍不发布，已完成任务的重开失效仍保持已完成。失效 SHALL 通知申请人与审核人调整后重提；已生效且未完成任务解冻时若超过有效截止 SHALL 补一次逾期提醒。失效、人工决定、撤销与重试 SHALL 只能产生一个终态。

#### Scenario: Reject expired submission and approval before the scan
- **WHEN** 用户提交已到期排期，或在截止后、扫描前批准待审
- **THEN** 系统 SHALL 拒绝过期提交，旧待审 SHALL 失效且不能批准；该终态和解冻 SHALL 持久化，不因错误响应回滚

#### Scenario: Use the applicable deadline and preserve the effective version
- **WHEN** 修改/重开提议更晚截止，或无排期变更的进展申请跨过有效截止
- **THEN** 系统 SHALL 分别使用提议/有效截止，不以原来更早截止提前使改期申请失效；失效 SHALL 不发布提议，保留原版及状态

#### Scenario: Expire and backfill overdue once
- **WHEN** 已发布未完成任务的申请失效且原有效任务已逾期，随后扫描重复执行
- **THEN** 系统 SHALL 分别留存失效与逾期事件，逾期每轮次/排期仅一次；未发布创建 SHALL 仅有失效及重提通知

#### Scenario: Resolve the deadline race once
- **WHEN** 批准、撤销与截止扫描并发处理同一待审
- **THEN** 系统 SHALL 按事务实际检查的服务端时刻只提交一个终态，截止后批准 SHALL 永不生效，旧页面和同键重试 SHALL 不再次改变业务

### Requirement: Proportional schedule reminders
系统 SHALL 按公司时区的计划开始 S、截止 D 和自然经过总工期 T=D-S，在剩余 20%、10%、5% 时各提醒一次，逾期一次；T=0 不发比例提醒，D<S 拒绝。全天开始为开始日 00:00，截止为公司可配置下班时刻，默认 18:00，日历仍含完整首尾日期。完成或待审期间 SHALL 不发常规提醒；生效较晚、解冻或晚扫描跨多个节点 SHALL 只补最近一个已到节点并跳过更早节点，后续节点正常发送；逾期只按逾期处理。去重 SHALL 区分任务、接收人、执行轮次和生效排期，改变开始或截止、全天语义及重开 SHALL 重新计算。公司下班时刻设置 SHALL 用于之后的新排期或排期修订，既有/在审排期沿用提交时快照，设置页 SHALL 明示该生效范围。

#### Scenario: Remind a ten hour task
- **WHEN** 09:00—19:00 的任务持续有效、未完成且无待审
- **THEN** 系统 SHALL 分别在 17:00、18:00、18:30 到点后通知创建者和当前负责人各一次，不在剩余 90% 时发临期提醒

#### Scenario: Skip stale nodes after a late scan
- **WHEN** 首次扫描该十小时任务发生于 18:10，随后 18:20 再扫描并于 18:30 扫描
- **THEN** 系统 SHALL 只补 10% 节点，不在第二次补 20%，并于 18:30 发送 5% 节点

#### Scenario: Reset the schedule identity and handle zero duration
- **WHEN** 仅开始时间调整生效、重开生效，或任务起止相等
- **THEN** 新轮次/排期 SHALL 独立去重；零工期 SHALL 仅在超过截止且未完成时发一次逾期；全天截止配置 SHALL 生效并保持日历完整日期

### Requirement: Notification lifecycle and historical access
通知 SHALL 绑定自己的事件和业务对象，任务业务通知还须绑定任务及适用原申请，评论通知绑定其任务或日志和评论；打开即已读并同步未读数；原申请办结 SHALL 置灰展示其结果且无有效审核按钮，不得转向同任务后续申请。本人删除仅影响本人副本。通知 SHALL 自事件产生时刻起保留三个公司时区日历月，月末截到目标月最后一天，到期时不再可用。业务发起人及有通知管理权的管理员 SHALL 仅在事件产生后严格少于 180 秒时撤回，自动提醒仅管理员可管理；撤回保留提示并移除跳转，普通接收人移除正文，不改变业务、申请或审计；下述受限上级原内容只读例外 SHALL 独立适用。

已送达、未删除、未撤回且未到期的普通任务业务通知（不含评论通知）的原接收人，在失去当前任务权限后 SHALL 仍可读取保留标题/摘要并从该通知进入当前已生效任务的专用只读详情，展示关系/授权撤销提示。此例外 SHALL 不开放提议、diff、受限关联、手机号、他人日志或任何业务操作，不加入正常列表、搜索、计数、首页或分析。未送达消息 SHALL 不因候选接收人记录而授予例外。

通知列表 SHALL 不显示底部刷新/关闭操作栏，并保留头部关闭入口；键盘 Tab 焦点范围 SHALL 包含头部关闭按钮，空列表也 SHALL 可关闭。此列表布局 SHALL 不改变消息详情的业务操作及自动已读要求。

原消息接收人若为业务发起人当前实际管理链上级，且其副本送达时未屏蔽、未个人删除、未过期，撤回后 SHALL 可只读原标题、摘要及变更摘要并显示原因；其他上层、同级、其他管理链或仅管理员身份不因此获员工通知原文。该例外 SHALL 不开放任务/申请跳转、审核、完整载荷、受限提议或手机号，也不得补回送达屏蔽内容。

评论通知 SHALL 始终重验评论存在、未删除且接收人具有所属对象当前正常查看权；任一条件失败，列表/详情 SHALL 隐藏评论正文并移除任务、对象、申请/审核跳转，通知历史任务入口拒绝访问。此约束 SHALL 同样适用于撤回后当前上级只读例外，不能以历史通知或管理链恢复受限评论；不改变普通任务通知独立历史只读例外。

#### Scenario: Close a notification list without footer actions
- **WHEN** 用户打开有消息或空状态的通知列表，并用鼠标或键盘退出
- **THEN** 列表 SHALL 无底部刷新/关闭按钮且无空白操作栏，头部关闭按钮 SHALL 可聚焦及触发，之后其他弹层的页脚 SHALL 正常恢复

#### Scenario: Open an old review notification
- **WHEN** 原申请已完成而同任务产生新的待审，用户打开原消息
- **THEN** 消息 SHALL 标为已读、未读数减少，展示原申请结果并置灰，不能借旧消息办理新申请

#### Scenario: Enforce withdrawal and calendar month boundaries
- **WHEN** 发起人在 179.999 秒或 180 秒撤回，或接收人访问已过三个月期限的消息
- **THEN** 前者 SHALL 可撤回，180 秒及以后 SHALL 拒绝；10 月 31 日产生的消息 SHALL 于次年 1 月 31 日同一公司本地时刻到期，1 月 31 日加三个月 SHALL 截到 4 月 30 日

#### Scenario: Distinguish hide and withdraw
- **WHEN** 接收人删除自己的副本，或发起人在时限内撤回该事件通知
- **THEN** 删除 SHALL 不影响他人副本；撤回 SHALL 对普通接收人移除正文、所有副本移除跳转并保留提示，受限上级仅按专用例外只读原内容；两者 SHALL 不修改任务结果、申请状态及管理历史

#### Scenario: Retain access solely through a delivered notification
- **WHEN** 原接收人被移出负责人/收回授权但仍保有送达消息
- **THEN** 消息标题及实际变更摘要 SHALL 保留，专用入口 SHALL 仅展示有效任务且提示只读；普通详情及所有当前范围查询 SHALL 继续拒绝或排除该任务

#### Scenario: End the exception and block undelivered access
- **WHEN** 消息被个人删除、全事件撤回或到期，或普通事件的任务授权在通知送达前已被撤销
- **THEN** 系统 SHALL 拒绝通过该消息取得历史详情，不因知晓消息/任务/事件 ID 扩权，也不阻止拥有正常权限者从正常入口查看

#### Scenario: Preserve restricted manager access to withdrawn summaries
- **WHEN** 发起人当前管理链上级作为未屏蔽原接收人查看未删除未过期的撤回消息
- **THEN** 页面 SHALL 说明已撤回及只读原因，仅展示允许原标题摘要变更摘要，无任务申请跳转或审核；失去当前管理链资格、送达已屏蔽或消息删除过期不能恢复原文

#### Scenario: Never revive inaccessible comments through old notifications
- **WHEN** 评论被删除、缺失或对象失权后，原接收人或符合撤回上级例外者打开旧通知/历史任务入口
- **THEN** 系统 SHALL 隐藏正文和所有任务/对象/审核跳转并拒绝历史任务入口；普通非评论任务通知仍依其历史只读规则办理

### Requirement: Complete task operation history
管理端 SHALL 可按任务追溯具体字段前后值、有序负责人变化、申请/版本、申请人与审核人、决定意见、改派、失效、交接、完成、重开和无需审核原因。App SHALL 仅展示当前有效资料、有效进展、相关申请及审核意见，不开放完整历史。通知删除/撤回/清理 SHALL 不删除业务历史，历史 SHALL 不包含密码或他人手机号。

历史 SHALL 独立保存固定组织调整、正式业务接管对象/前后责任方、时间、管理员办理人和原因，以及本人直接生效的真实操作者和免审原因；原创建者及创建时间不覆盖，接管任务不标成接管人原始创建。管理员来源 SHALL 可追溯但不伪装成业务申请人或审核人。

员工 Web 任务详情 SHALL 移除历次进展与执行记录时间线，只展示当前有效进展及当前用户有权读取的相关申请/审核意见；员工任务投影 SHALL 不返回历次执行记录集合。相关审核意见不得变相扩成完整历史。记录移出员工端 SHALL 不删除进展、执行或字段审计，管理端完整历史继续可追溯。

#### Scenario: Inspect an ordered assignee change and reassignment
- **WHEN** 管理员查询一个发生负责人换序、改派、失效和交接的任务
- **THEN** 系统 SHALL 展示每次实际变动、前后人选、时间、原因及结果，而非仅事件类型和 ID；App 用户 SHALL 不能查询完整历史

#### Scenario: Retain history after message removal
- **WHEN** 关联消息删除、撤回或到期清理
- **THEN** 全部任务操作记录 SHALL 继续可查，已生效状态 SHALL 保持

#### Scenario: Locate a task in the formal PC history interface
- **WHEN** 管理员从正式任务历史栏目查找或定位任务，不借助调试页
- **THEN** 页面 SHALL 完整展示时间、操作人、字段前后值、有序负责人、申请决定意见、改派、失效、交接、重开和免审原因；普通员工接口访问被拒

#### Scenario: Trace takeover and direct application without rewriting provenance
- **WHEN** 任务创建后发生业务接管、本人直接生效和通知清理
- **THEN** 管理历史 SHALL 保留原创建者/时间、接管前后责任方/对象/办理人/原因及免审记录，通知清理不删除历史，员工仍无完整历史接口权

#### Scenario: Keep current progress without an execution timeline
- **WHEN** 同一任务有多轮进展、完成、重开及审核意见，员工和管理员分别读取
- **THEN** 员工 SHALL 只得当前进展及其有权相关审核意见，无历次执行记录时间线或完整历史接口权；管理员仍可查完整原记录，通知清理也不删除历史

### Requirement: Shared single-select tags for tasks and logs
任务和日志 SHALL 共用本公司标签目录；任务和日志均可选择零到多个不同共用标签并保存稳定顺序。只有固定创始人员工可维护共用标签，其他员工仅在有对象编辑权时选择/清除；管理员和任意无上级账号不取得维护权。任务标签集合 SHALL 跟随任务提议、审核、有效版本和历史，日志标签集合 SHALL 随作者合法编辑直接保存并受原冻结规则约束，不引入日志审核。系统 SHALL 仅提供公司共用标签，移除私人标签和私人颜色覆盖；旧私人目录及覆盖不得自动转为共用标签或公开内容。

任务及日志列表/详情、人员日志和有权查看的任务审核差异 SHALL 显示完整标签集合；改名改色更新当前引用且不重写已记录审计。删除为逻辑删除，禁止新引用，已有版本保留删除时名称颜色及“已删除”标记，可清除替换，不级联删除业务。任务日程 SHALL 使用共用集合第一项颜色，不提供私人覆盖；无标签默认粉色，不因多选改写任务排期。

原任务及日志单标签数据 SHALL 无损映射为一项集合，空值映射为空集合，不改变对象标识、正文、创建时间、日期、冻结或审计。日志接口 SHALL 统一输入标签标识集合、输出有序标签集合，编辑省略标签保留全体，空集合清空；重复标识、跨公司、已移除私人标识、已删除新引用及不支持的请求字段 SHALL 拒绝且不部分保存。项目尚未交付，本次 SHALL 不增加旧单标签客户端兼容、首项投影或双写要求；原生端适配另行处理。

日志多选 SHALL 复用任务色块按钮的选择体验，名称、换行、描边/勾选、可访问状态和键盘行为一致；创建/编辑模式独立，选择关联任务后返回或保存失败保留标签及正文草稿。选中顺序 SHALL 稳定，取消再选按新加入位置，不按目录排序重排。已有删除标签 SHALL 保留快照和位置并可移除，移除后不能再次新挂回。

#### Scenario: Enforce root-only maintenance and single selection
- **WHEN** 创始人、其他员工、管理员维护标签，或任务和日志选择多个标签
- **THEN** 仅创始人 SHALL 可维护共用目录，合法任务及日志多选均按保存顺序持久化；跨公司、已移除私人标识和越权引用拒绝

#### Scenario: Rename recolor and delete a referenced tag
- **WHEN** 集合中的标签改名改色或删除
- **THEN** 当前引用 SHALL 按规则更新，删除保留既有快照标记、禁止新关联，集合其他标签和业务历史不丢失

#### Scenario: Respect review freezing and calendar color
- **WHEN** 用户修改任务标签、查看尚未批准的提议或编辑冻结日志
- **THEN** 多标签 SHALL 整体随操作者直属上级审核规则生效，普通区域保留旧集合，冻结/越权日志拒绝；日程按共用集合首项、默认粉色顺序取色且无私人覆盖

#### Scenario: Preserve legacy and historical tags
- **WHEN** 已有单标签数据升级，或历史任务/日志标签编辑后刷新
- **THEN** 系统 SHALL 无损回读有序全体标签，省略字段不清空集合、空集合显式清除；仅当前查看权限者可读有效标签及授权提议，日志日期和冻结时间不因迁移/编辑变化

#### Scenario: Save and read multiple log tags
- **WHEN** 作者在未冻结日志依次选择甲乙、取消甲、选择丙，保存、刷新并由有权上级阅读
- **THEN** 日志 SHALL 保存并完整显示乙丙，所有授权列表/详情和人员日志顺序一致，不因目录排序或页面切换重排；未授权者不得获得日志或私人标签

#### Scenario: Keep log constraints with collection writes
- **WHEN** 作者提交多标签日志遇到24小时冻结、同日创建冲突、旧版本或网络失败，或上级尝试改标签
- **THEN** 服务端 SHALL 按日志原资格及冻结规则拒绝非法写入且不部分保存，Web保留当前模式的正文/标签/关联草稿，不重置真实首次创建时间，独立评论仍按原规则办理

### Requirement: Flat comments with author control and targeted notifications
有对象当前正常查看权者 SHALL 可在任务和日志详情底部读取、发表平铺评论，显示作者、发表时间和正文，按发表时间顺序稳定分页；评论直接属于对象，不支持楼中楼、子评论或回复层级。作者在仍有对象正常访问权时 SHALL 随时编辑自己的评论，不受日志24小时、任务完成、业务待审限制，无需任务审核；既有后端删除本人评论的能力及权限规则 SHALL 保持，员工 Web 不再提供删除入口或前端删除动作。其他人包括任务负责人或日志作者不能管理他人评论。修改 SHALL 标已编辑，后端删除不再展示正文。

所有读写 SHALL 后端检查当前对象权限及适用作者身份，历史通知只读例外和失权旧页面 SHALL 不取得正常评论读写权。评论不改变进展、任务状态、正文、冻结时间或待审版本。

新评论 SHALL 仅通知任务当前有效全体负责人或日志作者，接收人去重并排除评论者，不额外通知任务创建人、审核人、其他评论者或全体可见人。通知 SHALL 含对象名称和评论用途并定位详情评论区，送达及打开重验对象权限；编辑删除不发新通知，已删除评论的通知 SHALL 不再展示正文摘要。

评论被删除、缺失或对象正常查看权撤销后，其旧通知 SHALL 隐藏正文、任务/对象/审核跳转并拒绝通知历史任务入口；撤回后上级只读例外亦不得恢复受限评论内容。不得将普通任务通知的历史只读例外扩展至评论。

员工 Web 任务与日志共用评论区域 SHALL 保留发表、编辑、已编辑标记和加载更多，不渲染删除控件，也不通过残留前端动作发出删除请求；发表评论标签 SHALL 不附带“（平铺，不支持回复层级）”，仍保持平铺业务语义。

#### Scenario: Keep author editing without a Web delete action
- **WHEN** 作者和其他有正常查看权者打开任务或日志评论，并尝试触发旧Web删除动作
- **THEN** Web SHALL 仅对作者保留编辑，无删除入口/有效删除动作且不发DELETE；发表/编辑有效，后端删除及通知脱敏规则保持，界面无平铺说明后缀

#### Scenario: Comment while business fields are read-only
- **WHEN** 可看他人日志或非负责人但有任务正常查看权的人发表评论，对象已冻结、完成或待审
- **THEN** 评论 SHALL 独立持久化且不改业务字段/冻结点，历史例外或已失权者不得借此访问

#### Scenario: Manage only one's own flat comments
- **WHEN** 作者在24小时后编辑，或通过既有后端API删除自己的评论，其他人尝试管理同条评论或创建层级回复
- **THEN** 仍有对象访问权的作者 SHALL 可操作并显示已编辑或隐藏删除正文，非作者和层级请求拒绝

#### Scenario: Deliver only the targeted new-comment notification
- **WHEN** 评论发表、重试、编辑、删除或接收人失权
- **THEN** 每位有效负责人或日志作者 SHALL 至多获一条且排除评论者，其他角色不额外收到；编辑删除不另发，删除正文不再出现在旧消息摘要，失权者无法借消息取得对象或评论

#### Scenario: Page comments in stable publication order
- **WHEN** 多页评论有同一发表时间且加载时发生编辑删除
- **THEN** 评论 SHALL 按发表时间及稳定标识排序、无重复或越权正文，编辑不改发表顺序，删除正文不再出现

#### Scenario: Preserve comment redaction under new organization scopes
- **WHEN** 组织调整或业务接管后原评论接收人失去对象正常权，或评论删除/缺失
- **THEN** 评论读写及旧通知 SHALL 按当前对象权拒绝或裁剪，撤回后的上级资格不恢复正文/跳转，当前有正常访问权且评论有效者仍可正常读取

### Requirement: Persistent demonstration data for web and administration
系统 SHALL 准备手机号登录的员工演示账号及后端持久数据，按新固定组织重建演示身份与组织关系，业务使用稳定内部标识；十大公司重要事项为十条并能展示列表和卡片等样式，业务数据覆盖通知、待审核、任务表单、部门团队及下属日志任务，足以展示筛选、排序及布局，超两页分页由独立极限夹具验证。同一账号 SHALL 按真实权限连续展示表单与下属日志任务，刷新仍可用，不用前端静态假数据替代，不按记录日期推算新演示日期。

演示组织 SHALL 含固定创始人、至少两个部门且每部门多个团队、完整单负责人/普通员工及必填职位/有效手机号，独立管理员不占员工位置。任务 SHALL 覆盖跨部门多负责人、仅创建不负责、专用交接及正式接管；审核覆盖全操作的操作者直属上级、固定创始人免审直接生效、拒绝、撤销、失效、完成/重开。

默认演示排期 SHALL 以近期连贯业务及少量跨日/周/月为主；跨年、午夜截止、零时长、整日覆盖、超过五项重叠及超两页表单 SHALL 由可单独运行的隔离极限夹具覆盖，不向默认单个员工集中灌入上百条测试任务。默认四人日志 SHALL 留空准备日和前一日，覆盖前天起向前连续三个业务日及部门/团队直接和间接下属的合法阅读；冻结/删除重建及标签/评论/通知撤权边界 SHALL 由隔离夹具覆盖。准备流程 SHALL 显式指定目标演示库，可重复执行而无重复/非法组织，不在应用启动时清空任意数据库；刷新及重启后数据持久。演示重构可替换旧数据，但不是结构约束或升级验证的替代。

默认演示 SHALL 以动画公司项目串联真实四层主角：upper 苏景昕 → middle 苏格拉底 → product-head-1 柏拉图 → employee 亚里士多德，沿用稳定真实账号/内部标识及对应原演示身份。每人约 10–20 条有意义任务作为起点，四人均有自己的事项、近期日志、通知及真实审批/执行流程，其他人员保留合法位置而不专门填充个人业务。共享事件纪、部门/团队/职位和正文 SHALL 与动画主题一致，不用“分页事项/接口检查/待审”等测试或纯状态词拼接冒充默认业务名。

准备 SHALL 指定演示目标库、可重复且不覆盖已有业务修改，普通启动/重启不清库、不随日期重写现有业务。替换旧演示内容只经显式演示重建操作；结构迁移不执行内容重建。默认主线和极限/越权夹具 SHALL 分离，旧有多页/密集/权限验证不能因演示改造而删除。

四位主角 SHALL 各有能在本人首页/日历读取的正常负责任务，约10–20条有意义个人任务作为起点，不能仅以本人创建量证明本人工作可演示。主线 SHALL 通过真实父子任务串联逐级拆解和直属审核；四人均有电话、邮箱、真实格式入职日、适量相互独立的表单/月历置顶、单日/跨日/完成/逾期事项、含补写的近期日志及已读/未读多类型通知。至少准备当天普通短任务及正常逾期任务，不全部灌入跨天任务。

非主角 SHALL 只保留必要合法位置和主线协作关系，不专门填充个人日志或无关测试业务；冻结/删除重建、撤权及极端密度等专用验证用隔离夹具承接。默认业务名 SHALL 不以“待审/已拒绝/权限验证”等纯状态或测试措辞填充。

检查准备 SHALL 明确准备日、目标库及版本；旧库重复准备不默默改期、不清库或覆盖用户修改。需更新主线时 SHALL 显式选择新空演示库或明确受控重建，不把普通重复准备当成重建成功，旧库保留可回退。

默认演示 SHALL 至少有四个名称和颜色可辨且实际用于主线任务首位的公司共用标签，至少两条任务及两篇日志分别关联两个或更多共用标签，四主角正常业务路径中能实际读取这些样本；同时保留单标签或无标签对照，不以增加无关任务量代替多标签展示。任务各呈现 SHALL 沿用有序首标签取色，详情及日志展示完整有序标签集合，不新增私人覆盖或改变权限/冻结规则。

显式运行演示启动脚本且不带保留参数 SHALL 延续现有默认行为：重建指定演示库并以当前构建种子准备初始数据，重建后可见上述标签样本；带保留参数或单独重复准备已准备库 SHALL 保留已有编辑，不自动补写或清理旧内容。采用跳过构建模式时 SHALL 明确需先取得含新种子的构建产物。演示内容准备 SHALL 不重建普通业务库，不自动升级旧演示内容；数据库结构迁移不得被用于重建演示内容。

默认演示员工及独立管理员登录密码 SHALL 为 `111`，各默认准备/启动入口及文档保持一致，显式演示密码配置仍可覆盖；这仅指演示应用账号默认登录密码，不修改数据库连接凭证、不放宽正常业务账号密码维护规则，也不因保留模式、重复准备或普通启动重置已有账号密码。

本轮新增可见行为 SHALL 各有少量真实持久记录可演示，优先复用既有主线：至少一个主角的任务看板前十项内有1–2条未完成逾期任务，清单呈现红底而预览无红底，并有普通任务对照；至少1条事件纪正文在常用窄屏超过两行，展示省略及展开/收起；至少1条可整体拖动的跨日事项及1条表单置顶任务。缺样本时 SHALL 优先调整种子已有内容或补1–2条普通业务记录，不为每种交互增加一批任务；排序同值、极端溢出、并发和越权验证仍用隔离夹具。

#### Scenario: Use the new default demo login without changing database credentials
- **WHEN** 当前构建在明确空演示库首次准备，使用员工手机号和独立管理员账号登录，再改账号密码并以保留模式重启或重复准备
- **THEN** 首次默认登录 SHALL 接受111且支持显式覆盖；数据库连接配置不变，后续保留/重复准备不重置已编辑密码或业务数据

#### Scenario: Demonstrate the small set of new interactions
- **WHEN** 用当前种子显式准备，以真实主角账号查看首页/看板清单/事件纪/事项/任务表单并刷新
- **THEN** 真实记录 SHALL 展示逾期红底仅在清单、长正文两行及独立展开收起、跨日事项整体拖动持久化、置顶蓝底；复用旧样本且补充保持少量，不能仅靠截图、前端硬编码或隔离测试库证明默认demo可演示

#### Scenario: Run a continuous demo after refresh
- **WHEN** 选定手机号账号登录后展示首页、通知、审核、表单和下属日志任务并刷新
- **THEN** 同一账号 SHALL 有对应合法数据权限，十条公司事项及业务数据仍在，可实际筛选排序分页，不需伪造身份

#### Scenario: Prepare a complete repeatable new-model demonstration
- **WHEN** 在显式指定的演示库连续准备两次并重启，使用四层账号及独立管理员展示
- **THEN** 系统 SHALL 不重复插入，默认主线的规定组织、审核、接管和日历用例可实际操作，独立极限夹具可验证超过两页表单，标签/评论/通知/日志及十条公司事项持久，无前端伪造身份或静态结果

#### Scenario: Follow the four real animation roles
- **WHEN** 四位主角依次真实登录展示自己工作、逐级派发/进展/审核、下属资料和公司事件纪
- **THEN** 姓名/位置/职位/上级链及稳定账号 SHALL 来源于持久数据，各人有连贯业务及合法本人数据，不能前端假改身份/姓名或用虚假状态替代真实申请

#### Scenario: Preserve edits and keep extreme fixtures separate
- **WHEN** 在显式演示库准备两次、修改一条业务再重启，并另外运行多页/密集场景
- **THEN** 普通准备/重启 SHALL 不覆盖修改或重复插入，极限数据仅在隔离夹具出现，默认四人仍各约 10–20 条有意义任务，结构迁移和普通启动不重置演示库

#### Scenario: Demonstrate every protagonist's own work and task chain
- **WHEN** 四人分别登录本人首页、日历、表单、资料、日志和通知，再逐级浏览下属
- **THEN** 各人 SHALL 有近期正常负责任务，入职时长及两种置顶可展示，父子任务和审核真实可操作，不把员工负责的任务误算成所有上级的本人工作

#### Scenario: Exercise the new Web interactions using real records
- **WHEN** 在明确准备日演示事项三态、补写日志、置顶、通知筛选及当天短任务拖动
- **THEN** 规定样本 SHALL 实际存在并持久化，完成及申请走真实业务，名称无纯界面状态填充，日内拖动不因样本全跨天而不可演示

#### Scenario: Prepare a current dataset without resetting edited data
- **WHEN** 旧准备库已有用户修改，需按新准备日检查，再重复准备并重启
- **THEN** 普通准备 SHALL 保留旧日期和修改，仅显式新空库或受控重建形成新主线，目标/日期/版本可核对，新库重复执行无重复，旧库可回退

#### Scenario: Demonstrate multiple tags on tasks and logs
- **WHEN** 正常重建演示库后以真实主角账号打开公司标签、至少两条多标签任务和两篇多标签日志
- **THEN** 目录 SHALL 有至少两种颜色可辨标签，任务和日志均持久返回两个以上有序引用，详情展示全部标签，任务月/日/清单取同一首标签颜色

#### Scenario: Rebuild for new samples while keeping preservation semantics
- **WHEN** 用当前构建默认启动演示，再修改业务并使用保留参数或单独重复准备
- **THEN** 首次重建 SHALL 产生多标签样本，后续保留操作不覆盖修改或重复插入，普通业务库不受影响，跳过构建不被误认作已加载新种子

#### Scenario: 留出现场写日志的两个日期
- **WHEN** 显式重建后四位主角在公司准备日进入写日志
- **THEN** 每人 SHALL 可选今天和昨天，前三篇历史日志可读，正常客户端仍不能新建早于前天的日志，重复准备保留现场新增内容

#### Scenario: 主线任务展示多种颜色
- **WHEN** 浏览四人现有任务和日志
- **THEN** 主线任务 SHALL 合计展示至少四种实际首标签颜色，含单标签、多标签及无标签任务，保留两篇多标签工作日志

### Requirement: Atomic employee deactivation and formal business takeover

管理员 SHALL 在同一离职提交中处理未完成任务的执行负责人、部门/团队负责人继任及下属位置、本人待审申请、他人待审审核改派和已发布任务管理权，并停用账号和撤销会话。固定创始人不允许普通离职。接手人和接管人 SHALL 是本公司有效业务员工且不能是离职人；独立管理员不获得任务执行、管理或审核权限。

当前未完成任务 SHALL 在提交后保留至少一位有效负责人。有其他有效负责人时，管理员 SHALL 可明确选择仅移除离职员工，也可指定接手人；没有其他有效负责人时 SHALL 必须指定接手人。此离职动作 SHALL 只调整该员工的执行指派、记录原因和前后负责人，不改任务内容或当作普通任务申请获批。已完成任务的历史执行负责人 SHALL 保留，重开时按现行规则校验。

附属于该员工的已发布任务管理权 SHALL 逐项转移，包括已完成任务，不因其同时是执行负责人而合并。正式接管 SHALL 留存对象、前后责任方、办理人、时间和原因，不覆盖原创建者、创建时间或历史来源，同任务只允许一个当前管理权持有人。接管人 SHALL 获得现有正常访问、任务资料/负责人修改、重开及适用的软删除权；不自动成为执行负责人、原创建人或审核人，不计入其「我创建」。已软删除任务不作为需要重新分配的活跃对象，其历史保留。

管理员确认后，离职员工本人提交且仍有效的待审申请 SHALL 以「因离职撤销」统一办结，保存原申请人、申请记录、办理人、时间和原因，不冒名转交、通过或伪装成自然到期。已批准、已撤销或已过期的申请 SHALL 不改写。由离职员工负责审批的他人待审 SHALL 按原申请人的当前直属上级改派，原审核人失权；不得自动撤销或由任务接管人兜底。若仍有效的第三方申请在最终结果中无法合法改派、包含离职拟任负责人或与交接后的任务版本冲突，SHALL 提示具体申请及阻断原因，不静默替换拟任人、改写提案或撤销申请。

系统 SHALL 重新校验申请状态和截止、任务及组织版本、继任、有效接手/接管人及全部最终结果。交接、接管、申请撤销/改派、岗位继任、会话撤销及相关历史通知 SHALL 原子提交；任何必要项缺失或冲突 SHALL 拒绝整次离职，保留未提交状态与原数据。普通员工端交接和审核仍按现行授权及审批执行。

#### Scenario: Keep a live task assigned when an employee leaves
- **WHEN** 一项任务还有其他有效负责人，另一项任务只有离职员工一位有效负责人
- **THEN** 第一项 SHALL 可仅移除离职人或选择接手人，第二项 SHALL 拒绝缺接手人的提交；成功后保留有序有效负责人及交接记录

#### Scenario: Take over published work without impersonating its creator
- **WHEN** 管理员为包含已完成任务的已发布任务逐项指定有效接管人
- **THEN** 接管人 SHALL 获后续管理权，原创建者及创建时间不变，接管人不自动加入任务负责人或取得审批权，管理员不获得业务权

#### Scenario: Reopen taken-over completed work with active assignees
- **WHEN** 已完成任务保留已停用的历史负责人，接管人重开并提交有效负责人及完整未来排期
- **THEN** 系统 SHALL 按实际申请人直属上级审批及固定创始人免审规则办理，保留创建来源并增加执行轮次；缺有效负责人、排期或版本冲突时不生效，不自动把接管人加入负责人列表

#### Scenario: Withdraw own pending requests and reassign others
- **WHEN** 离职人同时提交了不同类型的有效待审申请，并审核其他员工的待审申请，且确认统一撤销本人申请
- **THEN** 只有本人有效待审 SHALL 标记为因离职撤销并留痕，撤销与停用共同生效；其他仍合法的待审 SHALL 改派并保留原申请人、原提案与改派记录，已终结或到期的申请不复活

#### Scenario: Deactivate an employee only after all responsibilities are arranged
- **WHEN** 缺继任、有效接手人、管理权接管人、本人撤销确认，或存在无法改派/涉及离职拟任人的他人申请、待审决定或版本冲突
- **THEN** 系统 SHALL 指出受阻对象，拒绝整次离职，不部分改派、交接、停用或撤销会话

#### Scenario: Refresh valid reviews and revoke old authority atomically
- **WHEN** 离职接管、组织调整、旧审核决定、截止扫描或相同请求重放发生竞争
- **THEN** 系统 SHALL 仅提交一个合法最终结果，有效申请按原申请人当前直属上级刷新并留痕，旧审核人和停用会话立即失权，过期或终态不复活，固定创始人免审只在全校验后直接生效

### Requirement: Convergent organization and identity schema upgrades
系统 SHALL 通过新增数据库迁移达到固定创始人/组织位置、必填展示职位、独立管理员、员工用户名清理及业务接管目标结构；不修改已应用历史迁移。新建库与从当前结构升级的库 SHALL 获得一致最终结构与约束，不要求必须重建演示库才能运行。

非演示升级 SHALL 保留稳定员工和业务历史标识，以显式映射处理旧组织；无法证明的创始人、负责人、位置、管理员或重复手机号 SHALL 报告并阻断相关正式业务，不任意猜测、不赋予免审或旧授权。迁移准备/修复不依赖员工用户名生成或残留旧授权。最终结构 SHALL 以外键、唯一性、位置约束和完整结果事务防止非法关系，账号拆分后管理操作来源仍可追溯。

#### Scenario: Compare fresh installation with an upgraded database
- **WHEN** 分别在隔离空库执行完整迁移、在当前版本结构及映射数据上执行新增迁移
- **THEN** 最终组织/身份/接管结构和约束 SHALL 一致，无员工用户名字段/索引和旧授权运行依赖，升级保留业务内部标识、原始创建来源及管理员审计

#### Scenario: Block an unresolvable mapping without fabricating identity
- **WHEN** 升级发现缺失负责人、孤立根节点、重复手机号或管理员与员工来源不能合法拆分
- **THEN** 系统 SHALL 报告具体映射阻断并提供受控管理员修复，未解决前相关正式业务不开放，不猜测创始人/上级、跳过外键或以无人审核直接生效

### Requirement: Notification list presentation and combined filters
通知中心 SHALL 提供精简/完整显示切换及“全部/未读/已读”和“全部/需我审核/结果告知/提醒/评论/其他”组合筛选。筛选针对当前全部可见通知，先过滤后分页/计数，保持时间倒序稳定排列；全局未读数不受筛选影响。打开消息才标已读，切换筛选不标已读，详情返回保留条件；账号切换清除旧会话数据。

实际生成的临期20%、10%、5%及逾期提醒 SHALL 归“提醒”，详情用途与列表、筛选、分页总数 SHALL 一致；不能因事件名格式不同落入“其他”。修正既有消息的读取分类 SHALL 不重投递、重复计数或改变已读状态。

Web类型 SHALL 用顶部“全部、需我审核、结果告知、提醒、评论、其他”六标签，窄屏横向滑动、当前类型选中明确。已读 SHALL 用紧凑“全部/未读/已读”分段，与类型组合；筛选区固定在消息列表上方，滚动时仍可用，有类型或已读条件才显示“重置”，不再并列三个下拉框。

精简/完整 SHALL 用同一个直接切换的小图标按钮，精简为简单几何、完整为更繁复可辨几何，有足够触摸范围和当前模式可访问名称。精简突出对象名、用途、时间，完整补充原合法摘要；未读用圆点及字重，已读适当弱化，不仅靠颜色。详情返回 SHALL 恢复类型、已读条件、模式及有效列表位置，并按当前筛选反映已读变化。

员工 Web 通知列表窗口 SHALL 固定为当前视口下既有响应式最大可用高度；同一视口中切换类型、已读条件、精简/完整模式，以及加载、空结果、失败/重试或分页过程中，外框高度和位置 SHALL 保持稳定。内容不足时保留空间，内容超出在窗口内部滚动，筛选区保持可达；视口变化后按新的可用高度适配，不超出安全区域。此固定高度仅约束通知列表，不将通知详情或其他弹层强制改为相同高度。

#### Scenario: Filter across page boundaries
- **WHEN** 目标消息位于后续页，用户同时选择未读与结果告知
- **THEN** 列表 SHALL 返回完整匹配集合及正确总数，明确区分无通知与无匹配，并支持清空筛选

#### Scenario: Require actionable review classification
- **WHEN** 原待审已办结、过期、改派或撤回，用户筛选需我审核
- **THEN** 该消息 SHALL 不再列为当前需我审核，结果消息按结果类型可查；旧提交事件归其他且不能伪装成新结果事件，权限变化不恢复隐藏正文

#### Scenario: Return after opening an unread notification
- **WHEN** 用户从未读筛选打开详情后返回
- **THEN** 已读状态和未读数 SHALL 更新，原筛选保持，该消息退出未读集合；精简行突出所属对象、用途和时间，以圆点及字重区分未读

#### Scenario: Classify actual reminder events across pages
- **WHEN** 收件箱多页中有真实临期20%、10%、5%和逾期事件，用户组合选择提醒及已读条件
- **THEN** 全部合法匹配消息 SHALL 归提醒且完整计数，详情表明提醒用途，其他分类不重复包含；修复前已存在消息同样正确，不重新发消息或标已读

#### Scenario: Keep narrow-screen filters available while scrolling
- **WHEN** 手机组合选择需我审核及未读，滚动消息后切换显示模式
- **THEN** 六标签 SHALL 横向可达，分段及单图标仍可操作，图案/名称反映模式，有条件才显示重置，切换不标读且全局未读不变

#### Scenario: Restore mode filters and position after reading
- **WHEN** 从某类型完整模式清单打开消息后返回
- **THEN** 条件与模式 SHALL 保留，恢复有效滚动位置，未读集合变化时回合理相邻位置，不重置为全部消息

#### Scenario: Keep the notification frame stable for every result state
- **WHEN** 同一视口中依次查看多条通知、单条结果、无匹配、加载中和失败状态，并切换精简/完整及重置条件
- **THEN** 通知列表窗口 SHALL 保持相同高度和位置，内容可内部滚动且筛选可达，不随结果数量收缩

#### Scenario: Adapt the fixed frame to the viewport and restore it on return
- **WHEN** 在320×740、390×844、1440×900或390×600查看通知，从详情返回并改变窗口尺寸
- **THEN** 列表 SHALL 在每种视口使用对应最大可用高度，详情返回恢复列表固定高度与原条件，头部和返回操作不被裁切

### Requirement: Generated notification content and one object destination
当前业务通知的对象名称、类型、已读状态、时间、标题及实际变更摘要 SHALL 从合法业务对象、事件快照、申请或接收人记录自动取得，不要求用户另外填写通知正文。用户提交的任务、进展、审核意见和评论可作为真实事件内容来源；缺失对象、撤回或失权 SHALL 使用安全占位并按权限移除跳转，不能恢复受限正文或编造业务结果。

同一通知详情指向同一任务的普通跳转 SHALL 合并为一个“查看任务”入口；日志通知使用“查看日志”。评论消息 SHALL 优先提供定位所属对象评论区的“查看评论”，不额外重复同对象普通跳转。审核/查看原申请结果是独立动作，历史通知只读例外 SHALL 继续使用专用只读入口，不能因合并取得普通访问权。

通知详情 SHALL 将真实事件结果和具体变化置于主要信息区，任务/对象名称和通知时间各展示一次，避免标题、结果、用途与长正文重复。申请状态 SHALL 简短可辨；无可证明结构化变化的历史消息保留合法摘要，不猜测原值或编造变化。通知变化展示 SHALL 仅包含该接收人本来可读的事件内容，不等同于审核专用差异。

任务可读、原申请可读与可审核 SHALL 独立裁决。仅当原申请存在、属于该通知绑定对象且当前用户有该申请读取权时，系统 SHALL 提供原申请入口；可审核还须当前有权、待审、未到期。普通结果接收人不得因收到通知获得申请/提议/diff 权，无权原申请 SHALL 隐藏入口并提供简短不可查看反馈。有权申请人/对应审核人仍能读取准确原申请及结果，不能跳转到同任务后续申请。

详情 SHALL 明确一个主要操作：优先当前审核，其次有权查看原申请，再其次查看关联对象；其他合法导航降低强调，同对象不重复。撤回通知、删除消息及申请人的撤销申请 SHALL 收进“更多”，命名区分，各自权限、时限、确认与业务后果保持；无资格操作不显示。键盘、触摸和返回后的焦点 SHALL 可用。撤回、失权、评论删除及到期时，结构化结果/变化和按钮 SHALL 同步按原生命周期裁剪。

#### Scenario: Open one task destination from an ordinary task message
- **WHEN** 正常任务通知同时绑定所属任务和相同的业务对象
- **THEN** 详情 SHALL 只显示一个任务跳转，不同时显示重复的查看任务/查看对象；原申请审核或结果入口按原权限独立保留

#### Scenario: Locate the notified comment
- **WHEN** 合法接收人打开任务或日志的评论消息
- **THEN** 详情 SHALL 提供一个定位相应评论区的入口；评论删除或对象失权后隐藏受限正文和跳转，不以普通任务入口绕过

#### Scenario: Generate each supported notification from its event
- **WHEN** 系统生成当前支持的审核提交/结果、提醒、评论及其他通知，包括无任务、对象缺失、撤回或失权情形
- **THEN** 展示字段 SHALL 可追溯到真实事件/对象/申请/接收人状态或安全兜底，不出现独立手填通知步骤、原始空值或不可安全访问的对象名称

#### Scenario: Read a concise multi-field result
- **WHEN** 结果接收人打开一次修改名称、排期和标签的通知
- **THEN** 详情 SHALL 优先显示真实事件结果与合法具体变化，任务名及通知时间各一次，申请状态简短，主要操作明确，删除/撤回等次要操作位于更多；业务原文不因去重被改写

#### Scenario: Separate result delivery from request access
- **WHEN** 申请人、对应审核人、普通结果接收人及仅历史任务可读者分别打开绑定同一申请的通知
- **THEN** 仅有原申请读取权者 SHALL 看到有效原申请入口，仅当前合法审核人可办理待审；其他人保留各自合法结果摘要或历史只读入口，无无效申请按钮，不取得提议/diff 或后续申请权限

#### Scenario: Recheck stale request links and redact new fields
- **WHEN** 原申请不存在、绑定不一致、改派、办结或权限变化，或通知撤回/到期/评论删除
- **THEN** 系统 SHALL 重验原申请和通知各自访问权，隐藏无效操作并按原规则裁剪结果、变化及正文；旧按钮不得办理新申请或恢复受限内容

### Requirement: Multi-select task tag controls
创建、创建重提及合法编辑任务的共用标签 SHALL 使用圆形/胶囊色块按钮，名称独立位于色块下方，先横向排列后纵向自动换行；点击选中、再次点击取消，支持同时选择多个。选中 SHALL 以描边及勾选等非纯颜色效果和可访问状态表达，键盘可操作；打开选人等子页返回保留草稿标签，失败不清空。

#### Scenario: Toggle and persist several tags
- **WHEN** 用户依次选择甲乙、取消甲、选择丙，提交后批准并刷新
- **THEN** 任务 SHALL 保存乙丙，表单及详情完整回显；手机长名称可换行不遮挡按钮，无标签显示明确空态

### Requirement: Responsive task schedule inputs
创建、编辑、重提及重开表单 SHALL 按“开始”“截止”分组，同组日期和时分对齐、窄屏自动换行且无横向溢出，点击区域可触达。日期与时刻均必填且始终可见，取消全天类型开关。额外“设为全天”按钮 SHALL 将开始日时刻设为00:00、所选截止日推进至次日00:00，仍允许手动修改；重复点击相同结果不累加一天。请求 SHALL 使用 allDay=false 及明确 startAt/dueAt。历史全天读取兼容，编辑时回显实际存储时刻。继续遵循组织时区和范围校验。

#### Scenario: Use a narrow mobile viewport
- **WHEN** 320px、390px 手机宽度及桌面填写跨日日期时间、使用全天快捷后修改时刻、打开选人后返回
- **THEN** 控件 SHALL 无重叠截断，开始/截止对应明确、草稿保留、提交值符合组织时区；截止早于开始须阻止提交并提示

### Requirement: Personal task table and founder-only tag maintenance

任务表单 SHALL 仅显示本人原始创建、当前有效负责或当前管理的授权任务，在搜索、计数和分页前排除仅可见的下属任务；不提供仅可见筛选。其他授权入口保持原范围。
公司共用标签目录创建、改名、改色、删除 SHALL 仅固定创始人可执行，服务端校验与canEdit一致；其他人员仅在任务/日志编辑中选择或清除。日程 SHALL 移除标签管理及图例行，任务只使用共用首项和默认颜色，全局移除私人标签及私人颜色覆盖。

#### Scenario: Inspect a manager's task table
- **WHEN** 上级同时可见本人创建、本人负责、本人仅管理和仅下属负责的任务
- **THEN** 表单 SHALL 只保留前三类，搜索和总数不能恢复第四类

#### Scenario: Reject tag maintenance without removing task colors
- **WHEN** 普通员工通过界面或直接API维护共用标签或尝试创建已移除的私人标签
- **THEN** 系统 SHALL 拒绝维护，任务/日志编辑仍能选择清除；日程任务颜色保持，创始人在我的页面维护标签

### Requirement: Single creation entry for recent missing logs
写日志 SHALL 统一提供公司今天、昨天、前天尚未创建的日志日期；不再提供独立补写按钮。已存在日期 SHALL 不出现在创建选择中，所有日期已写提示从详情编辑。编辑 SHALL 通过显式日志ID进入；重复创建竞态不得自动转编辑或覆盖原记录。

#### Scenario: Create missing days and edit through detail
- **WHEN** 今天已写、昨天和前天未写，用户选择写日志
- **THEN** 系统 SHALL 只提供昨天和前天的创建选择；三天全部已写则提示，不进入编辑；详情编辑仍按作者与冻结权限校验

### Requirement: Hierarchical subordinate workspace
我的下属资料 SHALL 按真实直属关系排列全部合法下属及其下属，分层展开/收起与点击人员分离，姓名和真实部门 ▸ 团队 ▸ 职位路径可辨，不能有职位时省略实际存在的组织；缺层省略，不伪造组织或公司层占位，不展示组织身份。展开状态不跨账号泄漏。不能仅按职级名称猜测关系或扩展人员权限。

点击下属 SHALL 先打开独立人员资料卡，展示授权资料并提供“日程”“日志”入口；进入工作浏览后复用本人相应浏览体验，明确所选人员。日程遵循月/日视图和日期清单要求，日志 SHALL 按业务日期/时间倒序显示授权记录，可分页加载并进入全文，不把人员资料与工作内容混排。

任务和日志 SHALL 可进入原鉴权详情/评论，返回保留人员、日期和页签；本人页面数据范围不变。下属日程页面 SHALL 不提供整条平移、端点拖动、画布上的独立调时操作或任务表单入口；从下属入口进入的任务、日志及其父子/关联任务、嵌套申请详情 SHALL 保持业务只读，仅允许按正常对象及作者权限读取、发表和维护本人评论；不提供编辑、排期、进展、完成、交接、交接预设、重开、置顶、申请提交/撤销或审核等其他写操作。独立本人授权入口仍按其字段/专用权限办理，来源模式不得增加服务端权限。无数据、加载、失败、重试和失权状态 SHALL 明确，不保留失权正文。组织/账号变化重验权限，旧响应不能串到另一人或账号。

下属工作浏览 SHALL 使用独立于本人页面的人员、日期、模式、日轴方向、页签、分页及滚动状态；工作详情的返回、头部关闭、Esc 和可用遮罩退出 SHALL 只退出当前层并恢复原人员工作页及焦点，不清空导航链退回“我的”。评论保存后也 SHALL 保留来源只读模式；失权后清空正文并明确反馈，不能靠恢复快照继续读取。

#### Scenario: Expand descendants and select independently
- **WHEN** 创始人或管理者展开直接下属、再展开其下属
- **THEN** 目录 SHALL 显示真实父子关系及所有合法层级，展开不自动进入人员，点击人员先进入其资料卡，再选择日程或日志

#### Scenario: Read a person's schedule on a small screen
- **WHEN** 在320/390/1440宽度切换日期查看所选下属日程
- **THEN** 月历及日视图时间轴/清单 SHALL 无横溢遮挡，午夜截止无次日副本，零时长可识别，只有此人负责且有权任务展示

#### Scenario: Read logs and return from details
- **WHEN** 切日志页签、加载更多并打开日志或任务详情后返回
- **THEN** 工作页 SHALL 保留人员/日期/页签，长内容可读，全部日志可达，本人日志/日历范围不变化

#### Scenario: Revalidate access and session
- **WHEN** 当前人无下属、选择无权人员、组织权限变化或快速换人/换账号
- **THEN** 系统 SHALL 显示合适空态或失权反馈，拒绝跨组织/同级越权，清空失权内容，丢弃旧响应并允许合法重试

#### Scenario: Keep the subordinate canvas non-draggable and details normally authorized
- **WHEN** 用户查看下属月历、日轴、全天区或清单，然后进入其任务详情
- **THEN** 下属页面 SHALL 无拖动/端点/独立调时及任务表单入口，鼠标/触摸/键盘不触发调时；下属路径详情及嵌套详情仅允许评论，不显示或触发其他写操作，即使查看者同时是创建者/负责人亦然；返回保留人员/日期/页签

#### Scenario: Show organization alongside position
- **WHEN** 树中人员同时有职位、部门和团队，或固定创始人无部门
- **THEN** 每个节点 SHALL 保留姓名及真实部门 ▸ 团队 ▸ 职位路径，无组织身份，缺层省略，不伪造公司层路径或显示原始空值，隐藏展示不改变实际管理链授权

#### Scenario: Return through nested subordinate details
- **WHEN** 用户从人员资料卡进入特定日期的月历清单或日轴，再开任务、关联任务或日志并发表评论，随后逐层返回/关闭
- **THEN** 系统 SHALL 恢复同一人员、页签、模式、日期、日轴方向、已加载位置、滚动和焦点，不退回我的或更改本人日历/日志；全链路仅评论可写，旧草稿和残留按钮不能触发业务写请求

#### Scenario: Keep overlapping identities read-only in subordinate context
- **WHEN** 下属任务同时由当前查看者创建或负责，该查看者经下属路径及其嵌套详情操作
- **THEN** 该路径 SHALL 仅能评论且无其他编辑性操作；从独立本人正常入口重新打开时按当前字段及专用权限办理，直接越权请求仍被服务端拒绝

### Requirement: Subordinate calendar month and day views
所选人员日程 SHALL 参考本人日历设计，默认月视图，可切日视图。月历 SHALL 周一至周日排列，按占用公司日期绘制连续日级任务条，不按小时缩窄或偏移首尾，午夜截止不多占次日，零时长可辨；溢出、空白、日期数字及任务条 SHALL 按实际命中日先开完整清单。日视图 SHALL 提供00:00至24:00真实时间轴、重叠分栏、独立全天区及可切任务清单。月历 SHALL 上下连续浏览前后月份及跨年，接近边界自动补载并保持日期锚点，不能只用单月滚动或整页翻月；保留按月/天定位、日期跳转和回今天，无单独周模式。

日程 SHALL 按公司日期读取所选人员当前负责且查看者有权的正常已发布任务，完整分页后投影；跨月、跨周、午夜、零时长正确且全部任务可达。月历、日轴、全天区和清单 SHALL 均能辨识完成状态。已发布任务进入任意后续审核 SHALL 显示虚线外框和待审提示，排期有变化时仅在提议位置出现；普通详情/提醒仍使用有效数据。任务详情返回 SHALL 保留人员、模式及日期，不改变本人页面状态；页面不提供拖动，详情按下属浏览上下文仅允许评论。

清单标题和“进入日视图/关闭” SHALL 始终可见，仅条目区滚动。详情返回 SHALL 恢复同一人员、日期、月份流及清单位置，各人员与本人状态独立。补载失败 SHALL 可重试，保留已有授权月份，不当成无任务；失权仍清空无权正文。

员工 Web 下属月历每周 SHALL 为日期、三条可见任务轨道和当日溢出入口保留互不覆盖的空间，任务条不得压到其他轨道、+N、下一周或下个月。跨日任务在覆盖日期连续可辨，超过可见轨道的任务 SHALL 不在轨道外绘制或拦截点击，并按每个日期完整集合计算隐藏数量。+N SHALL 出现在其对应日期列，即使前面日期无溢出或月首/月尾存在空位也不向左补位；点击可查看当日全部授权任务。窄屏长标题可省略，但任务条、数量、选中态及待审虚线不得遮挡相邻内容。人员月历继续只读。

#### Scenario: Navigate months days and overflow
- **WHEN** 用户切换月/日模式、跨年翻月、选择日期、点击任务条或点击+N
- **THEN** 月历 SHALL 展示完整月份网格，跨日/跨周任务连续可辨，溢出和普通月格点击进入当日完整清单，清单可进入日视图，日轴重叠分栏且午夜无多余副本；返回详情保留模式、日期和人员

#### Scenario: Distinguish completed and pending tasks in every presentation
- **WHEN** 所选下属有已完成、未完成及后续审核中的已发布任务，用户切换月历、日轴、全天区和清单
- **THEN** 完成状态 SHALL 在所有呈现可辨；待审任务虚线显示，有新排期则只绘制提议位置，刷新后保持，待审结束后按有效排期恢复；显示不生成下属页面调时入口

#### Scenario: Reuse personal calendar browsing without changing its owner
- **WHEN** 用户从下属资料卡进入日程，在月格日期数字、任务条、空白和+N打开日期清单，再进入日视图/详情并返回
- **THEN** 系统 SHALL 按实际点击日期展示所选人员的完整授权任务，复用本人月/日浏览体验但无拖动及其他编辑操作；返回保留人员/日期/模式/滚动，不改本人范围

#### Scenario: Continue across years and recover a failed adjacent load
- **WHEN** 上下浏览人员月历跨年，补载失败重试，再从日期清单进入详情返回
- **THEN** 月份 SHALL 连续且补载不跳动，失败保留旧授权月份，清单含全部命中日任务，返回恢复同人员/日期/月历/清单位置，不改本人范围

#### Scenario: Keep long-list actions visible
- **WHEN** 窄屏某日很多任务，用户滚动清单到中间
- **THEN** 标题、进入日视图和关闭 SHALL 始终可见，仅内容滚动，无拖动或业务写操作

#### Scenario: Keep dense month rows and overflow separated
- **WHEN** 在320×740、390×844、1440×900及390×600查看含单日、跨周/月、长标题、完成和待审任务的密集下属月历
- **THEN** 三条可见轨道 SHALL 各自完整位于预留区域，日期、任务、+N和相邻周/月不相互覆盖，隐藏条不拦截点击，清单包含完整授权集合

#### Scenario: Anchor sparse overflow to its actual date
- **WHEN** 某周只有周四或周日发生溢出，或月首周前几列为空位
- **THEN** +N SHALL 仍位于实际日期列且数量正确，点击和键盘激活打开该日完整清单，不因无溢出列缺省而错列

### Requirement: Consistent log reading typography
本人日志列表及日志详情正文 SHALL 与下属日志正文使用一致的15px字号和1.55行高，在320/390及桌面宽度可读、可换行且无横溢。正文不因卡片和详情容器不同退回旧字号；编辑输入、评论及元信息保留各自用途。

#### Scenario: Read self and subordinate logs
- **WHEN** 用户从本人或下属入口阅读日志并打开详情
- **THEN** 正文 SHALL 具有一致阅读字号与行高，无截断或横溢，详情阅读全文及评论行为保持

### Requirement: Calendar dragging by presentation
拖动 SHALL 仅在本人月/日视图对正常可见、已发布、未完成、非待审且有现有仅排期权限的任务提供。本人视图仍仅展示当前有效负责人任务；任务表单及下属日程 SHALL 不提供整条或端点拖动，也不提供画布上的独立调时按钮，但可进入鉴权任务详情；独立正常入口按字段权限办理，下属浏览路径仅允许评论。历史通知的受限只读详情不得因此取得操作权。

本人月历 SHALL 按公司日期以一天为步长：整条平移保留原日内起止时刻和工期；真实开始/截止端点分别按天调整对应日期、保留该端日内时刻与另一端不变，允许改变工期。跨周/月续接段不冒充真实端点，但可整体平移完整任务；按抓取日期和目标日期计算差量，不把续接片段误当原始开始。

本人横向/纵向日轴 SHALL 仅对完整起止区间位于当前公司业务日内且非全天/整日覆盖的普通定时任务提供拖动，以一小时相对差量保留原分钟，整条平移保持工期、端点保持另一端不变；当日零时长任务真实两端可分别命中。历史全天、全天区、整日覆盖和跨日任务首尾/中间截取片段 SHALL 均不提供整条、端点及键盘调时，从独立正常详情精确调整；只读下属详情不提供调整。午夜截止可为普通当日任务真实终点，不生成次日副本。

拖动 SHALL 实时显示完整起止日期时刻，松开进入轻量仅排期确认，主体只展示原排期、提议排期、原因和提交，不进入完整任务表单；审核仍按实际操作者直属上级，固定创始人按原规则免审。月历键盘按天、日轴键盘按小时。取消、Esc、pointercancel、失去捕获、逆序或无位移 SHALL 不写入、不误开详情/日期清单，正常触摸滚动继续可用。提交 SHALL 重验权限、冻结、完成、期限、版本与幂等，未提交前保留有效位置。

手机在合法任务或真实端点上按住约半秒 SHALL 才激活拖动；激活前滑动正常滚动，普通点击沿用清单/详情。激活 SHALL 有浮起和目标日期/时间反馈，浏览器具备可用震动能力时轻震一次；不支持时保留视觉反馈、记录实际设备结果，不新增桥接。

月历 SHALL 按抓取日与实际目标日差量支持上下左右、跨星期行/月/年，靠上下边缘自动滚动并补载可达月份，续接段仍移动完整任务。无效目标、中断、取消、无位移 SHALL 不隐式保存，结束不误开清单。

日视图指针及键盘调整后起止 SHALL 仍完整位于原公司业务日00:00–24:00，截止可恰为24:00，开始不迁入次日；预览、确认及提交前拒绝越界，不换日或滚往其他天。边界 SHALL 只约束日视图手势/键盘草稿，不限制通用排期API及正常详情的合法跨日编辑。

员工 Web 公司月视图 SHALL 对鼠标与触摸使用一致的长按门槛：在有拖动资格的任务条或真实端点上按住约500毫秒后才激活；短按不得提前创建拖动状态或触发排期写入。日期数字、任务条（含真实端点）、日期空白及溢出入口的普通单击 SHALL 按实际点击日期打开完整当日清单，跨日条不固定取开始日，空日也显示当天空态；任务详情从清单进入。长按前滑动正常滚动；已激活拖动、取消、无位移长按及滚动结束不得误开清单。该鼠标门槛调整只针对月视图，不扩展到日视图的既有鼠标拖动规则。

#### Scenario: Move an entire month bar by dates
- **WHEN** 用户在本人月历将任务整条移动两个公司日期，包括跨周/月/年或抓取续接片段
- **THEN** 起止日期 SHALL 同步平移两天，日内时刻及工期保持；预览完整排期，确认后按原原因/审核流程提交，不能按小时抖动或误重设片段开始日

#### Scenario: Resize a month endpoint by days
- **WHEN** 用户拖动本人月历真实开始或截止端点一天，或用对应方向键调整
- **THEN** 该端日期 SHALL 改变一天且保留原日内时刻，另一端不变，工期相应变化；逆序拒绝，跨月/年与午夜正确

#### Scenario: Adjust day events and the all-day section by hours
- **WHEN** 用户在本人横向/纵向日视图操作普通定时、零时长、历史全天或完整覆盖当天的定时任务
- **THEN** 普通日内任务及当日零时长任务 SHALL 可用指针或键盘按小时调整并确认保存，分钟保持；全天/整日覆盖及跨日截取片段无拖动和键盘调时，可从独立正常详情精确调整，全天仍不重复进时间轴

#### Scenario: Separate canvas interactions from task-detail permissions
- **WHEN** 同一任务从本人视图、任务表单或下属页面展示并进入详情
- **THEN** 只有本人月/日视图 SHALL 提供拖动；另外两种入口不触发拖动，独立正常详情按字段权限办理，下属路径详情仅允许评论，不因可见扩大基础字段或审核权限

#### Scenario: Preserve cancellation and stale-version boundaries
- **WHEN** 拖动取消、离屏释放、失去捕获、逆序，或任务失权/完成/待审/版本变化
- **THEN** 操作 SHALL 安全取消或明确拒绝，原业务数据不被覆盖；正常点击和滚动可用，旧页面不能通过重放写入

#### Scenario: Prevent dragging any clipped cross-day segment
- **WHEN** 一个任务从周二20:00到周四10:00，在横向及纵向日视图分别呈现周二首段、周三整日、周四尾段
- **THEN** 三段 SHALL 均无整条/端点拖动和键盘调时，点击仍可读详情，不修改完整任务；本人独立正常详情可按原资格精确编辑，月历按天拖动规则保持

#### Scenario: Confirm a monthly drop in a lightweight sheet
- **WHEN** 用户按天移动月历任务或真实端点后松手
- **THEN** 系统 SHALL 只打开含旧/新完整排期、原因和提交的轻量确认，不出现完整信息表单；未提交不写入，取消恢复原位置，成功按实际审核结果刷新待审投影或有效排期

#### Scenario: Preserve the lightweight draft on failure
- **WHEN** 排期确认遇到网络失败、版本变化、失权、完成或冻结
- **THEN** 系统 SHALL 保留可用草稿并明确拒绝/重试，不能把旧差量自动套到最新版本或部分保存；同一提交重试不得重复建申请

#### Scenario: Activate a mobile drag only after a long press
- **WHEN** 手机快速滑过任务，再按住合法任务约半秒，随后取消或无位移松手
- **THEN** 前者 SHALL 正常滚动，后者才浮起并显示目标反馈，具备震动能力时只在激活轻震一次，取消/无位移无写入且不误开内容

#### Scenario: Drag a continued segment across rows months and years
- **WHEN** 抓取续接段，拖至另一星期行并靠边滚动到另一月或年
- **THEN** 提议 SHALL 按抓取日与目标日差量移动完整任务，保留时刻/工期和真实端点资格，松手只开轻量确认，原因/审核/版本不变

#### Scenario: Reject day-view proposals crossing midnight
- **WHEN** 当天22:30–23:30任务尝试移动一小时、端点越过24:00或键盘产生同类提议
- **THEN** 系统 SHALL 拒绝越界且不提交，合法调整保留分钟和整条工期，当天24:00截止可用，正常详情仍可合法编辑跨日任务

#### Scenario: Open the hit day through real short presses
- **WHEN** 分别使用鼠标和触摸短按月历日期、空白、普通条、端点、跨日条中间某日及+N
- **THEN** 系统 SHALL 打开实际命中日完整清单，空日有空态，无拖动预览、排期确认或写入，不能吞掉正常点击

#### Scenario: Separate a monthly long press from scrolling and clicking
- **WHEN** 鼠标或触摸在合法月历任务上按住约500毫秒后移动，或提前滑动、取消及无位移松手
- **THEN** 只有达到门槛才激活拖动；有效移动松手沿用轻量确认，提前滑动保持滚动，已激活后的结束/取消不额外打开清单，未提交无业务变更

### Requirement: Pending review calendar projection
已发布任务进入任意后续审核 SHALL 显示虚线外包围线、淡底及可辨审核提示，并保留标签颜色。若申请包含新排期，本人和授权下属日程 SHALL 只在提议位置显示一次，按投影排期查询日期范围并同步框体及文字；无排期变化则在有效位置虚线显示。月历按日级跨度绘制，日轴按真实时段绘制。实际有效排期、提醒、任务详情、表单和其他业务权限 SHALL 不提前改变；未发布创建申请不进入日程。

待审期间 SHALL 冻结原有任务业务修改和拖动，独立评论仍依原权限。提交成功后刷新/重新登录保持提议位置；通过后按新有效排期显示实线，驳回/撤回/失效后恢复仍有效排期。固定创始人合法免审 SHALL 直接显示新有效实线，不伪造待审阶段。

#### Scenario: Move a task while waiting for approval
- **WHEN** 已发布任务通过拖动或详情提交新排期且需要他人审核
- **THEN** 本人/下属日程 SHALL 在提议位置显示唯一虚线任务，原位置无副本，框体/文字一致，刷新重登保持；普通详情/表单/提醒仍有效版且待审不可再次拖动

#### Scenario: Any subsequent review and its resolution
- **WHEN** 已发布任务提交修改、进展、完成、重开或交接申请，随后通过、驳回、撤回或失效
- **THEN** 日程 SHALL 在待审期间显示虚线及审核提示，没有新排期时位置不变；终态按仍有效或新有效排期恢复实线，跨日跨月、下属范围、标签颜色与完成状态正确

#### Scenario: Keep unpublished tasks out and apply founder changes directly
- **WHEN** 创建申请尚未发布，或固定创始人合法免审调整已发布任务
- **THEN** 前者 SHALL 不进入正常日程，后者直接显示新有效实线；不能为展示虚线而制造未发布任务或自审待办

### Requirement: Reschedule every visible active task
拥有正常查看权的已发布、未完成、非待审任务 SHALL 继续允许提交既有仅排期修改，无论是否创建人、当前业务责任方或负责人。服务端仅排期资格 SHALL 与页面是否提供拖动分开；不能因为本人视图仅列负责人任务而将接口收紧为仅负责人。基础资料及进展 SHALL 按本次字段权限办理，普通查看权不授予基础编辑；负责人列表仅创建者在任/正式接管人可改，执行状态仍走专用流程。

独立正常任务详情 SHALL 通过统一编辑入口提供精确排期，有更多字段权限时同表单展示；下属入口及嵌套详情仅允许评论，不提供排期编辑。审核仍按实际操作者直属上级，创始人按原规则免审；生效前重验正常可见性及仅排期差异，版本/冻结/完成限制保持。历史通知只读例外不是正常查看权，不能用于提交。

#### Scenario: Propose a schedule from an authorized detail without editing other fields
- **WHEN** 用户能正常查看有效任务但不能编辑其资料，从表单等独立正常入口进入任务详情，并按既有仅排期权限提交
- **THEN** SHALL 可提交日期/时刻与原因，待审新位置虚线显示；页面本身无拖动，夹带资料/负责人/标签、失权/完成/冻结/旧版本或仅有历史只读权的请求拒绝

#### Scenario: Separate normal rescheduling from subordinate browsing
- **WHEN** 同一有正常查看权者分别从独立正常入口和下属工作浏览打开任务
- **THEN** 独立正常入口 SHALL 依当前资格保留精确排期编辑，下属路径仅允许评论，不发起排期或其他业务写入；仅排期接口不接受越权资料及负责人变更

### Requirement: Day-scale bars in the month calendar
本人及下属月历 SHALL 按公司日期中任务实际占用的日期绘制日级任务条，不按日内小时缩窄或偏移。例如09:00—12:00占当天一个日期格，跨日任务连续覆盖占用日期；截止恰好00:00不多占截止日，零时长在所属日明确标识且不改变真实工期。具体起止时刻可从日视图或详情查看，日级绘图不得改写业务排期、全天属性、提醒或有效版本。

月历标题及显示的日期信息 SHALL 位于日级框内，窄屏可裁切并提供完整提示与详情；跨周/月续接可辨、溢出数量及完整日清单正确。本人框体/真实边缘提供按天操作，下属同样绘图但不提供拖动。日视图仍按真实时段展示，不因共用月历算法扩大成全天。

#### Scenario: Draw short tasks and midnight endings by dates
- **WHEN** 本人或下属月历展示09:00—12:00、跨日且午夜截止、跨周任务及零时长任务
- **THEN** 短任务 SHALL 占当天日格而非3/24宽，跨日覆盖正确且午夜无次日副本，点任务工期仍为零；320/390/桌面标题可达，详情及日轴保留精确时刻

### Requirement: Write requests work on ordinary HTTP origins
公共写入入口 SHALL 在普通HTTP页面没有crypto.randomUUID时仍能使用安全随机请求标识提交。支持原生randomUUID的页面保持兼容；随机标识必须符合服务端幂等键要求，不改变权限/审核/ETag或请求载荷。

#### Scenario: Submit and retry from a non-localhost HTTP page
- **WHEN** 用户通过HTTP IP或域名提交排期，原生randomUUID不可用，且首次请求已提交但响应丢失
- **THEN** SHALL 正常生成标识并发送，同一内容重试复用标识且只产生一笔申请；修改内容或新操作生成新标识，不丢失失败后的表单

### Requirement: Pending frame and caption use the proposed time together
任务排期调整提交后的虚线框 SHALL 使用提议起止确定展示位置和跨度，标题及日期/时刻信息位于框内并随框移动；月历采用日级框，日轴采用真实时段框，不残留旧框或框外独立标题。本人及下属日程画布 SHALL 不显示独立“调时、起、止”按钮；仅本人视图的合法任务提供框体平移及透明边缘操作，普通详情保留现有精确排期操作。

#### Scenario: Review a rescheduled task at its proposed position
- **WHEN** 跨日/月任务提交新排期并待审，随后刷新或切换本人/下属视图
- **THEN** 框体与文字 SHALL 一致取提议排期，月历按日期跨度、日轴按实际时段，不显示旧位置或外部标题；待审不提供拖动，下属无论是否待审均无画布调时，通过/驳回/撤回后按有效排期恢复

### Requirement: Distinct log creation and editing interfaces
创建和编辑日志 SHALL 使用分别组织的界面及独立操作模式，不能仅替换标题并禁用创建控件来充当编辑界面。“写日志” SHALL 只列公司今天、昨天、前天尚未创建且可创建的日期；已有记录从显式日志标识的编辑入口进入，编辑界面 SHALL 以不可修改的日期展示字段呈现原业务日期，不显示创建日期候选、补写或新建入口。

创建与编辑界面 SHALL 分别提供当前操作所需的标签、正文、可选关联任务及保存/返回/关闭，日期与标签保留统一标题、间距及对齐：桌面同排对齐，窄屏同列边缘对齐，日期展示字段与标签控件视觉对齐，不出现冗余禁用日期下拉框。全屏正文、滚动、焦点和嵌套关联任务选择返回 SHALL 可用；两种模式的草稿及提交目标不串用。

编辑 SHALL 只修改显式目标日志的允许字段，业务日期和真实首次创建时间不可改，成功编辑不重置首次24小时冻结。服务端作者、唯一性、冻结、版本及关联任务权限 SHALL 保持原规则；不能通过界面分离获得他人正文编辑权。失败/重复创建/过期或版本冲突 SHALL 保留当前操作的草稿并明确反馈，不自动切换创建与编辑、不覆盖别人的记录。删除重建继续沿用原冻结约束。

#### Scenario: Create only a missing recent log
- **WHEN** 今天已有日志、昨天和前天缺失，作者点击写日志
- **THEN** 创建界面 SHALL 只提供缺失可创建日期及创建所需内容，不进入已有日志编辑；三天都已写时提示从详情编辑，不打开伪创建/编辑混合界面

#### Scenario: Edit one explicit record without creation controls
- **WHEN** 作者从未冻结日志的编辑入口进入
- **THEN** 编辑界面 SHALL 展示该日志内容及只读业务日期，不出现近三天候选、日期切换/补写/新建控件；保存只更新该记录允许字段，日期和首次冻结时刻不变

#### Scenario: Preserve the draft through nested navigation and failed saves
- **WHEN** 创建或编辑时选择/清除关联任务后返回，或提交遇到重复日期、冻结、版本冲突或网络失败
- **THEN** 当前界面 SHALL 保留自己的日期、标签、正文及关联草稿，明确可执行反馈，不能把创建冲突转成编辑或把编辑保存成新日志；关联失权按原安全规则处理

#### Scenario: Align both interfaces and keep the personal page intact
- **WHEN** 在320、390和1440宽度分别创建、编辑日志，再进入卡片详情或人员日志后返回
- **THEN** 日期与标签 SHALL 按屏宽对齐、无截断横溢，正文和保存返回可达；本人日志列表、计数、直接点击详情、嵌套按钮和人员阅读隔离保持原规则

#### Scenario: Reject editing another author or an expired record
- **WHEN** 上级尝试编辑下属日志正文，或作者通过旧页面/直接请求修改已冻结记录
- **THEN** 系统 SHALL 拒绝并保留合法阅读/独立评论能力；不能借日志界面分离重置24小时窗口或绕过权限

### Requirement: Production interface copy without redundant implementation explanations
员工 Web 五个主页面、二级页/弹层、登录与账号流程及独立 PC 管理端的当前可达界面 SHALL 使用简洁、面向操作的正式文案。冗余业务规则长说明、原型/演示开发解释和内部技术标识 SHALL 移除或改写，不向用户描述组件复用、接口字段、实现限制或未交付工作的开发过程。不得仅按关键词批量删除所有说明。

标签选择区 SHALL 不再显示“标签由创始人统一维护，日志最多选择一个，任务支持多选；删除的标签不能再用于新的关联。”及相同用途的长说明；日志表单 SHALL 不再重复展示本人归属、上级只读及仅作者可编辑的规则段落。实际选择能力、标签状态和维护权限 SHALL 继续由控件/状态与服务端规则表达，不删除标签颜色或已删除标记。

必要字段名称、空态、校验错误、失败重试、破坏性操作确认，以及帮助用户判断的待审、冻结、只读、失权和审核结果 SHALL 保留并简洁呈现。分析页仍 SHALL 按原要求表达真实统计范围、生成时间及用户能理解的方法/来源，不展示原始方法代码，不删除 AI 地图功能或伪装外部模型能力。

本要求 SHALL 只改变产品静态文案/安全显示表达，不删除或改写任务、日志、评论、审核原因、历史及其他真实业务内容，不修改权限或业务规则。代码注释、历史迁移、规划和审计原文不作为可见文案批量清理对象。

日志详情 SHALL 不再显示“编辑权限”资料行，以可用编辑按钮及必要的简短冻结/只读状态表达，不以冗长权限说明替代。人员公司行、内部业务责任概念及固定审核人展示 SHALL 按本增量各自要求移除；文案清理本身不得删除其底层业务关系和权限裁决。

#### Scenario: Choose a tag and edit a log without rule paragraphs
- **WHEN** 创始人或普通员工打开任务/日志标签选择和日志创建/编辑界面
- **THEN** 页面 SHALL 无指定标签长说明及重复日志归属规则段落，选择/清除、权限、已删除标记和保存反馈仍正确，日程任务颜色保留

#### Scenario: Review reachable employee and administrator flows
- **WHEN** 用户访问员工五页及其可达二级/账号流程，管理员访问PC管理端业务维护流程
- **THEN** 可见静态文案 SHALL 无原型/开发解释或原始内部技术标识，必要标签、空态、验证及确认可用；不能只清理首页而遗漏弹层/错误状态

#### Scenario: Keep useful state explanations and analysis provenance
- **WHEN** 用户看到待审/冻结/历史只读/失权内容或查看分析页
- **THEN** 界面 SHALL 保留必要原因和操作结果，真实范围/生成时间/可理解的方法信息可读，原始方法代码不可见；不能因清理说明而隐藏状态或夸大分析能力

#### Scenario: Preserve user-authored and historical content
- **WHEN** 真实业务正文或审核意见包含“标签”“原型”或其他与清理关键词相同的词
- **THEN** 内容 SHALL 原样保留，静态说明清理不能过滤用户输入、删除历史或改变对象权限

#### Scenario: Remove the redundant log permission row
- **WHEN** 本人查看可编辑/冻结日志或上级查看他人日志
- **THEN** 详情 SHALL 无编辑权限行，可编辑作者有编辑入口，冻结有必要状态，越权者无正文/标签写入口；评论按独立权限保持

#### Scenario: Audit reachable copy while retaining concise provenance
- **WHEN** 用户访问员工五页、通知、申请、表单、个人/下属资料、账号和PC管理端当前可达二级界面
- **THEN** 静态开发解释和冗长规则 SHALL 被移除或简化，必要校验、状态、操作结果及简短统计范围/来源/生成时间保留；任务、日志、评论和审核意见原文不按关键词过滤

### Requirement: Personal calendar pin eligibility
个人置顶 SHALL 仅在任务属于本人正常日历范围时可操作：本人是当前有效负责人、任务正常已发布且有正常查看权，包含已完成任务。仅创建、仅组织可见、未发布、历史通知只读及下属只读浏览 SHALL 不显示“置顶到我的月视图”或取消置顶按钮，也不得通过残留动作写入。服务端 SHALL 重验当前日历资格，置顶仅改变本人排序，不改紧急程度、排期或他人顺序。

#### Scenario: Hide pins for tasks outside the personal calendar
- **WHEN** 用户打开仅创建/仅下属可见任务或历史只读任务，再打开本人有效负责任务
- **THEN** 前者 SHALL 无置顶入口且旧写请求拒绝，后者可在独立正常入口按本人排序置顶；下属浏览即使重叠本人负责人也无置顶操作

### Requirement: Stable shared tag color across task presentations
任务所有正常呈现 SHALL 使用相同取色顺序：稳定有序共用标签的第一项颜色，无有效或合法保留标签时默认粉色。已删除但合法保留的首项 SHALL 沿用保留颜色及状态，不跳到另一个标签、不依目录排序改变；任务详情 SHALL 展示全部共用标签及相应状态。颜色不能是关系和状态的唯一表达，不重排任务时间。

#### Scenario: Preserve ordered color with multiple tags and private overrides
- **WHEN** 多标签任务的目录排序改变、首项改色/逻辑删除，或旧私人颜色覆盖已被移除，用户切换月/日、任务清单和详情
- **THEN** 各呈现 SHALL 取相同优先级的颜色，首标签顺序稳定，合法删除快照保留，无私人覆盖参与取色，详情显示全部共用标签，同一任务不因用户私人设置改变共用底色

### Requirement: Company shared tags without private overrides
系统 SHALL 统一移除私人标签及私人颜色覆盖，包括私人标签管理/选择入口、创建与维护能力、任务个人标签写入接口、响应中的私人标签及覆盖字段、私人目录和覆盖数据模型。标签维护 SHALL 仅固定创始人管理本公司共用目录；任务、日志按各自对象权限选择共用标签。系统不得为未交付旧版本保留私人能力兼容入口。

升级 SHALL 保留公司共用标签、任务/日志有序共用引用及已删除快照、业务正文、创建来源、排期、冻结、审计和个人置顶，移除私人目录项及个人任务覆盖；不得把私人项转换为公司公开标签。若发现私人项被异常引用到共用业务关系，升级 SHALL 明确报告并阻断该清理，不自动公开或静默丢弃共用引用。旧已应用迁移不得改写，空库及升级库 SHALL 达到同一仅共用目录结构。

#### Scenario: Remove private capabilities from every active interface
- **WHEN** 创始人或普通员工打开标签管理、任务/日志详情和日程，或直接提交私人标签/颜色覆盖请求
- **THEN** 系统 SHALL 无私人入口、私人DTO字段或可用私人写操作，仅能按权限使用公司共用标签；所有任务颜色使用共用首项或默认粉色，个人置顶排序仍有效

#### Scenario: Upgrade private data without publishing it
- **WHEN** 含私人标签和任务颜色覆盖的现有数据库升级，或空库执行完整迁移
- **THEN** 最终 SHALL 仅有公司共用目录及对象共用引用，个人目录/覆盖移除，共用快照、正文、排期、冻结、审计及个人置顶保留；异常私人共用引用明确阻断，不把私人内容转公开

### Requirement: Range daily-item retrieval and legacy compatibility

系统 SHALL 提供本人事项的覆盖日及 from/to 相交读取，含完成项、原始完整起止日与真实 ID，稳定按 createdAt/id 升序分页。覆盖日读取用 date；from/to 两端均必填、与 date 互斥且窗口最多 93 天，窗口不限制记录自身跨度。响应含 items/total/limit/offset/nextOffset、查询范围、公司业务日期及时区，计数覆盖完整结果。新写入用 startDate/endDate/body，旧 date/body 映射单日；混合格式、缺端点、非法/倒置日期 400。PATCH 日期对一起提供或省略；旧 date 改期跨日项 409 DAILY_ITEM_RANGE_REQUIRED 且不部分写入；现有版本/幂等/本人同组织权限继续适用。

#### Scenario: Read all intersections across month boundaries
- **WHEN** 查询范围内有开始早于窗口、结束晚于窗口、已完成和超一页的本人事项
- **THEN** 全部相交记录 SHALL 可分页读完、单页不重复且返回原完整日期对，total 精确，范围外/他人记录排除

#### Scenario: Enforce bounded valid queries without truncating records
- **WHEN** 用户查询超过 93 天、混合 date/from/to、缺端点、倒置或非法日期，或在合法窗口查很长跨度事项
- **THEN** 非法请求 SHALL 400 拒绝；合法相交事项不得因自身超过 93 天被丢弃，失败不返回空成功

#### Scenario: Keep legacy single-day writes safe
- **WHEN** 旧式请求创建或修改单日项，随后同一项已被合法扩为多日又收到旧 date 改期
- **THEN** 前者 SHALL 等价保存单日，后者 409 拒绝且保留完整原状态；仅改正文/完成并省略日期仍可保留范围

#### Scenario: Retain current concurrency and ownership fences
- **WHEN** 同项旧版本修改、同键网络重试、跨账号/跨公司按 ID 或范围请求
- **THEN** 服务 SHALL 按既有版本/幂等/当前授权裁决，不重复创建、不覆盖新版、不泄露他人事项或计数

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

### Requirement: Independent personal task table pin

个人表单置顶 SHALL 独立于日历 pin 持久化，只影响本人表单完整筛选结果的分组，不改变其他用户、任务排期/紧急度/版本/审核。PUT/DELETE `/tasks/{id}/table-pin` SHALL 设置/清除本人 tablePinned，使用当前认证及幂等键，返回 taskId/tablePinned，不要求任务 If-Match。当前正常发布且可读、本人原始创建或当前负责的任务（含完成及已有有效版待审）才有资格；残留偏好不是授权。

正常任务详情/表单 SHALL 提供独立 tablePinned/canTablePin，原 pinned/canPin 保持日历语义。历史通知例外和下属嵌套只读浏览 SHALL 不提供表单置顶动作；原日历置顶仍只限本人负责。两种状态刷新/重登后独立保持，不新增按置顶时间排序或收起置顶组。

员工 Web 任务表单置顶条目 SHALL 整行采用统一、淡雅且文字清晰的玻璃蓝底，固定名称列与横向滚动数据列保持一致，置顶组内部不使用斑马纹。非置顶组 SHALL 保留原斑马纹，表格中不显示“表单置顶”标签。详情中设置/取消表单置顶操作及两种置顶的独立语义 SHALL 保留，悬停/焦点/选中反馈不使置顶行失去可辨蓝底。

#### Scenario: Read pinned rows across table columns
- **WHEN** 表单有多条置顶和非置顶任务，用户横滚、切列、悬停并切换某项置顶
- **THEN** 置顶行各单元格 SHALL 为统一玻璃蓝而无交替斑马纹，普通行仍有斑马纹；表内无“表单置顶”标签，操作后分组/颜色及刷新后的独立状态一致

#### Scenario: Pin a created but unassigned task only in the table
- **WHEN** 本人原创建且仍正常可读，但当前不是负责人
- **THEN** 表单置顶 SHALL 可用并持久化，月视图置顶仍拒绝，任务不因此加入本人日历

#### Scenario: Keep preference writes separate from business mutations
- **WHEN** 用户设置/清除任一种置顶并以同键重试
- **THEN** 两种偏好 SHALL 不联动，不改任务版本、不建申请/通知，重复操作不产生重复偏好

#### Scenario: Never regain access from a stale pin
- **WHEN** 当前资格被撤销后重试旧置顶请求或通过历史通知/下属只读路径打开
- **THEN** 服务 SHALL 重验资格并拒绝不合法写入，安全投影/客户端路径不提供动作，查询不恢复失权任务

### Requirement: Read-only log date fill source

GET `/work-logs/fill-source?businessDate=D` SHALL 只供当前有效员工读取指定合法公历业务日的本人完整名称源，不接受 userId，不受日志创建近三日窗口限制；能否追加仍按日志当前写权限，前天补写后次日未满 24 小时的合法编辑仍可读取。响应含业务日/公司时区、dailyItems/tasks 两组 id/name 与 complete=true；不分页截断、不省略完成项、不因日志 10000 UTF-16 上限截短或放宽写入，无数据为空组，任一读取失败为整体错误。事项取覆盖 D 的本人记录并用完整纯文本 body；任务取正常发布、本人当前有效负责且有效时段覆盖 D 的任务并用有效标题，按真实 ID 去重；旧全天首尾包含，定时按半开区间，午夜不多算次日，零时长归所在日，组内稳定升序。接口纯读取，不修改正文/关联/完成/冻结/审批。

#### Scenario: Read a backfilled day and include completed work
- **WHEN** 今天读取昨天或前天的日志填充源，存在跨日事项/任务及完成项
- **THEN** 服务 SHALL 按指定日志日返回所有覆盖项并各按 ID 去重，不误用今天或仅返回未完成/首屏

#### Scenario: Respect midnight point and effective-version semantics
- **WHEN** 任务午夜截止、零时长、旧全天或排期待审
- **THEN** 名称集合 SHALL 按实际有效覆盖计算，午夜无次日项、点任务归该日、全天首尾包含，不使用提议排期

#### Scenario: Fail safely without granting edit or foreign access
- **WHEN** 请求带 userId、缺失/非法日期、管理员/失效身份，或任一源读取失败
- **THEN** 请求 SHALL 拒绝或整体错误，不泄露他人数据、不返回 complete=true 的部分结果，日志/事项/任务状态不变

#### Scenario: Keep a still-editable backfilled log usable after midnight
- **WHEN** 前天的日志在昨天才首次创建，今天已不属于可新建近三日但仍未满真实 24 小时
- **THEN** 名称源 SHALL 仍能按该日志 businessDate 返回，不能以新建窗口阻止合法编辑填充，也不因此延长日志冻结时间

### Requirement: Complete employee client contract handoff

A SHALL 提供以完整迁移盘点 90 项和现有 54 条需求为索引的交接材料，逐项说明现有接口/权限/分页/日期、A 增量、PC 保留及 B 呈现责任，包含可对照真实服务的脱敏示例与适用检查。认证强制改密、任务字段/审批/交接/来源、日志唯一/首次24h、多标签/评论、通知原申请绑定/历史例外、下属只读和统计建议等既有能力 SHALL 保留，不因未新增接口从迁移范围消失。

错误与写入文档 SHALL 说明既有 Bearer、If-Match/版本、同操作重试幂等键、当前授权重验，以及任务 offset 字符串 cursor、评论 ID cursor、其他 nextOffset 的区别。A SHALL 验证受影响服务和 Web/PC 过渡的真实请求及失败路径，不把历史 PASS、静态示例、后端检查或 Web 截图当 Flutter/安卓安装证据。交接不得保存会话 token、密码或真实私密联系方式。

#### Scenario: Account for every baseline and new behavior
- **WHEN** A 的交接材料和检查报告被用于准备 B
- **THEN** 90 项及 54 条映射 SHALL 均有明确落点/责任，12 项增量有服务或 B 呈现去向，不能把原有审批/交接/评论/分析等留作无记录的以后补充

#### Scenario: Preserve representative baseline regressions
- **WHEN** 新增范围/表单/资料/演示后对当前真实服务回归
- **THEN** 认证、字段权限/原子审批/路由、到期/提醒、交接/接管、日志冻结、多标签/评论、通知生命周期、下属只读、统计及 PC 组织不变量 SHALL 仍满足未修改的主规格，并记录本次实际证据及适用范围

### Requirement: Vertical continuous daily-item calendar
员工Web首页每日事项 SHALL 复用公司月视图视觉排布：星期横排、每周七列、月份上下连续滚动，可跨月/跨年、日期定位及回公司今天，初始化今天可见。同一真实日期 SHALL 仅有一个可交互日期格；补载/卸载保持日期及像素偏移，尺寸变化和切页后继续浏览，状态与公司日历独立。

日历 SHALL 用可见范围完整本人相交记录绘制整天跨度条，保留完整首尾日及真实ID，跨天/周/月同一记录，不按小时绘制、不只用数量摘要。加载失败 SHALL 明确可重试，已有授权月份保留，不将失败或首屏结果冒充全量。普通滚动不打开清单；除已识别并完成的整条拖动外，日期数字、空白、事项条与溢出的普通点击 SHALL 先开实际命中日清单。

界面 SHALL 不要求双指缩放，不引入小时轴、审核、负责人、紧急度、标签或置顶；新增事项整条拖动 SHALL 遵循整段改期要求，不提供起止端点拉伸；旧单日记录以相同首尾日展示，维护沿用可靠保存规则。

员工 Web 每日事项的可视区域 SHALL 以两周日期行而非三周作为正常静止展示密度，仍为连续月历而非新增周视图；星期表头、月边界及年月定位继续可用，滚动中允许周行部分露出。每天 SHALL 保留三条事项轨道，每条高度高于原18px，并有足够命中空间供长按拖动，不以缩小日期数字或按钮目标换取空间。同日隐藏条数 SHALL 依完整覆盖集合准确计算，+n 始终位于实际日期列，包括周日、仅最后一列溢出、非连续列溢出及月边界，不因其他日期无按钮而向左补位。

#### Scenario: Browse vertically immediately after refresh
- **WHEN** 已登录用户在320×740、390×844、1440×900或390×600刷新后直接上下浏览跨年
- **THEN** 星期 SHALL 横排，今天初始可见，相邻月份连续可达且日期唯一，补载不跳动，滚动不误开清单，不保留横向转置七行布局

#### Scenario: Read every range intersection and page
- **WHEN** 可见月份含始于上月结束于下月、已完成及超一页事项
- **THEN** 事项条 SHALL 按完整日期范围相交绘制，全量可达、跨窗口ID去重，不因分页或查询窗口截断原记录，不泄露他人事项

#### Scenario: Retain separate calendar anchors
- **WHEN** 首页浏览其他月份后切公司日历，再返回或改变窗口大小
- **THEN** 事项月历 SHALL 恢复自己的有效日期与偏移并可继续补载，公司日期/滚动不受影响

#### Scenario: Show two weeks with taller item bars
- **WHEN** 用户在320×740、390×844、1440×900及390×600查看首页每日事项
- **THEN** 正常静止布局 SHALL 以两周为可视密度，保留七列、每天三条轨道且事项条高于原18px，标题及工具仍可操作，相邻周/月可连续滚动访问

#### Scenario: Place sparse overflow in the correct weekday column
- **WHEN** 只有周日超过三条事项，随后不连续的其他日期和月边界也有溢出
- **THEN** 各 +n SHALL 保持各自日期列、反映真实隐藏条数，点击打开命中日完整清单，周日溢出不出现在周一

### Requirement: Daily-item span labels and status
事项条 SHALL 显示名称，允许条外名称；长名称和密集事项有命中日完整清单入口。侧边颜色 SHALL 以完成灰、未完成蓝、逾期红区分三态，并保留辅助技术可访问状态；完成优先，未完成且公司今天超过含首尾的结束日才逾期。

新增、改范围、完成/取消和删除 SHALL 同步更新所有受影响已加载日期的事项条、状态与清单，不只更新开始日；清单包含完成项，同日真实ID唯一。名称跨度展示 SHALL 替代唯一数量标记长度及蓝灰规则，必要溢出数量反映完整集合。

员工 Web 的事项条、日期清单和详情状态呈现 SHALL 统一使用逾期红、待做蓝、完成灰，完成优先；取消完成后按公司今天与结束日恢复蓝或红。日历和清单 SHALL 移除重复的可见“未完成/待做/已完成/已逾期”描述及状态文字图例，详情不额外重复状态徽标；完成控件及其必要操作名称保留。跨度 SHALL 用覆盖日期的连续事项条表达，不增加“跨日”标签或“跨日仍是同一条事项”等解释；清单和详情仍保留实际起止日期。每项 SHALL 有辅助技术可读的真实状态及完成控件名称，不能以清理可见冗余文字为由移除语义或修改用户正文。

#### Scenario: Change one record's state across every covered date
- **WHEN** 事项到结束日、次日仍未完成，随后从中间覆盖日完成
- **THEN** 状态 SHALL 先未完成、次日逾期、完成后全部覆盖日完成，名称跨度保留，同日无重复

#### Scenario: Read long names and dense days without pinch gestures
- **WHEN** 窄屏某日事项很多且名称很长，点击条外名称或溢出
- **THEN** 系统 SHALL 先开实际命中日完整清单，全部名称可读、含完成项，不以双指缩放作为访问前提

#### Scenario: Render three states without repetitive visible labels
- **WHEN** 同一日期包含待做、逾期、完成事项，用户查看日历、清单及详情
- **THEN** 系统 SHALL 分别以蓝、红、灰表达状态，无重复状态文字图例/徽标或跨日解释，名称与实际日期可读，辅助技术仍能识别状态及完成操作

#### Scenario: Synchronize completion colors across a ranged item
- **WHEN** 从跨周或跨月事项的某个覆盖日完成并取消完成，再刷新
- **THEN** 所有已加载覆盖日及清单 SHALL 一致变灰并恢复正确红/蓝，完成项不得沿用待做配色，起止日期与用户正文保持

### Requirement: Append log-day work names in editable Web forms
日志创建及合法编辑界面 SHALL 在正文旁提供“填入当日事项与任务”，只在主动点击时读取当前日志businessDate的完整本人源，两处同口径，不自动填入；仍在真实编辑窗口但已超新建近三日的日志仍可用。

名称 SHALL 按“每日事项”“任务”两组追加至当时已有正文，一项一行，组内按真实ID去重，包含完成及覆盖所属日的跨日项；只复制文本，不改原任务关联、事项完成、任务/审核状态。请求期间日期、会话或草稿变化 SHALL 丢弃旧响应，期间新输入不得被旧正文覆盖。失败、空结果或完整追加超10000 UTF-16上限 SHALL 明确反馈并保留原文，不截断或部分追加；成功可自由编辑，冻结/他人只读不获编辑权。

#### Scenario: Append the selected day's complete work to a live draft
- **WHEN** 用户在补写昨天创建表单或合法编辑表单主动填充，读取期间继续输入
- **THEN** 系统 SHALL 追加昨天完整去重的两组名称至最新正文，午夜截止不多算次日，原关联与全部业务状态不变

#### Scenario: Keep the draft intact on failure overflow or stale reads
- **WHEN** 源为空、失败、追加超长，或请求期间换日期/关闭草稿/切账号
- **THEN** 系统 SHALL 保留当前正文，空/失败/超长有明确反馈，旧响应不污染新日期/账号，无部分追加成功

#### Scenario: Preserve the real freeze boundary
- **WHEN** 日志只读或达到真实冻结点，旧编辑页尝试追加或保存
- **THEN** 界面 SHALL 无有效追加能力，保存仍拒绝过期写入，不延长窗口或修改关联

### Requirement: Body-only company chronicles
公司事件纪 SHALL 只有一段非空纯文本正文作为内容，不提供独立标题；管理员新增/编辑只维护正文和既有排序操作，员工按管理顺序只读，最多十条、并发限制、版本及鉴权规则保持。正文 SHALL 沿用既有1–2000字符规则及换行，不自动截取成隐藏标题。

公司信息新增/更新接口 SHALL 不接受title，带该字段的请求明确拒绝且不部分写入；公司信息列表、详情及首页事件纪投影 SHALL 不返回title。管理端 SHALL 无标题输入、表格列或不可编辑标题遗留，任务/通知的标题不受影响。

升级 SHALL 移除公司事件纪标题存储，保留每条现有正文、ID、组织归属、顺序、版本及创建时间，不将旧标题拼接进正文或以标题覆盖正文；空库和已有库升级后达到一致契约。旧独立标题被明确退役，其移除不触发业务通知、不改写其他业务数据。

#### Scenario: Maintain company chronicles using only body
- **WHEN** 管理员创建、编辑和调序事件纪，员工读取首页及对应详情
- **THEN** 正文和顺序 SHALL 持久一致，管理端无标题，读响应无title，员工仍无维护权，版本和十条上限照常校验

#### Scenario: Reject retired title input atomically
- **WHEN** 管理员向事件纪新增或更新请求同时传入title和合法body
- **THEN** 请求 SHALL 明确拒绝，原记录和版本不变，不静默接受或重新生成标题

#### Scenario: Upgrade existing company bodies without rewriting content
- **WHEN** 已有库中公司事项title与body不同，或空库执行完整迁移
- **THEN** 最终存储 SHALL 无事件纪标题列，已有正文/标识/顺序/版本/创建时间保留，任务/通知标题及其他业务不变，旧迁移校验和不被改写

### Requirement: Daily-item whole-range dragging
员工 Web 本人每日事项月历 SHALL 支持类似公司月历的整条长按拖动：约500ms识别，门槛前移动作为普通滚动；按实际抓取日与目标日的公历日差，同步平移完整开始日和结束日并保持跨度。单日/跨日/跨周/跨月记录 SHALL 使用同一真实事项ID，拖动中间续接段不把片段日期误作真实开始；目标按指针所在日期列及周行二维命中，边界可滚动补载跨月。

拖动 SHALL 只整体移动，不提供起止边缘拉伸；已完成事项仍可按原本人编辑权改期，完成值和正文不变。松开 SHALL 先展示新旧范围待确认，确认后按原版本和幂等写入；取消、Escape、指针取消、无效目标、零位移、退出会话或切账号不保存。拖动成功后的点击 SHALL 不误开清单，普通短按仍走命中日清单。

成功改期 SHALL 刷新旧/新范围内全部已加载条、日期计数和清单，状态按原三态规则重算；保持日历浏览锚点，不强制跳目标日。冲突/失权/网络失败 SHALL 不覆盖新版本或污染其他账号，保留可靠原状态及错误/重试；相同操作响应丢失后重试不得二次平移。拖动 SHALL 不创建任务、审核、日志或改变公司月历状态，原日期表单编辑及键盘可达路径仍可使用。

#### Scenario: Move a ranged item from its middle segment
- **WHEN** 本人长按跨周/月事项的中间续接段，拖到相隔若干日的日期，松开并确认
- **THEN** 完整首尾日期 SHALL 同步平移该日差且跨度不变，真实ID/正文/完成值不变，所有已加载旧新覆盖日同步，刷新保持，不复制分段或跳到目标日

#### Scenario: Separate scrolling short clicks and dragging
- **WHEN** 用户短按、门槛前移动滚动、长按后跨行/跨月拖动或拖动后产生click
- **THEN** 短按 SHALL 开命中日清单，普通滚动不改期；识别后的拖动按二维日期命中并可边界补载，拖动后的click不误开清单，起止边缘不提供拉伸

#### Scenario: Cancel or retry a versioned range move
- **WHEN** 拖动零位移/取消/Escape/切账号，或确认写入遇版本冲突/失权/响应丢失
- **THEN** 无有效确认 SHALL 无写入，冲突不覆盖，旧会话响应不污染当前账号；相同操作载荷重试仅保存同一目标范围，不重复平移，原可靠数据和错误反馈可读

### Requirement: Flutter concise page chrome and calendar labels

Flutter 五个主页面左上 SHALL 共用现有潘多拉标记替代可见页名，保留底部导航名称、选中态、页面无障碍名称和原操作；二级页面保留其自身导航标题。登录不显示「员工工作客户端」；任务表单、详情、标签及负责人相关控件去掉重复的「按顺序」类说明，隐藏定时/全天起止规则说明；标签色板标题只显示「颜色」。以上 SHALL 不改变负责人或标签实际顺序、时间语义及可选颜色。

首页每日事项标题栏 SHALL 在窄屏和放大字体时完整容纳加号、年月导航和「今天」，不横向溢出、不裁切控件、不可通过缩小点击目标来掩盖。每日事项当天页标题 SHALL 只显示日期；「我的」无直属上级时隐藏整行，有上级时继续显示。

Flutter 首页 SHALL 保留整页纵向滚动。每日事项整个区块（含标题、日期工具栏和日历）SHALL 根据首页实际可用内容视口伸展，初次展示填满上方两卡之后的剩余空间，首页上滑到底后日历下沿与底部导航上沿贴合；计算视口时排除顶部栏、底部导航和系统安全区。取消原固定 50% 上限、固定两周日历视口和日历下方额外空白。日历区域 SHALL 仍可独立纵向浏览日期；从标题或日期工具栏区域开始下滑 SHALL 能带动首页回到事件纪和任务看板，不必从边缘留白起手。短屏或放大字体使空间不足时，允许少于两周同时可见，但不缩小触摸目标或移除日期操作。

#### Scenario: Keep primary and secondary navigation legible
- **WHEN** 用户在普通或窄屏大字配置下切换五个主页，从首页打开某天的每日事项，并查看有或无直属上级的本人资料
- **THEN** 主页 SHALL 显示同一标记及正确导航选中态，首页各日期控件完整可操作，事项页标题只显示日期，资料仅在有直属上级时显示该行

#### Scenario: Scroll the home dashboard without a full-height daily calendar
- **WHEN** 用户分别在普通视口和窄短屏放大字体视口将首页上滑到底，在日历区翻日期，再从每日事项工具栏下滑
- **THEN** 日历 SHALL 填满可用空间，首页上滑到底时下沿紧贴导航栏上沿，日历可独立浏览且加号、年月导航及「今天」仍可操作；从工具栏下滑能重新看到事件纪和任务看板，无需命中边缘空白

「我的」页面在通知中心及手机推送设置同时可见时 SHALL 于两条菜单之间显示与同卡片其他菜单一致的细分隔线。

#### Scenario: Separate notification menu items
- **WHEN** 用户在 Android 查看「我的」，或在不提供手机推送入口的平台查看同一卡片
- **THEN** 通知中心与手机推送之间有清晰分隔线，手机推送隐藏时不出现重复分隔线，其余菜单保持正常布局

### Requirement: Flutter compact chronicles and fading names

Flutter 首页事件纪 SHALL 仍先进入完整二级清单；清单折叠正文最多两行，每条紧凑排布。正文超出可见区域才在正文旁显示展开箭头，整条可展开、收起，且展开状态互相独立；未截断的正文 SHALL 不显示箭头、不留空位、不提供伪展开操作。管理顺序、原始正文及换行保持不变。

任务名与每日事项名在有行数限制的月历条、清单、看板及任务表单预览中，实际截断时 SHALL 不用省略号，仅让最后一个完整可见字符从左到右渐透明；未截断不渐隐。不得显示半个字符、遮住状态标识或为渐隐额外空出一个字符位置；同一个末字 SHALL 只绘制一次，不得因渐隐遮罩或分层绘制出现阴影、重影或重复字形；完整标题仍可在完整内容区及无障碍名称获取。此规则 SHALL 不用于日志正文或事件纪正文。

#### Scenario: Fit and expand chronicle bodies independently
- **WHEN** 清单包含完整两行、因窄屏刚好溢出及多行长正文，并依次展开两条长正文
- **THEN** 仅确实溢出者 SHALL 显示同行箭头，不额外占用一行，展开后保持原文及换行，操作一条不折叠另一条

#### Scenario: Fade only a clipped task or daily item name
- **WHEN** 受限预览恰好容纳名称，或同一布局因长中文、混排字符或字体放大而截断
- **THEN** 完整显示时 SHALL 无效果；截断时只渐隐末个完整可见字符且不重复绘制该字，不出现省略号、半字、阴影或重影，点开与无障碍读取仍得到完整原文

### Requirement: Flutter notification request language

Flutter 通知详情 SHALL 用本地化的「申请：类型 · 结果」表达授权申请元数据，例如「申请：创建任务 · 已生效」；`direct` SHALL 显示为「已生效」，未知值 SHALL 有可理解的兜底，不直出内部状态码。没有授权申请元数据时不构造申请状态，不改变原申请与对象的跳转或安全投影。

「需我审核」与已读筛选 SHALL 继续使用服务端按当前资格分页的结果，不把曾经分派、已裁决、无权限或已过期的申请硬算成待审，不因 demo 为空而合成行。

#### Scenario: Separate past submissions from actual review work
- **WHEN** 一个账号只收到过往申请、另一账号有当前有效待审，且详情收到 `direct` 或未知状态
- **THEN** Flutter SHALL 分别显示正确空态和可审核项；详情显示中文结果或中性兜底，历史通知不会成为待审入口

### Requirement: Flutter task form and detail hierarchy

Flutter 新建和常规编辑表单 SHALL 不显示或写入「完成标准」，常规任务详情不展示该字段；保留历史值、接口及授权审核/历史上下文，编辑其他字段不清空旧值。负责人的搜索、展开、有序选择和重新排序继续可用，任务表单内的树 SHALL 随整页滚动并推开后续字段，无独立限高滚动区。未选标签不展示「保存时会清空」说明；编辑时明确移除已有标签仍可保存空数组，新建无标签仍是无标签。

任务详情 SHALL 以标题和主要状态、紧凑的截止/负责人/创建等元信息、说明与当前进展、关联任务与评论的顺序组织，不重复堆叠状态。常驻「审核」路由段 SHALL 移除；有待审时仅显示有用的状态及按权打开对应「查看当前申请」的入口。本人有权时 SHALL 保留独立「提交进展」，不并入编辑表单，遵循现有提交与生效规则；表单提交进展或完成等动作保留提交前审核人预览、待审保存后提示实际审核人，实际身份只取自已保存申请，不用预览兜底。

公司任务表单的原「排期」列 SHALL 显示为「截止时间」，单元格只呈现有效任务的实际截止（公司时区、按原全天口径），不拼开始时间或用待审提议取代有效值；排序、筛选、分页和独立置顶不变，完整排期仍可从详情查看。

#### Scenario: Edit a legacy task without erasing history
- **WHEN** 用户展开较长的负责人树并编辑已有完成标准的任务，再查看详情及任务表单
- **THEN** 只需滚动外层表单，常规表单与详情不显示完成标准、保存不发送该字段、后端旧值保留，表单只显示有效截止且详情能查完整排期

#### Scenario: Submit progress and open the exact pending request
- **WHEN** 有权负责人提交进展且保存后的当前审核人与预览不一致，或下属浏览用户查看同一任务
- **THEN** 本人 SHALL 收到实际审核人提示，可按权查看对应申请，详情区仍展示有效进展；下属不会获得进展、完成或审核写入口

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

### Requirement: Flutter monthly calendar week expansion and drop feedback

本人和下属的 Flutter 月历 SHALL 仅在公司今天的日期数字所在行使用粉色底色，任务区域保持常规底色及原任务条颜色，整格点击范围不变。该高亮也适用于展开周。

每个月份的现有年月标题行 SHALL 提供有可访问名称的展开入口，按日期范围选择与该月相交的一周。选择后，周一至周日 SHALL 占满原月历内容区域；跨月、跨年的一周包含七个可点击的真实日期。网格不滚动、不可捏合调高，不新增周切换滑动，也不新增占用月历空间的工具栏。收起入口 SHALL 位于对应标题位置；普通月历的日期、任务点击区域及拖动不被展开入口遮挡或挤占。

展开周 SHALL 沿用月历权限、任务可见性、任务条样式和溢出规则，按可用高度显示任务条及真实 `+N`。日期格、任务条和 `+N` 仍按实际命中日期打开可滚动的完整当天清单。清单或日视图关闭 SHALL 返回来源的展开周，手动收起 SHALL 恢复展开前的月历浏览位置和密度。切换人员或账号不得继承对方的周展开状态。

本人在展开周长按可拖动任务条后 SHALL 保留实际抓取日期；指针开始拖动时收回月历，所选周仍可见，同一次手势继续整条移动。只长按后松手 SHALL 不收回、不打开当天清单、不发起改期；展开周不提供端点调整，普通月历的端点功能保持。下属的月、周、日视图 SHALL 均不提供拖动、端点或键盘改期，其他业务操作保持只读，有权限的评论仍可用。

本人在普通月历拖动整条或端点，或从展开周接续拖动时，SHALL 对当前有效的目标日期格显示同一种清晰高亮，与今天的日期行粉底可区分，且不改变网格尺寸或任务条颜色。划过月份标题、月外补位日期或视口外时 SHALL 清除高亮，不将这些位置视为有效落点。靠边滚动及切换视图后 SHALL 按可见月历重新判断目标。放开在有效目标 SHALL 沿用现有排期预览和确认，且目标日期与高亮一致；无位移、无效落点和取消不写入。普通月历既有向相邻月份自动滚动以及在目标月份的有效日期格落下的规则不变。

#### Scenario: Highlight today's header without tinting task lanes
- **WHEN** 本人或下属在月历或展开周查看有粉色任务条的公司今天
- **THEN** SHALL 只有日期数字所在行带有今天粉底，任务条和任务区域保持原样，点击仍进入当日清单

#### Scenario: Expand a boundary week without displacing the month calendar
- **WHEN** 本人或下属从月份标题选择跨月或跨年的一周，滑动网格，点击任务续接段或 `+N` 并浏览清单，再关闭清单和收起一周
- **THEN** SHALL 显示七个真实日期和授权任务，周网格填满原月历区域但不滚动；清单可滚动且日期按实际命中计算，关闭返回展开周，收起恢复原月历位置和密度

#### Scenario: Continue an eligible week drag in the month without releasing
- **WHEN** 本人在展开周长按一个可拖动的跨日任务条，在其非首日开始移动并指向月历另一有效日期后松手
- **THEN** SHALL 保留实际抓取日、让所选周仍可见并在同一手势中高亮有效目标；确认按抓取日与落点的日期差整体平移任务，未确认不写入

#### Scenario: Use the same drop feedback and reject placeholders
- **WHEN** 本人在普通月历整条或端点拖动，靠边滚到相邻月份并移过补位日期，再移到该月份的有效日期格
- **THEN** SHALL 只高亮当前有效落点，补位日期释放不进入确认；有效格释放按其实际日期进入现有确认，取消不写入

#### Scenario: Keep read-only browsing and a stationary hold non-mutating
- **WHEN** 本人长按展开周任务后不移动即松手，或在下属日程尝试长按、拖动或键盘改期
- **THEN** SHALL 不因这些手势改变浏览模式、弹出排期确认或写入，普通短按仍打开当天清单，授权评论仍可用

### Requirement: Flutter time pickers accept typing only

Flutter 所有选择时分的弹窗 SHALL 只允许使用键盘输入，不显示大表盘，也不提供切换到表盘的操作。新建、编辑（含重提）及重开任务的开始、截止时分均适用；日期选择、时间格式、初始值、确认取消、校验与保存语义不变。

#### Scenario: Type a start or due time in each task flow
- **WHEN** 用户在新建、编辑或重开任务选择开始或截止时分，尝试输入非法时分，并分别取消或确认有效时分
- **THEN** SHALL 只显示时分输入且没有切换表盘入口；非法输入按原规则阻止确认，取消不改原值，确认应用有效时分，日期选择器仍可用

### Requirement: Flutter calendar day entrances and anchored return

本人和下属日程 SHALL 共用两条日视图路径。月历时顶栏「今天」左侧的模式按钮（图标和无障碍名称随当前动作变化）SHALL 直接进入公司今天的日视图，不取滚动锚点或此前选中的日期；即使当前月历未加载今天所在月份，也 SHALL 正确加载当天授权任务，不把未加载或加载失败显示成无任务。日视图时该按钮返回来源日历；月历的「今天」按钮仍用于定位回公司今天。月格、普通短按任务条或 `+N` 仍按实际命中日先开当天清单；清单中的视图按钮显示「日视图」，切入后同一位置显示「清单」，往返切换为同一日期。直接进入日视图也能通过该按钮看同日清单。清单关闭或从日视图返回 SHALL 恢复原日历状态、日期和滚动位置，打开详情再返回恢复来源显示方式、人员、日期及清单位置。本人、各下属和不同登录账号的状态互不影响。

清单与日视图标题 SHALL 通过既有年度接口显示该日已有官方节假日名称与「休／班」；没有记录时不显示任何标记或占位，也不把普通周末推断为官方调休。下属入口仍只可浏览及在有权时评论，不增日历或业务写权限。

#### Scenario: Use both day entrances and return without jumping
- **WHEN** 在本人和下属的跨月滚动位置分别从顶栏进入日视图、从非今天的月格进入清单再切日视图，并打开任务详情后逐级返回
- **THEN** 顶栏入口 SHALL 展示公司今天及其任务，月格入口使用实际点击日期；日视图可切同日清单，维持同一人的状态及正确返回层级，返回日历恢复原日期、滚动和触发入口，不跳到月首或今天

#### Scenario: Show optional real holiday marks across a year boundary
- **WHEN** 查看跨年日期中的官方休假、调班、普通日期及没有可用年度记录的日期
- **THEN** 同一天清单与日视图 SHALL 使用相同节日名称与休班值；缺少具体记录时不显示标记，不阻断任务读取，不改变排期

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

### Requirement: Flutter log filtering previews and post-save freshness

本人和下属日志列表 SHALL 用同一个「筛选」入口管理现有业务日期起止条件，支持应用、取消及清除；取消不提交新条件，不改变人员范围或既有分页口径。列表正文最多三行，仍有未展示正文时第三行 SHALL 明确显示省略号，即使第三行刚好填满或仅因原文换行隐藏了后续一行；完整正文未截断则不添省略号。详情保留完整原文。

本人日志保存成功后 SHALL 无需手动刷新，返回详情和列表均展示已保存版本，同时保留日期筛选与原浏览位置；失败、取消或旧响应不得伪装成功、覆盖已保存内容或污染另一账号/下属。实际冻结日志在本人和下属的列表及详情 SHALL 只使用「已不能编辑」状态标记；下属权限只读但尚未冻结的日志不冒充冻结，不出现编辑入口，合法评论不受影响。

#### Scenario: Distinguish an exact preview fit from a hidden fourth line
- **WHEN** 本人和下属列表中分别有恰好三行、第三行只因换行隐藏第四行及窄屏自动折行的日志
- **THEN** 只有未显示完整的正文 SHALL 有省略号，最多三行，详情显示全文；两处筛选都按业务日期且不混用人员状态

#### Scenario: Return from a real save without manual refresh
- **WHEN** 用户从有筛选且已滚动的本人日志列表进入详情、编辑并保存，返回详情再返回列表
- **THEN** 两处 SHALL 自动显示同一已保存版本，保留筛选和滚动位置，不让旧读取覆盖；冻结日志或下属日志不出现本人编辑入口

#### Scenario: Read the same shorter badge in both personal and subordinate logs
- **WHEN** 用户查看本人和下属的冻结日志，并对比尚未冻结的下属日志列表和详情
- **THEN** 冻结项在列表和详情 SHALL 显示「已不能编辑」，仅因下属路径只读的记录不显示此标记，原编辑限制和评论权限不变

### Requirement: Flutter comment composer remains usable with keyboard

任务与日志详情的发表评论区 SHALL 在软键盘弹出时保持输入框和发送操作完整可达，输入框不被压成不可用高度，长文可继续编辑和滚动；收起键盘或提交失败 SHALL 保留草稿，正常滚动能继续阅读评论。现有评论权限和分页保持，适用于本人详情及有评论权限的下属详情。

#### Scenario: Keep task and log comments usable with the Android keyboard
- **WHEN** 用户在小视口任务或日志详情中聚焦评论输入、输入多行、收起并重新打开键盘
- **THEN** 输入区和发送按钮 SHALL 一直可达、无裁切或溢出，收起键盘不丢文字，仍可继续阅读或发送

### Requirement: Flutter task form inline company tag creation

固定创始人在拥有任务标签编辑权时 SHALL 可直接在新建或编辑任务表单中创建公司标签，不需要离开表单或前往“我的-标签管理”。内联创建 SHALL 复用公司标签的名称长度、公司内唯一和八色预设规则；创建成功后 SHALL 立即加入当前目录并选中，失败 SHALL 保留任务已填写的标题、说明、排期、负责人、标签、父任务及其他草稿内容。

普通员工和独立管理员 SHALL 不显示该内联创建入口，也不能通过任务表单取得标签维护权；他们仍只能在合法任务编辑权内选择和清除现有标签。内联创建不改变“只有固定创始人可维护公司标签”的权限，也不改变已删除标签、冻结任务及审核中的既有规则。

#### Scenario: Create and select a tag without leaving the task form
- **WHEN** 固定创始人在已填写部分任务内容的表单中新建合法名称和颜色的公司标签
- **THEN** 标签 SHALL 创建成功并立即出现在当前选择区、处于选中状态，任务表单不关闭且所有已填字段、负责人顺序和标签顺序保持不变

#### Scenario: Preserve the task draft when tag creation fails
- **WHEN** 创始人内联创建同名、超长、非法颜色或网络失败的公司标签
- **THEN** 系统 SHALL 显示可理解的中文错误，原任务草稿完整保留，当前已选标签不丢失，可修改后重试

#### Scenario: Hide inline creation from non-founders
- **WHEN** 普通员工、部门负责人、团队负责人或独立管理员打开任务表单
- **THEN** SHALL 不出现新建公司标签入口；直接调用标签维护接口仍按原权限拒绝

### Requirement: Employee task soft deletion and deleted references

已发布任务 SHALL 支持软删除，不物理删除任务版本、申请、审核、评论、日志关联、通知、交接或操作历史。当前业务责任方或原创建者 SHALL 可删除任务；其他人包括仅可见者、下属浏览者、历史通知只读访问者和独立管理员 SHALL 不能通过员工端删除。存在未结申请时 SHALL 先撤销或办结，删除请求被拒绝且不改变任务。

删除 SHALL 校验当前任务版本并使用幂等写入；成功后 SHALL 记录删除人、删除时间和可追溯历史，任务从本人及下属日历、任务看板、任务表单、搜索、统计、父任务候选和新建/编辑入口中排除。已存在的通知、申请、日志关联和评论 SHALL 保留对象引用，不级联删除或改写原业务记录。

从通知、审核申请、日志关联或历史记录打开已删除任务时，系统 SHALL 明确显示“任务已删除”并停止进入正常任务详情、评论或业务操作；不得把已删除伪装成无权访问、空任务或仍可编辑的任务。管理端完整任务操作历史 SHALL 继续可按任务标识查询已删除任务的版本、申请、审核、交接、业务接管和删除记录；管理端页面工作不在本 change 范围。员工 Web 不新增删除入口，但共享接口 SHALL 对既有链接返回可识别的已删除状态。

#### Scenario: Delete a task from the calendar day list or task form
- **WHEN** 当前业务责任方或原创建者从月视图当天清单、任务详情或任务表单确认删除一个没有未结申请的任务
- **THEN** 任务 SHALL 软删除并从日历、看板、表单和候选中消失，其他通知、申请、评论和日志不变，重新刷新后仍保持已删除

#### Scenario: Block deletion while a request is pending
- **WHEN** 任务存在待审申请时当前业务责任方或原创建者尝试删除
- **THEN** 系统 SHALL 拒绝删除并提示先处理申请，任务、版本、申请和通知均不改变

#### Scenario: Show a deleted notice from preserved references
- **WHEN** 用户从旧通知、审核申请、日志关联或历史入口打开已删除任务
- **THEN** 系统 SHALL 显示“任务已删除”，不展示正常详情或写操作；通知、申请、日志关联和管理端历史仍可独立读取

#### Scenario: Reject deletion by unauthorized readers
- **WHEN** 仅可见者、下属浏览者、历史只读访问者、独立管理员或其他员工尝试删除任务
- **THEN** 系统 SHALL 拒绝且不修改任务、申请、通知、评论或历史

### Requirement: Employee app navigation and page data freshness

员工 App 底部导航的每个入口每次被点击时 SHALL 触发目标主页的数据刷新，包括再次点击当前入口；刷新 SHALL 重新读取会变化的业务数据，而不是只重建页面外观。刷新期间和刷新失败 SHALL 保留当前可见内容、滚动位置、筛选条件、分页游标、当前日期、选中人员及未提交草稿，不得因刷新清空页面或跳回顶部。

没有底部导航但承载可变数据的关键页面，包括通知和我的下属及其工作浏览，SHALL 提供可见的下拉刷新或等价显式刷新入口；刷新结果 SHALL 受当前账号、人员、筛选和日期保护，迟到响应不得覆盖新状态。任务、日志、每日事项、标签、评论、审核或通知写入成功后，相关页面 SHALL 在返回或再次进入时展示已保存结果，不要求用户退出重进。

#### Scenario: Refresh every bottom navigation entry
- **WHEN** 用户在其他端修改数据后依次点击底部导航的首页、公司、日志、统计、我的，并再次点击当前入口
- **THEN** 每个目标主页 SHALL 重新读取数据，已变化内容可见；再次点击当前入口也刷新

#### Scenario: Preserve browsing state while refreshing
- **WHEN** 用户在已滚动、已筛选或已翻页的日历、日志、通知或任务表单触发刷新
- **THEN** 刷新 SHALL 保留原滚动位置、条件、分页和草稿；失败时保留旧内容并显示可重试提示

#### Scenario: Refresh pages without bottom navigation
- **WHEN** 用户在通知、我的下属或下属工作浏览中下拉或使用显式刷新
- **THEN** 系统 SHALL 按当前账号、人员、筛选和日期重新读取，不把旧人员或旧账号响应混入当前页面

### Requirement: Home chronicle and task board ordinal indicators

事件纪和任务看板的首页预览及对应完整清单 SHALL 在每条左端显示按当前展示顺序生成的连续序号。序号 SHALL 从 1 开始，各预览和各完整清单分别编号，不读取或冒充任务的真实业务标识，不改变服务端排序、筛选、上限或点击行为。长标题、窄屏和放大字体下序号 SHALL 保持可辨并与正文分离。

#### Scenario: Number every home row in display order
- **WHEN** 首页事件纪和任务看板各有三条预览，用户打开任一完整清单
- **THEN** 预览和清单 SHALL 分别按当前顺序显示 1..N，清单顺序与未编号前一致，点击仍进入原目标

#### Scenario: Keep ordinals stable across short and long titles
- **WHEN** 窄屏或放大字体下事件纪正文或任务名很长
- **THEN** 左端序号 SHALL 不与正文重叠或被渐隐，完整清单和预览均保持当前顺序

### Requirement: Flutter assignee candidate leadership-first ordering

任务负责人候选的同一组织分组内 SHALL 按负责人优先排列，顺序为固定创始人、部门负责人、团队负责人、普通员工，再按姓名和稳定人员标识排序。部门内无团队节点和团队内人员均适用；搜索 SHALL 只过滤候选，不改变当前排序规则。已选负责人的手动顺序、上移下移和提交顺序 SHALL 不受候选排序影响。

#### Scenario: Put leaders first inside the same group
- **WHEN** 同一部门或团队同时包含负责人和普通员工，用户打开新建或编辑任务负责人选择
- **THEN** 部门负责人或团队负责人 SHALL 排在该组普通员工之前，同角色再按姓名及稳定标识排序

#### Scenario: Search without changing the saved order
- **WHEN** 用户搜索候选人并选中多人，再调整已选顺序或返回表单
- **THEN** 相似候选人 SHALL 按同一负责人优先规则显示，已选负责人的手动顺序和提交顺序保持不变

### Requirement: Employee app user-facing error safety

员工 App 的用户可见错误 SHALL 使用中文、面向操作者的说明，不得直接显示原始异常、堆栈、HTTP 状态、数据库或框架信息、内部错误码或英文请求字段名。系统 SHALL 保留网络、超时、校验、权限、未找到、版本冲突、服务不可用和会话失效等可区分状态，并提供重试、修改输入、刷新或重新登录等可执行下一步。

共享后端 SHALL 对未预期异常提供安全兜底响应，不把服务端异常文本原样返回客户端；已知校验错误 SHALL 使用中文字段名称或业务对象名称。Flutter 的事件、日志、每日事项、任务、标签、评论、通知、登录和资料等主要流程 SHALL 统一通过错误展示层呈现，技术细节只能进入不面向用户的诊断记录。

#### Scenario: Hide an unexpected server exception
- **WHEN** 后端发生未预期异常或返回非业务错误结构
- **THEN** App SHALL 显示中文通用失败说明和重试入口，不出现原始异常类名、堆栈、状态码或英文技术字段

#### Scenario: Translate validation and conflict states
- **WHEN** 用户提交缺少字段、非法时间、重复名称、版本冲突或无权限操作
- **THEN** App SHALL 分别显示可理解的中文校验、冲突或权限提示，不显示 `startDate`、`tagIds` 等内部字段名，并保留原草稿

#### Scenario: Keep recoverable network failures actionable
- **WHEN** 请求超时、断网、会话失效或服务暂时不可用
- **THEN** App SHALL 明确提示网络、登录或服务状态，并提供符合当前操作的重试或重新登录路径，不伪装成空数据

### Requirement: Admin employee directory search and filters

员工列表 SHALL 提供独占一行的搜索框，窄宽窗口中支持字段名称不得被截断。搜索 SHALL 支持姓名、部门、登录手机号和完整身份证号；身份证号 SHALL 只由本公司独立管理员在服务端规范化后整号精确匹配（末位 `x` 和 `X` 等价），不得提供证件部分号匹配。列表 SHALL 仍脱敏且不得在列表响应、地址栏、日志或错误中回显完整身份证号；详情及既有入职必填、格式校验、唯一性和权限规则保持不变。

部门、团队、组织身份、在职状态和展示职位筛选 SHALL 可与搜索组合使用。列表和总数 SHALL 使用同一条件、结果稳定排序，清空后恢复完整目录。筛选选项 SHALL 来自当前组织与职位，不伪造选项或扩大权限。无匹配、加载失败和权限失败 SHALL 有明确且可区分的状态；失败不得伪装为无结果。

#### Scenario: Combine an exact identity lookup with directory filters
- **WHEN** 管理员选择部门等筛选并输入完整身份证号（含小写 `x`）或仅输入证件片段
- **THEN** 完整匹配 SHALL 只返回符合筛选条件的本公司员工，记录仍脱敏；证件片段不匹配证件，清空条件后恢复目录，非管理员无法使用该查找

#### Scenario: Combine directory filters and search
- **WHEN** 管理员同时选择多项筛选，并以姓名、部门或登录手机号查询
- **THEN** 列表和总数 SHALL 按组合条件计算且有稳定顺序，清空条件后恢复完整目录

#### Scenario: Keep filter options and failures truthful
- **WHEN** 窄宽窗口打开员工页，组织调整后刷新，或员工查找请求失败
- **THEN** 搜索 SHALL 独占一行且提示可读，筛选反映当前组织和职位；失败保留已有结果并显示可重试提示

### Requirement: Admin employee identity document privacy

管理端入职 SHALL 要求填写身份证号，并校验 18 位格式及校验位。同一公司内非空身份证号 SHALL 唯一。完整身份证号仅在独立管理员专用员工详情和受控编辑入口，以及授权办理人本次入职的导入预览、录入或核对过程中以结构化字段显示。员工列表 SHALL 脱敏显示。完整号码不得出现在地址栏、普通日志、操作历史详情、通知、任务、人员摘要、公共错误或幂等响应缓存。

身份证号 SHALL 不进入员工 App、员工 Web、任务候选人、负责人摘要、日志、通知、统计、分析或普通人员目录的接口投影。授权人事可按人事规格下载签署件，不能通过独立管理员的员工管理接口读取完整号码。管理员更正身份证号 SHALL 使用版本校验并记录字段变更事实，不记录完整号码值。非法、重复或旧版本输入 SHALL 整体拒绝且不部分保存。

#### Scenario: Validate and mask an identity number
- **WHEN** 获授权办理人创建员工或管理员更正员工资料，并提交合法、非法、重复或旧版本的数据
- **THEN** 合法且唯一的号码 SHALL 原子保存。非法、重复或版本冲突 SHALL 拒绝并给出中文提示，列表显示脱敏值，管理员详情可读完整值

#### Scenario: Keep identity numbers out of employee projections
- **WHEN** 员工 App、员工 Web、负责人候选、通知、日志或统计读取员工资料，或人事通过档案详情或管理员员工接口查询
- **THEN** 员工侧及人事档案响应 SHALL 不含身份证号字段，非独立管理员无法通过管理员员工管理接口读取完整号码

### Requirement: Admin dedicated employee onboarding

管理端 SHALL 在人事工作区提供独立入职流程，提交时一并收集姓名、登录手机号、身份证号、真实入职日期、组织身份、必要部门或团队、必填展示职位、合同资料和已签 DOCX 或 PDF。入职页面顶部 SHALL 先提供 DOCX 上传识别及核对入口，再办理组织位置选择。账号、组织位置、首份合同记录和签署件 SHALL 原子保存。办理无需先进入或保存整张「组织调整」计划，并沿用现有手机号规范化、唯一性、初始密码和首次改密规则。只传员工资料即可开通账号的原入口 SHALL 停止接受写入，组织调整不能创建员工。

授权人事 SHALL 办理日常入职。独立管理员 SHALL 只在无有效人事时办理首位人事入职，或在无有效员工且尚无固定创始人时初始化固定创始人。两种提交均须归档首份已签合同。初始化创始人仅创建合法公司层位置，独立管理员可另行向现有创始人或其他符合资格的员工授予人事权限。

独立入职 SHALL 复用现有组织、负责人、职位、版本和初始密码原子校验。普通员工、团队负责人和部门负责人按其位置规则校验。若新增会制造第二创始人、替换既有单位负责人、跨部门团队或其他需要同时安排多人去向的结构变化，系统 SHALL 拒绝单独入职并提示到组织调整处理，不得静默覆盖负责人或留下中间状态。

入职失败 SHALL 不创建账号、写组织位置、创建合同或附件、授予人事权限、消耗初始密码或产生孤立人员。成功后 SHALL 一次性显示初始密码，员工列表和本人资料立即按新位置回读。独立入职 SHALL 与并发组织调整、重复手机号、重复身份证号和组织版本冲突安全竞争，只提交一个合法结果。相同提交可安全重试，成功重试不重复建号或归档，且不再次显示初始密码。

#### Scenario: Create an employee directly from the employee page
- **WHEN** 授权人事在已有合法部门和团队下提交员工资料、组织位置和已签合同
- **THEN** 系统 SHALL 立即创建账号、合法位置、展示职位、合同和签署件，显示一次性初始密码，员工页与组织树按新结果刷新

#### Scenario: Gate administrator onboarding and retire the old create path
- **WHEN** 存在有效授权人事时，独立管理员或旧客户端尝试直接建号，或尚无员工和固定创始人的公司提交合法创始人初始化
- **THEN** 前者被拒绝且未写入员工。后者仅可与签署合同一并建立唯一固定创始人，初始化入口不可用于新增普通员工

#### Scenario: Route structural conflicts to organization adjustment
- **WHEN** 办理人选择已占用单位负责人位置、第二创始人、跨部门团队或其他需要多人同时调整的位置
- **THEN** 系统 SHALL 拒绝该次独立入职并说明转组织调整，不修改原负责人、账号或组织版本

#### Scenario: Fail onboarding atomically
- **WHEN** 入职遇到重复手机号或身份证号、非法日期、无效签署件、旧组织版本、并发组织调整或合同保存失败
- **THEN** 系统 SHALL 无部分员工、位置、密码、合同、附件或授权，原组织与业务保持原状，办理人可按最新数据重试

### Requirement: Admin dedicated employee offboarding

员工列表的「办理离职」 SHALL 是唯一离职入口。管理员选择员工后，系统 SHALL 读取该员工的当前责任；没有交接、继任或申请事项时直接进入离职确认，有事项时打开该员工专属的「离职交接」，不要求重新选离职员工或保存组织调整草稿。旧独立「业务责任盘点与接管」导航和可绕开离职的管理员接管写入口 SHALL 不再可用；已存在的接管历史和权限不被删除。

页面 SHALL 分开展示任务执行交接、任务管理权接管和必要的岗位继任。执行接手人和管理权接管人 SHALL 支持按姓名搜索，候选展示部门/团队以区分同名员工，切换搜索不丢已有选择，只提供符合该项资格的员工。待审列表 SHALL 显示任务名称、中文申请类型和明确处理结果，区分「本人提交，确认后撤销」和「由本人审批，将重新分配」，对第三方申请中的拟任负责人冲突或不可改派给出单独阻断。页面 SHALL NOT 显示申请内部编号、英文类型码或将审核笼统描述为由任务接管人承接。最终确认 SHALL 明确列出将撤销的本人申请及数量，未经确认不能撤销。

离职成功后 SHALL 保留原创建者、创建时间、任务历史、申请、通知、评论和业务接管记录；离职与组织调整、业务交接、审核决定及重复提交并发时只允许一个合法最终结果。固定创始人 SHALL NOT 通过普通离职停用；失败 SHALL 保留原组织、账号及业务状态，并提示如何处理或刷新。

#### Scenario: Enter only the workflow needed for the selected employee
- **WHEN** 管理员分别为无责任事项员工、存在交接或继任事项员工从员工列表办理离职
- **THEN** 前者 SHALL 直接进入确认，后者 SHALL 打开该员工的离职交接；取消或离开都不把安排暂存到组织调整

#### Scenario: Search candidates and understand pending work
- **WHEN** 管理员搜索同名接手人，并查看离职人的创建、完成申请及其代审的他人申请
- **THEN** 选人 SHALL 可凭部门/团队区分且保留已选项；申请 SHALL 以任务名称与中文类型展示，明确撤销、改派或阻断结果，不展示英文类型码和内部编号

#### Scenario: Offboard an employee with tasks and pending work
- **WHEN** 管理员为同时负责任务、管理任务和参与待审的员工办完离职安排并确认
- **THEN** 系统 SHALL 原子生效各项处理、停用账号与撤销会话，保留历史并刷新受影响的权限与通知

#### Scenario: Refuse incomplete offboarding
- **WHEN** 必要交接、接管、申请确认或继任缺失，员工是固定创始人，或版本不再有效
- **THEN** 系统 SHALL 不改原数据，指出具体缺项，版本变化时提示重新读取

#### Scenario: Compete safely with organization changes
- **WHEN** 离职与组织调整、交接审核、重复提交或旧版本请求并发
- **THEN** 系统 SHALL 只提交一个合法最终结果，不产生已停用审核人、重复应用或申请复活

### Requirement: Admin soft-deleted task history

管理端任务历史 SHALL 识别并筛选已软删除任务，显示删除状态、删除时间和删除人；任务版本、字段变更、申请、审核决定、改派、交接、业务接管、评论及删除记录 SHALL 继续可查。已删除任务在历史列表中 SHALL 与正常任务区分，不能因删除而消失，也不能重新开放任务详情、评论或其他正常业务写操作。

已删除任务的历史 SHALL 不包含完整身份证号、密码或他人手机号之外新增的敏感字段；任务删除不级联删除通知、申请或日志，历史查询 SHALL 按原任务标识稳定返回。管理端查询删除任务历史 SHALL 使用现有任务历史权限，不扩大管理员业务权。

#### Scenario: Locate and inspect a deleted task
- **WHEN** 管理员在任务历史中筛选已删除任务并打开一条有版本、申请和接管的记录
- **THEN** 系统 SHALL 显示删除状态及完整历史，正常业务入口不可用，其他任务和通知/申请记录不受影响

#### Scenario: Keep deleted history separate from live work
- **WHEN** 管理员在历史列表同时查看正常任务与已删除任务
- **THEN** 两类 SHALL 有明确状态区分，已删除任务不能被误当成可编辑任务，正常任务历史不受影响

### Requirement: Admin console error and irrelevant copy safety

管理端用户可见错误 SHALL 使用中文、面向管理员的说明，不得直接显示原始异常、堆栈、HTTP 状态、数据库或框架信息、内部错误码或英文请求字段名。校验、权限、版本冲突、组织约束、服务失败和会话失效 SHALL 保持可区分，并提供修改输入、刷新、重新读取或重新登录等可执行下一步。

管理端 SHALL 移除无关 AI 式、原型、开发过程、防御性说明，以及控件自身已表达的筛选、清空和排序说明，例如员工目录筛选提示及公司信息默认排序/可调序提示。结果数量、有意义的上限、必要字段、空态、阻断原因、危险确认、待审/冻结/失权提示、接管原因和历史来源 SHALL 保留并简洁呈现。清理 SHALL NOT 删除真实业务内容、审核意见、公司信息、任务正文或历史记录。

#### Scenario: Hide raw administrative failures
- **WHEN** 管理端接口返回未预期异常、校验失败、组织约束冲突或旧版本
- **THEN** 页面 SHALL 显示中文可操作提示，不出现原始异常文本、英文请求字段、堆栈或内部技术标识

#### Scenario: Remove unrelated defensive copy without losing business context
- **WHEN** 管理员访问员工、组织调整、离职、任务历史、通知、公司信息或账号界面，包括筛选员工和调整公司信息顺序
- **THEN** 页面 SHALL 不复述筛选或排序控件行为，搜索条件、计数、限制、必要风险说明和可处理原因仍可见，排序和真实业务内容不变

### Requirement: Synthetic identity documents in the default demo

显式准备当前版本的新演示库或受控重建演示库时，默认演示员工 SHALL 有互不重复、通过入职同等格式及校验位校验的合成身份证号，不使用真实个人号码，不给独立管理员生成员工证件。演示职位「总导演」 SHALL 改为「创始人」，仅改展示名称，不更改组织身份、位置、汇报关系、账号或权限。正式业务库、普通启动、保留模式及重复准备已存在的演示库 SHALL 保留已有编辑，不补写或替换证件和职位。

#### Scenario: Prepare a fresh demonstration directory
- **WHEN** 用当前种子显式准备演示库，管理员打开员工列表和详情
- **THEN** 演示员工的证件 SHALL 按既有规则脱敏与展示，完整号码可精确搜索；展示职位为「创始人」，真实创始人身份与权限没有因改名而改变

#### Scenario: Preserve existing data
- **WHEN** 在正常业务环境启动，或在已编辑的演示库上用保留模式重复准备
- **THEN** 系统 SHALL NOT 写入演示职位或合成证件，也不覆盖已有值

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

在管理端独立入职和管理员更正员工资料时，系统 SHALL 在截除首尾空白后校验新增或实际改变的姓名及登录手机号。组织调整页面和保存接口 SHALL 继续仅办理组织结构变更，不接受新增员工。姓名 SHALL 受现有必填及长度限制，且只允许汉字和英文字母 `A–Z`、`a–z`。登录手机号 SHALL 恰为 11 位 ASCII 数字，不额外限制号段。管理端 SHALL 提供面向字段的中文提示，服务端 SHALL 拒绝绕过前端的非法输入而不部分写入。手机号唯一性、登录键同步、会话安全处理及权限规则适用于导入和人工录入。已有资料 SHALL 不因规则调整被重写，未变更的旧值不阻断其他资料更新。登录、搜索、管理员账号和身份证号继续按各自规格处理。

#### Scenario: Validate new and changed employee fields
- **WHEN** 办理人导入或提交只含汉字或英文字母的非空姓名和 11 位数字手机号，或尝试提交带数字、内嵌空格或标点的姓名，或长度不为 11、带区号、字母或分隔符的手机号
- **THEN** 合法格式 SHALL 继续执行现有唯一性和组织校验，非法格式在管理端按字段提示，直接调用服务端同样被拒绝且不产生部分写入

#### Scenario: Preserve older login and unrelated edits
- **WHEN** 员工已有不符合新格式的旧姓名或旧手机号且本次未更改这些字段，管理员更正其他资料，或员工使用原登录号登录
- **THEN** 旧值 SHALL 保留且不阻断原有合法操作，实际更改该字段时才要求新格式

### Requirement: Optional customer link on existing tasks

现有任务 SHALL 支持一个可选的同公司客户关联。Flutter 任务表单 SHALL 从当前有权选择的客户中选择、替换或清除关联。创始人从客户详情新建时 SHALL 预填该客户，任务仍使用原新建表单和提交流程。普通任务、已有任务和旧客户端仍可省略该字段，编辑时省略 SHALL 保留现有值，显式清除仅在满足相应权限时生效。

创建或变更客户关联 SHALL 使用原任务发布与基础字段变更规则，遵从任务写权限、审核、版本、历史和幂等约束。新增、移除或替换 SHALL 对该动作涉及的同公司客户校验对应客户关联授权，替换同时校验移除旧关联和新增新关联。待审操作不得提前影响日历或客户详情。发布或审核通过时 SHALL 重新校验申请人的关联权限，失权不得部分发布。

CRM 客户详情、关联任务列表及任务只读详情 SHALL 按当前客户名称查看权和独立的「查看客户任务」授权读取该客户的全部当前已发布、未删除关联任务。查看覆盖已完成任务，且不受普通任务可见性过滤。CRM 专用详情 SHALL 仅展示当前发布版本的只读业务字段，包括名称、正文、执行状态、日期和负责人。草稿、待审版本、申请、历史版本、评论和写入操作不通过 CRM 任务接口提供。用客户与任务标识直达时 SHALL 重验当前关联、公司及有效 CRM 授权，筛选和计数采用相同口径。

普通任务的可见性及可执行动作 SHALL 继续由现有任务规则判断。普通任务详情中的客户名称及进入客户详情的操作 SHALL 按已有的客户名称及任务关联可见边界投影。CRM 任务查看授权不产生普通任务详情、任务编辑、评论、审核或执行操作的权限，也不扩大任务列表、日历、搜索、通知、历史、日志关联及旧客户端接口的读取范围。无客户授权的任务员工仍可处理原有任务，任务原进展、完成、重开、提醒、交接和删除流程继续适用。升级时旧 CRM 关联读权不得自动扩大为超出旧可见范围的任务读取权。

#### Scenario: Create and open the same task from CRM and the calendar
- **WHEN** 创始人从客户详情新建任务并完成原发布流程
- **THEN** 只产生一份任务记录，CRM 只读详情和普通任务入口按各自权限访问对应发布版本，正常任务入口的执行和审批照原流程运行

#### Scenario: Read a completed task through CRM while keeping ordinary task rules
- **WHEN** 员工获得客户甲的名称及查看客户任务授权，但无其中一条已完成任务的普通任务查看权
- **THEN** 该员工可在 CRM 列表及只读详情看到该任务，普通详情、日历、搜索、编辑和评论均不会因 CRM 授权开放。移除客户关联或撤销 CRM 授权后，两种 CRM 深链接均不得继续读取

#### Scenario: Keep business execution independent of customer visibility
- **WHEN** 任务负责人无 CRM 读取权，另一普通员工只能查看客户档案，两人分别打开相关页面
- **THEN** 负责人继续处理任务且不取得客户字段，另一员工仅看到获准的客户档案，无客户任务详情或相关计数

#### Scenario: Preserve omitted fields and validate explicit changes
- **WHEN** 普通客户端修改已关联任务的常规字段且省略客户，随后有权申请人提交关联变更并在审批前失权
- **THEN** 早先更新保留关联，待审批变更不生效且不发布部分更新

### Requirement: Review organization changes before submission
管理端 SHALL 在生效前列出部门、团队、调动、主管变化的数量、变更前后及原因，仅确认当前摘要对应的方案才提交。

#### Scenario: Cancel or revise
- **WHEN** 管理员取消或修改草稿
- **THEN** 取消保留草稿且不写入，修改后须重新核对，版本过期拒绝生效

### Requirement: Separate save and refresh results
员工资料与组织方案 SHALL 区分写入失败、保存并刷新成功、已保存但刷新失败。

#### Scenario: Refresh fails after save
- **WHEN** 服务端确认写入后目录加载失败
- **THEN** 统一提示已保存但刷新失败，重试只读数据，不重复提交

### Requirement: Flutter 任务详情与标签选择
任务详情 SHALL 在时间信息中保留全天含义，标签区移除全天徽标。任务和日志的标签选择 SHALL 保持目录选项位置稳定，按用户选择顺序保存。

#### Scenario: 选择顺序独立于显示顺序
- **WHEN** 在任务和日志中按丙、甲选择，再取消丙并重选
- **THEN** 选项 SHALL 始终按原目录排列，仅勾选状态变化，保存顺序为甲、丙，任务取甲色，编辑时保留已有目录外标签的处理规则

#### Scenario: 全天任务详情
- **WHEN** 打开带业务标签的全天任务
- **THEN** 状态和业务标签 SHALL 仍可见，全天仅在时间信息中体现

### Requirement: Flutter 公司月历月外留白
本人和下属普通任务月历 SHALL 只显示本月日期。月外位置保留星期对齐，隐藏数字、节假日、今天底色、任务及装饰，不能点击、聚焦或接受拖放。

#### Scenario: 跨月浏览及缩放
- **WHEN** 连续浏览十一月和十二月，缩放、拖动跨月任务并展开跨月周
- **THEN** 普通月历中十一月三十日 SHALL 只在十一月出现，十二月首周按星期留白，缩放锚点稳定，任务按月裁切，本月休班标识保留，展开周七个真实日期仍可操作

### Requirement: Flutter 审核后的任务详情
重新进入任务详情 SHALL 自动读取当前有权查看的有效状态、待审标记和操作权限，不要求手动刷新。

#### Scenario: 另一账号裁决
- **WHEN** 申请人查看待审任务后返回，审核人在另一会话批准或驳回，申请人从已更新日历再次进入
- **THEN** 详情 SHALL 与裁决后的有效版本一致，驳回不应用提议，旧响应不得恢复待审状态

#### Scenario: 读取失败或撤权
- **WHEN** 重进时断网或失去查看权
- **THEN** 断网 SHALL 提供重试，失权隐藏旧详情，两者均不能沿用旧权限操作

### Requirement: Flutter 通知及申请入口红点
通知入口 SHALL 在当前账号有未读通知时显示红点。我的申请与审核入口 SHALL 在存在当前待本人审核的申请时显示红点。两个状态独立，在进入所属页、恢复前台及相关操作后刷新。

#### Scenario: 分页与清除
- **WHEN** 未读通知和后续页待审同时存在，用户依次读完通知和办完最后一项审核
- **THEN** 两个红点 SHALL 依次消失，仅打开列表、本人发起的待审和已办历史不得改变实际统计口径

#### Scenario: 审核改派或换号
- **WHEN** 审核被改派后恢复前台，或退出并登录其他账号
- **THEN** 红点 SHALL 按最新归属显示，旧账号响应不得污染新账号

### Requirement: PC 默认入口与页签数据刷新
后端站点根路径 SHALL 直接提供管理端，保持管理端直接访问、原员工 Web 明确地址及既有权限。管理员和授权人事切换到有数据的页签时 SHALL 自动刷新目标页。

#### Scenario: 访问站点
- **WHEN** 未登录用户访问根路径或 /admin.html
- **THEN** 均 SHALL 到达同一管理登录入口，不经过旧员工 Web，原 API 和静态资源可用

#### Scenario: 切页与过期响应
- **WHEN** 其他会话更新员工或组织资料，用户切走再返回，期间发生快速切页或请求失败
- **THEN** 目标页 SHALL 自动显示最新可读数据，迟到响应不得覆盖新内容或重开已离开的页面，未保存输入受到保护，失败有明确提示并可重试

### Requirement: Flutter 任务关联客户按名称搜索

新建和编辑任务时，关联客户弹窗 SHALL 支持按客户名称即时搜索，范围限于当前可读名称且可关联的全部候选。

#### Scenario: 搜索和清空

- **WHEN** 用户输入带首尾空格的部分客户名称
- **THEN** 忽略首尾空格和字母大小写，显示跨页匹配结果，无匹配时给出中文提示，清空后恢复全部合法候选

#### Scenario: 选择与取消

- **WHEN** 用户从结果选中合法客户或取消弹窗
- **THEN** 选中时更新关联客户，取消时保持原关联，两种操作均保留其他草稿内容

#### Scenario: 搜索中撤权

- **WHEN** 搜索期间权限刷新，某匹配客户已不允许关联或读取名称
- **THEN** 保留查询词，移除失权候选，旧结果也无法完成关联

### Requirement: Flutter 任务负责人搜索可退出聚焦

任务新建和编辑表单 SHALL 允许用户退出员工搜索框，保留搜索词和负责人顺序，候选刷新不得抢回焦点或强制滚回搜索框。

#### Scenario: 点击或拖动退出

- **WHEN** 输入员工关键词后，点击空白、选中员工或拖动表单
- **THEN** 搜索框失焦且键盘收起，选人操作正常生效，异步响应到达后仍能继续浏览表单

#### Scenario: 切换输入框

- **WHEN** 从员工搜索框直接点击任务说明
- **THEN** 用户可立即输入说明，返回搜索框时仍可继续修改原关键词

### Requirement: 重建演示库时均衡展示任务标签

演示库初始化 SHALL 将未删除且有生效版本的种子任务按六种首标签颜色及无标签分成七组，各组数量最大差值为一条或零条。每项任务仅计一次，多标签按首项计色。分配仅用于演示初始化。

#### Scenario: 重建后查看任务

- **WHEN** 使用相同演示种子分别初始化两个空库
- **THEN** 两次按任务键得到相同分组，七组均有任务且满足数量要求，四位主要演示角色各自的常规任务均有多种颜色和无标签样例

#### Scenario: 保留标签对照样例

- **WHEN** 查看 task-upper-3、task-doing 和 task-employee-3
- **THEN** 第一条标签为空，后两条分别保持「重点镜头、动画联动」和「动画联动、重点镜头」的顺序及对应首色

#### Scenario: 保留已有库

- **WHEN** 保留已有演示库启动服务
- **THEN** 不重新分配任何已有任务的标签
