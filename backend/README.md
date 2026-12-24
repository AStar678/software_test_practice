# 潘多拉后端与本机演示

Java 21 / Spring Boot 3.5.16 / MySQL / Flyway。后端根路径 `/` 和 `/admin.html` 均进入 PC 管理端，员工 Web 请直接访问 `/潘多拉-交互原型.html`，API 前缀 `/api/v1`，`/health` 检查数据库连接。员工界面保留首页（事件纪、任务看板、每日事项）、公司页（月/日任务日程）、日志、统计和我的。

## 启动与演示

需要 Java 21、Maven 3.9+、MySQL 8.4+、Python 3、OpenSSL 和 curl；本轮数据库检查实际使用 MySQL 9.3。仓库根目录执行：

```sh
cd backend
./scripts/start.sh
```

服务默认 http://127.0.0.1:8080，项目 MySQL 端口13306。普通启动 `PANDORA_SEED=false`，迁移保留已有数据，不自动初始化或清理。`./scripts/stop.sh` 停止应用但保留数据库。已有旧库先执行 [升级/恢复流程](docs/fixed-model-upgrade.md)。数据库凭据保存在本机 `.runtime`，不提交。

启动会检查所需命令及 MySQL 客户端、服务端能否运行；失败会直接显示错误。服务启动后立即退出会显示本次日志，等待数据库、演示准备服务和后端就绪时定期输出进度，失败或超时附带最近日志；构建会显示 Maven 输出。macOS 上若 Homebrew 更新依赖后出现 `Library not loaded`，应修复或升级 MySQL，使其与依赖版本配套；升级前确认官方支持的升级路径。若兼容的旧版依赖仍在本机，也可临时用 `MYSQLD_LIBRARY_PATH` 指定其 `lib` 目录，此设置仅传给项目 MySQL，不修改 Homebrew 全局链接。依赖修复后正常启动无需此变量。启动日志位于 `.runtime/mysql-console.log` 和 `.runtime/mysql.log`。

### 演示：每次启动都是同一份初始数据

演示统一用 `pandora_demo` 库，占 8080。脚本默认**整库重建**：停掉占用 8080 的本项目后端 → drop 并重建 `pandora_demo` → 重新授权 → 构建 JAR → `--initialize` 首次准备 → 以 `PANDORA_DB_URL` 指向演示库启动。普通库 `pandora` 不受影响。

```sh
cd backend
./scripts/start-demo.sh          # 构建 JAR → 重建 pandora_demo → 首次准备 → 启动
./scripts/start-demo.sh --keep   # 沿用上次演示数据（保留界面编辑），不重建、不补数据
python3 scripts/prepare_demo.py --database pandora_demo --demo-marker local-web-v2   # 已准备库上的单独重复准备，同样保留编辑
PANDORA_SKIP_BUILD=1 ./scripts/start-demo.sh   # 跳过重新构建，必须先已有含当前种子的 JAR
./scripts/stop.sh                # 同时停止演示实例
```

`--keep` 和单独重复准备都不会写入本次新增的种子样本；只有不带保留参数的默认启动（或显式指向新的空演示库后首次准备）才会得到当前种子。`PANDORA_SKIP_BUILD=1` 复用 `target/pandora-backend-0.1.0.jar`，若该 JAR 早于本次种子/资源改动，页面会继续加载旧内容，需先正常构建一次。没有为旧演示库补数据的升级器，也没有清空业务表的路径：重建只发生在脚本 drop/create 指定演示库时。

种子 UUID 由 seed key 确定性派生（`UUID.nameUUIDFromBytes("pandora.demo.v2/"+key)`），因此每次重建得到**逐位一致**的员工/任务/日志 ID，只有业务日期随启动当天取值。这也是本脚本选择「整库重建」而不是「清表」的原因：`DemoSeed` 的契约是幂等且**绝不删除或重置**已有数据，并拒绝在无标识的非空库上初始化；要拿到干净初始态只能重建库，不能在活动 schema 里清行。`PANDORA_DEMO_DB`、`PANDORA_DEMO_MARKER`、`PANDORA_PORT`、`PANDORA_SKIP_BUILD=1` 可覆盖默认值。

默认演示的公司共用标签目录至少包含两种颜色可辨的标签（`tag-focus` 珊瑚红“重点镜头”与 `tag-animation` 湖蓝“动画联动”，均由稳定 seed key 派生）。至少两条正常任务和两篇近期日志各带两个有序标签：任务首标签决定其月/日/清单取色，详情与日志展示完整有序集合；其余任务和日志保留单标签或无标签对照，主线任务数量不变。

