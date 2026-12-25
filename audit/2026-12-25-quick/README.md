# 潘多拉答辩前快速回归 · 2026-12-25

业务代码基线 `1c0a2c2`。本轮只新增测试。[执行结果摘录](results.txt)

| 检查 | 复跑命令 | 结果 |
|---|---|---|
| Java 后端 | 在 backend 运行 `mvn -o test` | 308 通过，0 跳过。首次受沙箱本地监听限制，解除限制后重跑成功 |
| Flutter 原有测试 | 在 flutter 运行 `flutter test --no-pub -r expanded` | 417 通过，33 跳过，未启动隔离后端及双会话环境 |
| 新增用例后复跑月历测试 | 在 flutter 运行 `flutter test --no-pub -r expanded test/features/month_layout_optimization_test.dart` | 4 通过，含 3 条已有用例，与上一行重叠 |

## 单用户反复查看同月事项

[新增测试](../../flutter/test/features/month_layout_optimization_test.dart)使用模拟 HTTP 响应，执行实际 Flutter 分页、合并和月历缓存逻辑。

- 同月 1001 条事项按每页 50 条读取，21 次请求，末页仅 1 条，全部载入。
- 同一账号在同一控制器内连续 30 次请求该月不同日期，复用同一月历布局，新增接口请求为 0。
- 模拟删除末页唯一事项，显式刷新后请求 20 页，剩余 1000 条，旧记录清除，布局重新计算。

该用例验证请求次数和缓存正确性。真实网络延迟、跨页面生命周期、真机帧率和内存峰值未测。

## 可引用的历史性能结果

[12 月 17 日后端优化复测](../../backend/docs/performance-optimization-2026-12-17.md)记录本机 JMeter 256 并发混合负载下，P95 从 4847 ms 降至 3063 ms，成功吞吐从 106.98 提升到 172.59 请求/秒。高负载下 P95 仍超过当时 1 秒的目标。结果仅对应当次环境，不推算生产人数。

[Web 测试方案](../../backend/tests/performance/FRONTEND.md)和 [Android 测试方案](../../flutter/tool/android-performance.md)均涉及单账号 500 条事项。当前工作区未找到对应原始性能报告，本轮未重跑压力测试。

## 追加实测 · 单账号同月数据规模对比

[原始 15 组样本](month-cache.csv) · [测试代码](../../flutter/test/features/month_cache_benchmark.dart) · [答辩讲稿](答辩讲稿.md)

| 事项数 | 首次请求 | 首次读取及布局 | 30 次复用总耗时 | 额外请求 | 首读前后进程 RSS 差值 |
|---:|---:|---:|---:|---:|---:|
| 100 | 2 | 3.13 ms | 0.83 ms | 0 | +0.45 MiB |
| 1000 | 20 | 15.68 ms | 0.59 ms | 0 | +0.84 MiB |
| 5000 | 100 | 47.60 ms | 0.24 ms | 0 | +4.88 MiB |

各档独立运行，预热 1 轮，正式 5 轮取中位数。每轮新建账号状态容器，同月事项均匀分布，每页 50 条。首次计时包含模拟接口、分页解析、合并及月历布局。随后同容器连续请求 30 个不同日期，逐次检查布局对象复用。已在抽取共用测试数据后复跑月历 4 项，全部通过。

重点是三档复用都没有新增请求。亚毫秒耗时受运行时预热和调度影响，不能推断数据越多复用越快。RSS 取测试进程首读后减首读前，受垃圾回收影响，个别轮次为负，不能代表手机峰值或判断泄漏。5000 条仍需顺序请求 100 页，真实网络会放大等待时间，值得评估按需加载。本轮未连接真机或真实网络。

在 flutter 目录复跑：

```sh
for n in 100 1000 5000; do
  flutter test --no-pub -r expanded --dart-define=ITEM_COUNT=$n test/features/month_cache_benchmark.dart
done
```
