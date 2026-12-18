# Android 真机 profile 性能测试

本测试的目标是实际 Android 设备的 Flutter 构建帧、渲染帧和应用 PSS，不使用 debug 模式帧耗时替代 profile 结果，也不将宿主机 Widget 测试当作安卓真机指标。

当前准备状态与构建阻塞见 `output/flutter-performance/dependency-precheck.json`。脚本的 Dart 语法已由 SDK formatter 解析，Python 脚本已完成语法检查；尚无设备运行结果时不能宣称测试通过。

## 构建

```sh
python3 flutter/tool/build_performance.py
```

构建使用 `output/flutter-performance/profile-project` 的隔离 Android 配置，复用产品 `lib`，不修改原 Android 工程。测试包标识为 `cn.pandora.employee.flutter.performance`，名称“潘多拉性能测试”，采用 profile 引擎与独立应用存储，保留原 App。

脚本默认只做离线依赖解析。初次预检发现旧临时 pub 缓存已被清空，全局缓存缺少 22 个锁定版本；本次用户已明确授权补齐，使用 `python3 flutter/tool/build_performance.py --fetch-missing` 下载缺少的 Dart 与原生插件构建依赖，未升级锁定版本。以后仅在获得联网授权时使用该选项，不下载模拟器或系统镜像。暂存工程将包源从镜像映射到 pub.dev，并断言全部锁定依赖版本相同。

profile 引擎来自本机相同 engine revision 的 SDK 缓存。构建会把 SDK profile JAR 中现有的 embedding 类和 ARM64 native 库拆分为本地 Maven 工件，逐条核验内容相同，记录来源 SHA-256；不混用 debug native 引擎。构建后的 `kProfileMode` 会在设备测试中再次断言。

## 运行

手机需开启 USB 调试并允许电脑连接。先读取 `adb devices -l`，选择用户提供的已授权设备，检查 ARM64 架构。

```sh
/private/tmp/week13-perf-venv/bin/python flutter/tool/run_android_performance.py \
  --device 已授权的设备ID --output output/flutter-performance/formal-run
```

脚本拒绝覆盖已有同名性能测试包。只安装本次独立测试 APK，经 USB 反向映射访问本机 18241 API 和 18242 测试协调端口。账号、任务、事项全部来自临时数据库，不访问默认公网服务器，不重启普通 8080 服务。

数据为 256 名员工、1,200 条起始任务、500 条测试账号当日事项及额外 500 条自有日历任务。读取数据使用真实 API；不 mock 后端。fixture 通知预先标为已读，避免把大量合成通知推到手机上。登录走真实会话接口，令牌不编译进 APK 或写入报告。

测试覆盖 500 条事项数据就绪、30 次列表 fling、30 轮当日列表/首页路由切换、公司日历加载与 20 次滚动。测试结束移除端口反向映射、卸载仅本次新装的测试包，并清理临时后端和数据库。手机现有 App 和数据不清理。

## 指标口径

- `IntegrationTestWidgetsFlutterBinding.watchPerformance` 保留 SDK 原生汇总；同时保存每帧 build/raster/total 时长，及测试时设备报告的刷新率。
- 以明确帧预算计算超预算帧比例，分别列 build 和 raster；不把包含 idle 的测试总时长直接换算成 FPS，也不把 SDK 固定预算与高刷设备预算混淆。
- 路由数据就绪耗时包含网络与组件状态，单独记录；它不等同纯 CPU 渲染时间，也不包含完整系统进程冷启动。
- 仅在场景边界通过 ADB 对性能测试包采样 `dumpsys meminfo`，避免它触发 GC 干扰帧测量。PSS 是进程内存，不等同 Dart heap；边界最大观测值也不能作为运行峰值或泄漏结论。
- 滚动由 WidgetTester 在真实 profile 应用中合成触摸；路由循环通过产品 GoRouter 进入真实页面。不是人工触摸端到端延迟测试。
- 单台设备、单轮测试受设备刷新率、温度、电量与系统负载影响，不代表所有安卓机型；当前方案也不包含多小时耐久性。
