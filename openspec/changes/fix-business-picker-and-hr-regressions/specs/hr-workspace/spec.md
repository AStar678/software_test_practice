## ADDED Requirements

### Requirement: HR actions follow the displayed employee

人事档案 SHALL 始终将姓名、展示职位、工作职责、合同及对应操作绑定到同一员工。切换员工时，旧档案的迟到响应 SHALL 不覆盖新选择或恢复已离开的档案。保存职位、工作职责和新建合同 SHALL 以提交时显示的员工为目标。保存完成后的刷新 SHALL 仅更新仍打开的同一份档案。

#### Scenario: Keep the selected employee when responses complete out of order
- **WHEN** 人事先打开甲再打开乙，乙的档案及合同先返回，甲的响应随后到达，然后人事修改职位、保存职责或新建合同
- **THEN** 页面持续显示乙的资料与合同，每次操作只提交给乙

#### Scenario: Ignore a response after leaving the employee file
- **WHEN** 人事打开档案后返回列表、切换到其他人事页或退出，原请求才完成
- **THEN** 人事继续停留在当前页，旧档案及合同不会重新显示

## MODIFIED Requirements

### Requirement: Synthetic HR demonstrations only

受控演示 SHALL 使用合成员工账号、合成合同及示例 PDF，覆盖临近到期、已到期、续签和无固定截止日。当前演示包含人事部及可登录人事页的人事部长账号。普通启动、升级和未明确要求的演示准备 SHALL 不创建或替换人事授权、合同、附件或现有员工资料。

显式准备 SHALL 校验指定目标库和标记。准备脚本 SHALL 支持种子生成的当前清单版本，成功输出 SHALL 报告库中的实际清单版本。在同一当前版本演示库重复准备 SHALL 保留员工账号、人事授权及已有编辑。历史版本演示库需要通过显式受控重建或另建隔离演示库使用新种子，重复准备 SHALL 不自动升级或覆盖旧库。

#### Scenario: Prepare an isolated HR demonstration
- **WHEN** 显式准备当前版本的空演示库，用人事部长登录并编辑一条演示记录，然后在同一库用相同标记重复准备
- **THEN** 能切换独立管理员和该人事部长，前后两次输出一致的实际清单版本，人事部、账号和授权不重复，已有编辑保留

#### Scenario: Protect older and ordinary databases
- **WHEN** 对旧版演示库或标记不符的库尝试重复准备，或正常启动及迁移普通业务库
- **THEN** 不在这些库中注入演示人事资料，不覆盖已有数据，准备被拒时反馈原因
