# Flutter 页面切换优化

本次生产改动只在 `lib/features/daily_items/` 的三个文件中：月布局算法、控制器布局缓存和首页日历组件。公司日历、路由、后端和 Web 实现没有改动。

首页日历原先在 `SingleChildScrollView + Column` 中同时建立整个月份窗口的所有单元格，每次重返首页重复构建。现在按已知的月份高度使用 `ListView.builder`，仅构建可见月份及可见周行，屏幕外周行以相同高度占位；保留月份键、双向补月的偏移修正、尺寸变化及日期锚点恢复。拖动期间用独立的 `keepDragAlive` 标志保留原始手势所属月份，即使指针经过无有效日期的空格也不销毁手势。

月布局计算先过滤不相交或逆序范围，一次排序后分周分配车道，复用每周范围边界；日期命中列表仍保持原输入顺序。正常浏览不计算空的拖动预览。控制器以规范化月份保存最多 12 份布局，所有数据修订与账号 epoch 改变时清空；不可用可变数据 Map 的对象身份作为缓存正确性的依据。

## 验证

`month_layout_optimization_test.dart` 对照冻结的旧算法，覆盖 80 组随机数据、闰年、跨月、长跨度、逆序日期、不同车道上限、优先 ID、完整周布局，以及缓存更新/删除/账号切换/淘汰。既有日历交互测试继续覆盖跨年补载、跨月拖动、取消、多指、后台中断、尺寸变化和返回锚点恢复；滚动控制器断言面向 `ScrollView`，并限制静止时实际构建的月份数量。

完整离线回归从配置有效的隔离 profile 工程运行，`test` 链接到产品测试目录：

```sh
/Users/aoxiang/flutter-sdk/bin/flutter --no-version-check --suppress-analytics test --no-pub --reporter expanded test/core test/features test/widget_test.dart
```

## 同方案真机对照

结果位于 `output/flutter-optimization/`。使用此前保存的原始 profile APK 重跑优化前，再构建最终源码并跑优化后。测试入口、驱动、运行器、构建器和后端夹具脚本与原基线的 SHA-256 一致，记录在 `protocol-integrity.json`；报告器的说明文字改为依据当前测量值生成。逐帧口径与测试负载保持不变，详情见 [android-performance.md](android-performance.md)。

运行器读取固定 APK 路径 `output/flutter-performance/pandora-performance-profile.apk`，每次运行前须将要测量的 APK 放在该处；原始 APK 保存在 `output/flutter-optimization/before-profile.apk`。构建最终源码会更新固定路径。不要在手机测量期间运行构建或回归测试。

```sh
python3 flutter/tool/build_performance.py
/private/tmp/week13-perf-venv/bin/python flutter/tool/run_android_performance.py --device 已授权设备ID --output 全新结果目录
```

比较两个完成且清理成功的目录：

```sh
/private/tmp/week13-perf-venv/bin/python flutter/tool/compare_android_performance.py output/flutter-optimization/before/formal-run output/flutter-optimization/after/formal-run --output output/flutter-optimization
```

主报告采用重跑的原版与最终版，不将先前不同刷新率的试运行混入主表。手机仍使用原系统设置，没有锁定全局刷新率；报告列出两次设备读数。单台设备各一轮，适合作为这次改动的诊断证据，不能替代多机型、多轮交错或 release 长期测试。
