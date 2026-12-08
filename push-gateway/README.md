# 潘多拉推送（push-gateway）

一个能真正收到推送的安卓客户端，加上一个几十行的演示服务端。不依赖任何第三方推送
SDK，也不需要企业资质。

## 为什么是长连接

国内安卓没有可用的公共推送通道：FCM 在国内不可达，华为/小米/OPPO 等厂商推送要求企业
主体报备，阿里云移动推送同样要企业资质与签名审核。个人可用的办法只有一条——自己维持
一条到服务器的长连接。

这里用的是 **SSE（Server-Sent Events）**：服务器保持一个 HTTP 响应不结束，持续往里写
事件，手机端一直读。相比 WebSocket，它少一个协议实现，客户端用 `HttpURLConnection`
就够了，所以这个 App 一个第三方依赖都没有。

## 目录

```
push-gateway/
├── app/src/main/java/cn/pandora/push/
│   ├── MainActivity.java     配置界面 + 状态 + 日志
│   ├── PushService.java      前台服务，维持长连接、断线重连
│   ├── SseClient.java        SSE 客户端（纯 HttpURLConnection）
│   ├── PushEvent.java        一条推送消息
│   ├── Notifier.java         通知渠道与通知弹出
│   ├── PushConfig.java       服务器地址 / 设备名 / 令牌
│   ├── PushLog.java          最近 80 条运行日志
│   └── BootReceiver.java     开机自动恢复连接
└── server/server.py          演示服务端（Python 标准库，无依赖）
```

## 跑起来

服务端：

```bash
python3 server/server.py --port 8099
# 可选：--token your-secret，设置后 App 与服务端都要填同一个
```

发送一条：

```bash
curl -X POST http://127.0.0.1:8099/api/v1/push/send \
  -H 'Content-Type: application/json' \
  -d '{"title":"潘多拉提醒","body":"你有 2 个任务今天到期","level":"high"}'
```

也可以直接浏览器打开 `http://127.0.0.1:8099/`，有发送表单和在线设备列表。

手机端：

1. 安装 `app-debug.apk`，打开“潘多拉推送”。
2. 服务器地址填能访问到服务端的那一个：
   - 手机和电脑同一 Wi-Fi：`http://<电脑局域网 IP>:8099`
   - USB 调试联调：先 `adb reverse tcp:8099 tcp:8099`，再填 `http://127.0.0.1:8099`
3. 点“保存配置”→“启动推送”，首次会要求通知权限，允许。
4. 点“发送本机测试通知”，确认通知通道本身正常；再让服务端发一条，确认整条链路。

## 接口

| 方法与路径 | 说明 |
| --- | --- |
| `GET /api/v1/push/stream?device=xxx` | 设备订阅，`text/event-stream`，每 15 秒一个心跳 |
| `POST /api/v1/push/send` | JSON：`title` / `body` / `level`(normal\|high) / `to`(可选设备名) |
| `GET /api/v1/push/devices` | 当前在线设备 |
| `GET /send?title=&body=` | 命令行/浏览器快速发送 |

事件格式：

```
event: push
data: {"id":"84a17efcf67c","title":"潘多拉提醒","body":"...","level":"high","at":1796657154385}
```

## 接到潘多拉主程序上

现在这条链路是独立的，接进主工程只要替换服务端、复用客户端：

1. 后端加一个 `SseEmitter` 端点（Spring MVC 自带，不需要新依赖），参照
   `server.py` 的 `stream()`：维护 `Map<设备, SseEmitter>`，15 秒心跳，超时/异常时移除。
2. 管理端加一个“消息推送”页签，调 `POST /api/v1/admin/push`，鉴权沿用管理员会话。
3. 手机端的 `SseClient` / `PushService` 可以整体搬进 `android/` 主 App（包名改成
   `cn.pandora.mobile`，`PushService` 注册进主 App 的 manifest 即可），也可以保持现在
   这个独立 App 不变，两者都只是“读一条 SSE 流”。

## 已知限制

- 演示服务端是单进程内存态：重启后连接历史、发送记录都清空，设备会自动重连。
- 明文 HTTP 仅用于局域网联调。正式部署要换 HTTPS，并把 `usesCleartextTraffic` 关掉。
- 华为/荣耀需要允许后台运行（界面上有“加入电池优化白名单”），否则长时间息屏后系统会
  掐掉长连接；即使被掐，App 也会在下次唤醒时自动重连。
- 推送内容目前是纯文本，通知点击只是打开 App。要做“点通知跳到某个任务”，在
  `PushEvent` 里加一个 `route` 字段，`Notifier` 把它塞进 Intent 即可。
