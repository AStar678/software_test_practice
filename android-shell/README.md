# 旧套壳：沿用网站主题

此目录更新手机上的“潘多拉”旧套壳（`cn.pandora.mobile.debug`）。页面、按钮、卡片、字体和背景沿用根目录网站样式；顶部和底部原生控件的颜色由同一份 `潘多拉-手账主题.css` 生成。

`theme/website-shell.css` 仅适配容器宽高和隐藏由原生导航替代的网页导航，不定义配色。

## 在线加载版（0.2.3）

`build_online.py` 构建在线加载版：应用直接打开服务器上的 `潘多拉-交互原型.html`，前端更新后无需重新打包。改动点：

- `appUrl()`/`bundledPage()` 的页面路径由 `/__android__/index.html` 改为在线原型页，原生导航、返回键与通知联动逻辑不变；
- 页面加载完成后注入 `assets/app/android-runtime.js` 与 `assets/app/website-shell.css`（仍由 `/__android__/` 请求拦截器从 APK 提供）；
- APK 内不再打包整套前端，assets 仅保留上述两个适配文件。

先按下文准备 SDK、Apktool 和原签名文件，再用同一组参数运行 `python3 android-shell/build_online.py`。

输出为 `output/android-shell-online/pandora-shell-0.2.3-online.apk`，与 0.2.2 相同签名和包名，可直接覆盖安装。断网时应用会显示“暂时无法连接网站”的重试页，恢复网络后重试即可。

## 构建主题版（0.2.2）

`baseline/pandora-shell-0.2.1.apk` 是从用户手机备份的原始包。脚本在独立的 `.build/` 内解码该 APK 并替换展示层。

需要 Python 3、JDK 17/21、Android SDK Build Tools 35.0.0，以及 [官方 Apktool 2.12.1](https://github.com/iBotPeaches/Apktool/releases/tag/v2.12.1)。脚本按该发行版的 SHA-256 校验工具，并校验原 APK。

```sh
python3 android-shell/build_theme.py \
  --sdk /path/to/android-sdk \
  --apktool /path/to/apktool-2.12.1.jar \
  --keystore /path/to/original/debug.keystore
```

将示例路径替换为本机的工具和原调试签名文件，签名文件存放在仓库外。输出为 `output/android-shell-theme/pandora-shell-0.2.2-website-theme.apk`。

使用与原版相同的签名和包名覆盖安装，保留应用数据：

```sh
adb install -r output/android-shell-theme/pandora-shell-0.2.2-website-theme.apk
```

基线 SHA-256：`8407b22f3b99f8da38ccb9ec64cfd61c699a46a5bcf3760737aff8e556439154`。基线与本项目最初测试包的签名证书一致，仅声明 INTERNET 权限。

在荣耀手机上更新自建测试包后，系统可能再次关闭该应用的网络。遇到“无法连接本地后端”时，应先检查系统管家中该应用的“连接网络”设置。