当前默认演示主线为“光屿动画”：创始人为苏景昕，部门总监苏格拉底（故事部），组长柏拉图（分镜组），动画师亚里士多德；另有人事部长孟柯（手机号 `13800000051`），可从人事入口登录。公司项目、十个公司事项、四人各自 10–20 条任务、事项、近期日志和通知均来自真实种子。默认演示不再包含 110 条分页、八项重叠/全天、跨年/午夜/零时长等极限数据；这些数据只存在于 `backend/scripts/check_demo_extremes.py` 的独立一次性夹具。

替换旧演示主线必须显式重建；普通启动、Flyway 结构迁移和页面刷新都不会清空或重置演示数据。重建会丢弃 `pandora_demo` 内的手工编辑，不能指向 `pandora` 或其他业务库。重建前先停止写入并备份该演示库；恢复时停止演示后端，用升级前备份恢复到隔离库，再以 `PANDORA_DB_URL` 指向该库启动。极限夹具与默认演示分开运行，不要求也不允许向默认四角色重新灌入上百条测试任务。

### 手工分步准备

演示准备只接受**已存在、明确指定的空库**，应用数据库账号须已有该库 DDL/DML 权限。下面的 `pandora_demo` 是需要事先单独创建和授权的演示库，不应替换成普通业务库。先构建 JAR，再从仓库根目录执行：

```sh
python3 backend/scripts/prepare_demo.py --database pandora_demo --demo-marker local-web-v2 --initialize --output backend/.runtime/demo-manifest.json
python3 backend/scripts/prepare_demo.py --database pandora_demo --demo-marker local-web-v2 --output backend/.runtime/demo-manifest.json
```

首次准备写入数据库名、标识、当前清单版本和公司业务日；以后必须匹配当前种子版本，旧版本库不会被自动升级。工具不建库、不删库、不清业务表，拒绝非空且无标识的库。重复准备和重启保留 ID、排期与实际用户编辑。工具启动并关闭自己的临时服务，默认18194；查看演示可使用已配置该演示库的 `PANDORA_DB_URL` 启动构建 JAR（`PANDORA_SEED=false`），避免修改普通库连接配置。

劳动合同演示使用 [劳动合同模板.docx](demo-assets/劳动合同模板.docx) 和 [劳动合同识别示例.docx](demo-assets/劳动合同识别示例.docx)：模板可直接填写并签署，识别示例使用合成员工、期限、薪资和补充条款，可用于真实识别、入职及人事档案回读。商城演示使用 [商城客户导入示例.xlsx](demo-assets/商城客户导入示例.xlsx)。以独立管理员登录 PC 管理端，上传文件并预览，在新建客户类型中将「示例客户小岚」选为个人、「示例星河工作室」选为企业，然后确认。再次导入同一文件应显示四笔订单均无变化。新版种子保留青禾文创的任务与跟进日志，并为苏格拉底提供客户名称和任务查看权。


演示员工及独立管理员的默认登录密码为 `111`（可用 `PANDORA_DEMO_PASSWORD` 在首次准备前覆盖；只影响演示应用账号，不改变数据库连接密码）；清单文件包含实际身份和对象 ID，权限为600，不进入 Git。seed key 是清单定位键，不能用于登录。

| 入口 | 登录字段 | 示例 | 固定身份 |
| --- | --- | --- | --- |
| 员工 Web | phone | 13800000001 | 创始人 |
| 员工 Web | phone | 13800000002 / 13800000003 | 故事部 / 制作部负责人 |
| 员工 Web | phone | 13800000011 / 13800000012、13800000021 / 13800000022 | 四个团队负责人（号码均为11位，以清单为准） |
| 员工 Web | phone | 13800000004 / 05 / 06 | 普通员工 |
| PC 管理端 | accountName | admin | 独立管理员，无员工位置或业务权限 |

清单版本 11 含 15 名员工、1 名独立管理员、3 个部门、4 个团队、62 条任务、12 篇日志、10 条公司事项和 24 位客户。四位主角各有准备日前第 2 至第 4 天的工作日志，今天和昨天留给现场新建和补写。六种共用标签用于已有任务。新增的 21 位客户只有基础资料，原客户的商城资料和授权保留。

