# 潘多拉

潘多拉包含 Flutter 员工 App、员工 Web、PC Web 管理端及共用 Java 后端。员工客户端提供工作台、日程、日志、统计和我的五个栏目。

现行规格见 [OpenSpec](openspec/specs)。[V6 修订版（2026-11-08 更新）](docs/requirements/潘多拉-产品需求文档-V6修订版.md) 及更早版本保留为需求历史。

## 客户端与后端

| 部分 | 代码与入口 | 负责范围 |
| --- | --- | --- |
| Flutter 员工 App | `flutter/`，Android 宿主在 `flutter/android/` | 现行员工 App 的开发和 APK 构建入口，直接请求共用后端 API。 |
| 员工 Web | 根目录 `index.html`、`潘多拉-*.html/css/js` | 提供员工工作台、日程、日志、统计及个人资料等业务界面。 |
| Web 管理端 | 根目录 `admin.html`，访问 `/admin.html` | 管理员在电脑浏览器维护完整组织计划、展示职位、员工身份、停用与业务接管、管理员账号及公司信息。`/debug.html` 仅供调试。 |
| 共用后端 | `backend/`，API 前缀 `/api/v1` | Java / Spring Boot 提供认证与会话、组织和权限校验、任务及审批与交接、日程数据、日志、通知、统计与规则分析、个人资料接口，统一负责业务裁决、版本冲突、幂等和 MySQL 持久化；同时托管 Web 静态页面。 |

网页静态文件随后端 Maven 构建打包。员工 App 的构建和安装见 [Flutter 员工端说明](flutter/README.md)。早期 Java Android 工程已退役，源码可从 Git 历史查阅。旧套壳的重建与签名见 [套壳说明](android-shell/README.md)。

## 启动

需要 Java 21、Maven 3.9+、MySQL 8.4+、Python 3、OpenSSL 和 curl。

```sh
cd backend
./scripts/start.sh
```

打开 http://127.0.0.1:8080。普通启动默认不灌入演示数据。旧库先按 [受控升级与恢复说明](backend/docs/fixed-model-upgrade.md) 演练；新演示库必须通过显式目标和标识准备，见 [后端说明](backend/README.md)。

## 项目内容

- 根目录 HTML、CSS、JS：原型页面及后端接入。
- `backend/src`：后端源码、数据库迁移、模拟数据和单元测试。
- `backend/scripts`：启动、停止、数据库导出及集成检查。
- `backend/database/pandora.sql`：历史 V4 数据快照，非本轮最终结构或验收证据。
- `flutter/` 存放员工 App，构建说明见 [Flutter 员工端说明](flutter/README.md)。
- `android-shell/` 存放早期 Web 套壳基线及重建脚本，见 [套壳说明](android-shell/README.md)。
- `sms-gateway/` 存放独立短信网关，见 [短信网关说明](sms-gateway/README.md)。
- `backend/docs`：API 示例和实施说明。
- `docs/requirements`：PRD、历史草案及需求来源。
- `docs/reviews`：需求审计、偏差分析；历史结论仅适用于其注明的代码基线。
- `docs/guides`、`docs/references`：调试指南与界面参考截图。
- `openspec`：规格与变更记录；已完成变更位于 `openspec/changes/archive`。
- `audit`：按日期保存的检查结果和截图。

文档入口见 [文档导航](docs/README.md)。

演示账号、运行环境和配置详见 [后端说明](backend/README.md)。本机数据库密码、登录会话、构建缓存和临时产物不提交到 Git。
