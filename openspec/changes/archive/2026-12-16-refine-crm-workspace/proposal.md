## Why
员工无法区分未授权字段和空值，查看来源及编辑时还会因权限轮询闪屏。客户列表需要提供简洁的活跃筛选，同时保护任务明细。

## What Changes
- **BREAKING** 用全部和活跃中取代旧筛选，退役服务需求输入与授权，收紧时间字段和名称授权依赖。
- 精简主页，统一时间和状态，稳定刷新。保留独立的客户任务只读详情，复用任务样式。
- 隔离旧关联权限，纠正演示数据。

## Capabilities
### New Capabilities
无。
### Modified Capabilities
- `customer-business-workspace` 调整列表、字段、授权、演示及展示规则。

## Impact
涉及 Flutter CRM、任务展示组件、后端客户查询、授权、演示种子及回归测试。普通任务权限与历史数据保留。