使用当前 JAR 和项目 MySQL 时，运行 `python3 backend/scripts/check_final_demo.py` 检查种子、管理端和员工 Web。运行 `python3 backend/scripts/check_calendar_sessions.py` 可用两个真实会话验证 Flutter 审核红点和日历详情，需要空闲的 8080 端口、Flutter 与 curl。两个脚本均使用临时隔离库。

## 当前业务契约

员工只按 `{"accountType":"employee","phone":"…","password":"…"}` 登录；管理员只按 `{"accountType":"admin","accountName":"…","password":"…"}` 登录。accountType 必填，旧 username、混合标识、缺类型均返回400 `INVALID_LOGIN_CONTRACT`；类型错误不跨空间回退，重复员工登录手机号被拒绝。详见 [API 示例](docs/api-examples.http)。

员工姓名/手机号仅管理员可改；改号保留员工 ID、同步登录键并撤销全部会话。本人可改头像、邮箱和密码。手机号仅本人及实际管理链上级的鉴权详情可读，邮箱仅本人，目录/通知/审计/分析均不含联系方式。管理员建号或重置密码只返回一次随机初始密码，首登强制改密，重放不返回密码。

组织通过完整结果计划保存：固定创始人、每部门/团队恰好一负责人、每员工一个位置、普通员工必须归团队、所有有效员工须有展示职位。职位名称不参与权限；员工不能维护团队或角色授权。管理员执行组织调整、停用和正式业务接管，不能承接员工任务。任务保留原创建来源，另存唯一当前业务责任及接管历史。

创建/重提由创建者直属上级审核，固定创始人创建免审；其他操作由当前业务责任方审核，申请人与审核人相同时直接生效并留历史。修改/重开仅业务责任方，进展/完成仅有效负责人；查看不等于操作权。交接仅本人或直属上级发起，接收限工作圈（创始人公司范围）。停用前须完成任务交接、岗位继任、待审处置及业务责任接管。

写命令需 `Idempotency-Key`；对象修改携带最新 GET 的 ETag 到 `If-Match`，完整组织计划使用公司版本及各行版本。缺版本428、旧版本412、同键不同请求409，无权对象通常404。版本与当前权限检查先于重放缓存。登录/会话与密码接口按各自契约处理。

## 构建与检查

```sh
cd backend
python3 scripts/check_startup_failures.py
mvn -o -B -ntp -Dmaven.repo.local=.runtime/m2 test package
cd ..
python3 backend/scripts/check_final_workflow.py --phase all
python3 backend/scripts/check_web_resources.py --repo . --jar backend/target/pandora-backend-0.1.0.jar --output audit/refactor-pandora-organization-and-workflows/web-resources-final.json
```

离线 Maven 要求依赖已缓存；首次构建去掉 `-o` 下载依赖。Chrome 浏览器验收使用本机 Google Chrome；各集成检查拥有独立临时数据库、服务和清理过程，不应传普通库。覆盖与旧命令迁移见 [当前检查映射](docs/current-checks.md)。本轮实施证据见 [implementation-notes](../openspec/changes/refactor-pandora-organization-and-workflows/implementation-notes.md)，须另行独立验证后归档。

修改根目录 HTML/JS/CSS 后需重新构建 JAR；资源白名单和实际响应一致性由 `check_web_resources.py` 检查。历史 `database/pandora.sql` 是 V4 快照，不能当作本轮最终结构。

合同提醒保留短信渠道，飞书通知已移除。并发采样、瓶颈及优化顺序见 [2026-12-17 并发评估](docs/concurrency-assessment-2026-12-17.md)；复现脚本为 `scripts/benchmark_concurrency.py`，使用独立临时数据库。

按课程课件执行的 JMeter 核心接口负载、压力、稳定性及资源监控测试见 [Week13 性能测试说明](tests/performance/README.md)。该套测试恢复相同基线数据后分别测试 1–256 个虚拟用户，输出原始 JTL、HTML 仪表盘和 PDF 报告。

每日事项长尾与高并发排队的实现调整、正确性验证及升级说明见 [性能优化与同方案复测](docs/performance-optimization-2026-12-17.md)。

## Android 接入影响

共用后端的登录载荷、四层身份、只读姓名/手机号、审核路由与接管来源均已改变，旧 username 登录不兼容。现行员工 App 的接口接入、构建与验收见 [Flutter 员工端说明](../flutter/README.md)。
