## Why

Flutter 首页每日事项高度受固定上限且底部有额外留白，手机可用内容空间未得到充分利用。「我的」通知中心和手机推送设置之间缺失菜单分隔线。

## What Changes

- 每日事项按可用视口动态伸展，底部贴合导航栏上沿，取消额外留白及固定半屏、两周高度限制。
- 保留连续月历独立滚动、首页整体滚动和从工具栏返回上方事件纪与任务看板的手势。
- 在「通知中心」与「手机推送」之间增加与同卡片其他菜单项一致的分隔线。

## Capabilities

### New Capabilities

### Modified Capabilities

- `pandora-requirements-aligned-prototype`：Flutter 首页每日事项可用高度及「我的」菜单分隔。

## Impact

- Flutter `home_page.dart`、每日事项日历布局、`destination_pages.dart` 及相关 widget 测试。
- 无后端业务变更，可独立实现，建议在前两项完成后验收。
