# 短信网关（Android）

一台专用安卓手机常驻运行的小程序：轮询 Pandora 后端的短信队列，用本机 SIM 卡把消息发出去，再把结果回执给后端。

它不是面向用户的短信通道，只服务管理端的一位管理员。合规边界见仓库根目录的说明。

## 结构

```
sms-gateway/
├── app/src/main/java/cn/pandora/smsgateway/
│   ├── MainActivity.java        操作界面：配置、启停、测试发送、看日志
│   ├── GatewayService.java      前台服务：定时拉取 → 发送 → 回执
│   ├── GatewayApi.java          后端 HTTP 契约（无第三方库）
│   ├── SmsTransport.java        发送能力接口
│   ├── AndroidSmsTransport.java 用系统 SmsManager 实现
│   ├── GatewayConfig.java       SharedPreferences 配置
│   ├── GatewayLog.java          最近 60 条运行日志
│   └── BootReceiver.java        开机自启（仅在启用状态下）
```

`SmsTransport` 是唯一的发送入口。以后换短信猫、厂商 SDK 或云短信，只加一个实现类，服务循环和后端契约都不用改。

## 构建

用 Android Studio 打开 `sms-gateway/` 目录，或命令行：

```bash
cd sms-gateway
./gradlew assembleDebug
```

产物在 `app/build/outputs/apk/debug/app-debug.apk`。

- 包名 `cn.pandora.smsgateway`，与主 App 完全独立，主 App 不必申请 `SEND_SMS`。
- `targetSdk 34`：刻意避开 Android 15 对 `dataSync` 前台服务每天 6 小时的限制。
- 没有第三方依赖，只需要 Android SDK 36 与 JDK 17+。

## 后端配置

```bash
PANDORA_SMS_ADMIN_PHONE=13800000000        # 唯一收件人
PANDORA_SMS_GATEWAY_TOKEN=<32 位以上随机串>  # 网关令牌
PANDORA_SMS_DAILY_LIMIT=20                 # 每日上限
PANDORA_SMS_PER_MINUTE_LIMIT=3             # 每分钟上限
```

令牌生成：

```bash
openssl rand -hex 32
```

`admin-phone` 为空时管理端面板会提示未配置；`gateway-token` 为空时 `/api/v1/gateway/**` 直接返回 503，不会裸奔。

数据库迁移 `V43__sms_gateway_outbox.sql` 会由 Flyway 自动执行。

## 联调

1. 启动后端，用管理员账号登录 `admin.html`，打开「紧急短信」，确认显示「已就绪」和脱敏后的收件人。
2. 手机安装 APK，授予短信与通知权限，加入电池优化白名单。
3. 手机端填服务器地址（如 `http://192.168.1.10:8080`）和同一个网关令牌，保存后点「启动网关」。
4. 管理端输入内容发送，观察手机日志与「最近发送」状态从「排队中」变为「已发送」。
5. 先用手机端的「发送测试短信」验证 SIM 卡本身能发，再测整条链路。

## 接口契约

| 方法 | 路径 | 鉴权 | 说明 |
| --- | --- | --- | --- |
| GET | `/api/v1/admin/sms` | 管理员会话 | 配置状态、今日计数、最近 10 条 |
| POST | `/api/v1/admin/sms` | 管理员会话 + `Idempotency-Key` | 固定发给管理员本人，内容 1–200 字 |
| GET | `/api/v1/gateway/sms/pending?limit=n` | `X-Gateway-Token` | 认领待发消息，最多 10 条 |
| POST | `/api/v1/gateway/sms/{id}/ack` | `X-Gateway-Token` | 回执 `SENT` / `FAILED` |

队列语义是「至少一次」：回执丢失时，两分钟后该行会被回收重发，可能重复一条，但不会丢。

## 换通道

新增一个 `SmsSender` 实现并去掉 `SmsOutboxSender` 的 `@Primary` 即可。例如接入阿里云短信时，实现类里直接调用 `SendSms`，返回 `SENT`，管理端和数据库都不用动。

## 限制

- 只发给一个固定管理员，接口不接受任意号码。
- 每台手机一次只处理一条，串行发送。
- 个人 SIM 卡有运营商风控，只适合每天几十条以内的内部应急，不能当业务短信通道。
