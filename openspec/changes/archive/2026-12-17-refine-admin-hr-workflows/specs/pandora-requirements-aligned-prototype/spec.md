## ADDED Requirements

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
