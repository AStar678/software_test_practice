# Week13 本机性能测试

依据课件第 28 页，使用 Apache JMeter 对核心 API 做负载测试，采集并发数、响应时间、吞吐量、错误率和资源数据。该目录只包含测试及报告工具，不修改业务实现。

## 执行

需要 Java 21、Python 3.12+、项目本机 MySQL 13306，以及已经构建的 `backend/target/pandora-backend-0.1.0.jar`。数据库凭据通过项目既有 `.runtime` 配置读取，不写入报告。应用和本机 JMX 测试端口分别为 18228、18991，执行前应空闲。

从 [Apache 官网](https://jmeter.apache.org/download_jmeter.cgi) 下载 JMeter 5.6.3，并校验官方 SHA-512。将工具解压在忽略目录中。以下命令从仓库根目录执行，输出目录必须是新的：

```sh
python3.12 -m venv /private/tmp/week13-perf-venv
/private/tmp/week13-perf-venv/bin/pip install -r backend/tests/performance/requirements.txt
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/run_week13.py \
  --jmeter output/week13-performance/tools/apache-jmeter-5.6.3/bin/jmeter \
  --output output/week13-performance/formal-run
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/build_week13_report.py \
  output/week13-performance/formal-run
```

可用 `--only pilot` 先做预检，预检输出使用另一目录。完整测试包含预检、1/8/32 并发负载、64/128/256 并发压力、180 秒稳定性、独立低负载复测，以及 1/8/16 并发登录测试。通常需要约 12 分钟，依赖本机性能。

## 数据和口径

- 随机临时数据库由现有 `Fixture` 持有和清理，现有普通业务库及 8080 服务不作为目标。
- 256 个合成员工账号、1,200 条初始任务及日志、事项和通知。普通业务阶段使用预建会话，账号池每轮轮换；登录阶段通过真实登录接口。
- 每档前停止临时应用，恢复相同的私有快照并重启，然后预热 30 次读取。各档的创建数据只影响本档，独立低负载复测不能证明同进程自然恢复。
- JMeter 使用 HTTP 取样器、CSV 配置、Groovy 前置处理器、JSON/状态断言、定时器及命令行 HTML 报告；线程数表示虚拟用户数，不表示同时在线人数。
- 混合请求为 80% 读取、20% 创建；具体端点和比例见 JMX。响应超时 10 秒；每次创建采用新幂等键。
- 课件未给数值 SLA。本轮选用 P95 ≤ 1 秒、错误率 ≤ 1% 作为工作判据，报告明确标注其来源。
- 正式结果保留所有状态和业务断言失败，不做隐藏错误的自动重试；预期的版本冲突单独作为并发正确性检查。
- CPU 单核 100% 口径；RSS 为进程内存，JMX 另记堆和 GC；I/O 为主机口径。JMeter 的进程 CPU/RSS 包括启动脚本及其 Java 子进程。
- 主机剩余内存小于 768 MB 或应用 RSS 大于 2 GB 时停止负载并保留原因；该保护不等同于产品性能要求。

报告、汇总、每档原始 JTL、JMeter 仪表盘、CPU/内存/I/O CSV、JMX 连接池数据和命令均保留在输出目录。含令牌的临时 CSV 和数据库快照会在结束时删除。报告不包含响应正文、请求头或鉴权信息。

课件另选的安全/可用性测试属于另一提交项，本次未执行，也未上传飞书。

## 优化前后比较

保留原始输出，使用相同驱动和 JMX 重新运行至新目录，再执行：

```sh
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/compare_week13.py \
  output/week13-performance/formal-run output/week13-optimization/formal-run \
  --output output/week13-optimization
```

比较工具核对账号规模、场景时长、思考时间、负载比例、堆与连接池设置，并检查驱动/JMX/监控程序与优化前结果包的 SHA-256。输出逐档 CSV、对比图、Markdown 和 PDF；不覆盖原始优化前数据。数据库 V54 的员工互斥表属于被测实现变更，业务基线规模不变，随机 ID 与创建时刻会重新生成。

优化验证另见 `backend/scripts/check_independent_writes.py`（真实锁竞争）、`check_actor_guard_upgrade.py`（跨版本幂等重放）及 `check_task_visibility_plan.py`（等价可见性与执行计划）。

最终复测另外运行 `python3 backend/tests/performance/monitor_event_backlog.py output/week13-optimization/formal-run`，每 10 秒只读记录隔离测试库的待投递事件数和无接收人待投递数。对比报告只按各档 JTL 的实际测量时间窗选取样本；没有优化前同口径事件样本，不能用它量化前后投递延迟改善。恢复基线期间的事件年龄也不能当作实际投递耗时。
