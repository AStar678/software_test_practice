# 合同短信网关

这台 Android 手机通过 SIM 卡执行潘多拉后端下发的合同提醒。员工业务应用独立保留。

构建：`./gradlew assembleDebug`；安装：`adb install -r app/build/outputs/apk/debug/app-debug.apk`。
Android SDK 路径通过本机 `local.properties` 的 `sdk.dir` 设置，不提交到仓库。

打开「合同短信网关」，配置服务器地址和共享令牌，允许短信权限后启动。连接电脑本地后端时执行 `adb reverse tcp:8080 tcp:8080`，服务器填 `http://127.0.0.1:8080`。拔插 USB 后重新执行映射。

服务常驻通知栏并在启用状态下尝试开机恢复。Android 发送回调用于确认运营商接受，回执按任务保存，网络恢复后避免重复发送；结果未知时需要人工核查。运营商接受不等同于收件人已收到或阅读。

规则、环境变量、运行限制见 [合同短信说明](../backend/docs/contract-expiry-sms.md)。
