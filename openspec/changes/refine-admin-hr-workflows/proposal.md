## Why
HR 可能将实际入队当成检测，过期搜索结果也会误导员工选择。组织变更需要在生效前核对影响，提交后的反馈需要明确区分保存与回读。

## What Changes
- 合同清单优先并直达档案，收纳通知配置。**BREAKING** 手动短信和飞书扫描改为无副作用预览与确认入队。
- HR 搜索只接受最新结果。组织方案提交前预览差异。员工资料和组织方案区分写入及刷新结果。

## Capabilities
### New Capabilities
无。
### Modified Capabilities
- `hr-workspace` 调整到期、通知及搜索行为。
- `pandora-requirements-aligned-prototype` 增加管理端提交保护与反馈要求。

## Impact
涉及 admin.html、HR 提醒接口、组织方案和浏览器回归。维持自动调度与现有账号体系。
