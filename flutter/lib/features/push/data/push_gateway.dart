import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 手机推送的连接状态；原生层上报，界面只负责呈现。
class PushStatus {
  const PushStatus({
    required this.supported,
    required this.running,
    required this.state,
    required this.error,
    required this.allowed,
  });

  const PushStatus.unsupported()
      : supported = false,
        running = false,
        state = '不支持',
        error = '',
        allowed = false;

  /// 当前平台是否实现了推送服务（本轮只有 Android）。
  final bool supported;

  /// 前台长连接服务是否存活。
  final bool running;

  /// 原生层状态文案：连接中/已连接/重连中/已停止/登录已过期等。
  final String state;

  /// 最近一次连接错误；空串表示没有错误。
  final String error;

  /// 系统通知权限是否已授予。
  final bool allowed;

  factory PushStatus.fromMap(Object? value) {
    if (value is! Map) return const PushStatus.unsupported();
    return PushStatus(
      supported: value['supported'] == true,
      running: value['running'] == true,
      state: value['state']?.toString() ?? '未知',
      error: value['error']?.toString() ?? '',
      allowed: value['allowed'] == true,
    );
  }
}

/// 与 Flutter 安卓宿主中的原生推送服务通信。
///
/// 服务端长连接、前台服务、系统通知与兜底闹钟都在原生层完成；Dart 侧只做会话同步、
/// 状态呈现和用户操作，避免后台长连接依赖 Flutter 引擎存活。
class PushGateway {
  PushGateway({MethodChannel? channel})
      : _channel = channel ?? MethodChannel(channelName);

  static const String channelName = 'cn.pandora.employee.flutter/push';
  static const PushStatus _unsupported = PushStatus.unsupported();

  final MethodChannel _channel;

  bool get _isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<PushStatus> status() => _invokeStatus('status');

  Future<PushStatus> start() => _invokeStatus('start');

  Future<PushStatus> stop() => _invokeStatus('stop');

  Future<PushStatus> restart() => _invokeStatus('restart');

  Future<bool> requestNotificationPermission() async {
    if (!_isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 登录/刷新后把同一会话交给原生服务；[start] 为 false 时只保存不拉活（用户暂停态）。
  ///
  /// 保存失败必须向上报告，不能伪装成「当前平台不支持」。
  Future<PushStatus> syncSession({
    required String origin,
    required String token,
    bool start = true,
  }) async {
    if (!_isSupported) return _unsupported;
    try {
      final raw = await _channel.invokeMethod<Object?>('syncSession', {
        'origin': origin,
        'token': token,
        'start': start,
      });
      return PushStatus.fromMap(raw);
    } on MissingPluginException {
      return _unsupported;
    }
  }

  /// 退出登录/会话失效：清掉原生侧凭证并停止服务与闹钟。
  Future<PushStatus> clearSession() => _invokeStatus('clearSession');

  /// 冷启动时消费原生层暂存的「点通知打开应用」意图。
  Future<bool> consumeOpenRequest() async {
    if (!_isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('consumeOpenRequest') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 应用已在运行时点击通知，原生层主动回调。
  void setOpenHandler(VoidCallback handler) {
    if (!_isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openNotifications') handler();
    });
  }

  Future<PushStatus> _invokeStatus(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    if (!_isSupported) return _unsupported;
    try {
      final raw = await _channel.invokeMethod<Object?>(method, arguments);
      return PushStatus.fromMap(raw);
    } on MissingPluginException {
      return _unsupported;
    } on PlatformException {
      return _unsupported;
    }
  }
}
