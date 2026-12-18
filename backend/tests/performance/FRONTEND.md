# 浏览器前端压力测试

使用 Python Playwright 操作本机无头 Microsoft Edge。测试拥有独立临时数据库和 18240 服务，普通 8080 服务不切换。当前测试基于后端优化后的 JAR，不修改产品前端代码。

```sh
/private/tmp/week13-perf-venv/bin/pip install -r backend/tests/performance/requirements-frontend.txt
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/run_frontend.py \
  --pilot --output output/week13-frontend/pilot-new
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/run_frontend.py \
  --output output/week13-frontend/formal-new
/private/tmp/week13-perf-venv/bin/python backend/tests/performance/build_frontend_report.py \
  output/week13-frontend/formal-new
```

需要 Java 21、本机项目 MySQL 13306、构建后的 `backend/target/pandora-backend-0.1.0.jar`、现有数据库选项文件，以及 JMeter 5.6.3。复用已安装的 Edge，不下载浏览器。Edge 可执行路径见 `run_frontend.py`；JMeter 路径可以通过 `--jmeter` 指定。输出目录必须为新目录。

正式夹具包含 256 名员工、1,200 条起始任务，每人一条基线事项和日志。另为测试账号创建 500 条当日事项，其中 100 条跨 7 天。当前日期来自服务的公司业务日。界面使用真实数据和 API，没有 mock；会话在夹具中建立并注入各自独立存储，本轮导航指标不包括登录和密码计算。

覆盖内容：

- 员工 Web 390×844、管理端 1440×900，各 5 次新浏览器上下文冷缓存导航，记录业务数据就绪、FCP、LCP 和 CLS。
- 通过真实分页加载全部 500 条事项；50 轮页面切换；4 倍 CPU 降速后的 10 轮切换；管理端 20 轮无结果搜索及清空，共 40 次。
- 后台 JMeter 32/128 虚拟用户，80% 读取、20% 创建，每档 45 秒；同时进行页面交互，按原始 JTL 时间窗核对是否位于加压期。
- 4/8 个浏览器上下文同时操作，各 5 轮。共享同机同浏览器并使用同一大数据账号，表示本机资源争用，不表示多台客户端或生产在线用户容量。
- PerformanceObserver 长任务和 Event Timing、前后显式 GC 的 JS 堆、DOM 与监听器数量、JavaScript 和 console 错误。

交互就绪耗时包含 Playwright 调度、自动滚动、API 请求、全局 `Pandora.idle()` 状态及两次 requestAnimationFrame；它不是正式 INP，也不表示整个等待期间页面都无法操作。50 ms 长任务数与完整交互耗时分开记录。

单上下文先将 500 条清单全部加载并缓存；多上下文从默认首屏清单开始，二者不可直接视为相同渲染条数下的并行性能对比。CPU 降速不等同真实手机。API 加压的部分切换会命中缓存，也可能等待推送引起的后台刷新，不能代替创建/保存操作的网络往返测试。

若某次交互跨越负载窗口，报告将其列为 `outside_load`，不放入窗内压力主图；原始样本全部保留。API 压力组样本较少，其 P95 是样本最大值，仅作本轮描述。没有预设产品 SLA，也没有生产容量或长时无泄漏结论。

输出包含原始 JSON、逐次与逐档 CSV、截图、加压 JTL、PDF/Markdown 和图表。结束后删除含令牌的 `private-users.csv`，并清理临时库和服务。测试依赖环境位于 `/private/tmp`，不会改变项目的产品依赖。
