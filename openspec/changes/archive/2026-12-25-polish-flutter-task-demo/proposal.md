## Why

Flutter 创建任务时，客户名单只能逐行翻找，搜索员工后又容易被键盘和焦点拉回搜索框。演示每次重建数据库，当前种子任务大多没有标签，日历难以呈现不同颜色和标签状态。

## What Changes

- 在任务新建和编辑共用的关联客户弹窗中按名称搜索，保留授权检查。
- 允许用户通过点空白、选人或拖动表单结束员工搜索输入，保留关键词和已选顺序。
- 重建演示库时将六种首标签颜色和无标签作为七组均衡分配，保留有序多标签样例。
- 排除存量数据处理、任务表单标签筛选和 CRM 客户停用。

## Capabilities

### New Capabilities

无。

### Modified Capabilities

- `pandora-requirements-aligned-prototype`：补充 Flutter 任务表单搜索交互和演示任务标签分布要求。

## Impact

涉及 Flutter 的 TaskFormPage、AssigneePicker、后端 DemoSeed 和相应回归测试。复用现有客户列表及任务标签接口，无需数据库迁移或新依赖。
