import 'dart:async';

import '../../../core/session/session_manager.dart';
import '../data/push_gateway.dart';

/// 把 Flutter 会话与原生推送服务绑在一起。
///
/// 登录/刷新后同步同一 Bearer token，退出或会话失效时清理；推送连接本身完全在原生层，
/// 应用退到后台、Flutter 引擎被回收都不影响接收。通知点击通过 [openRequests] 交给路由层。
class PushController {
  PushController({
    required PushGateway gateway,
    required SessionManager session,
    required String apiBaseUrl,
  })  // 命名参数不能直接写成私有字段的 initializing formal。
      // ignore: prefer_initializing_formals
      : _gateway = gateway,
        // ignore: prefer_initializing_formals
        _session = session,
        _origin = PushController.originOf(apiBaseUrl);

  final PushGateway _gateway;
  final SessionManager _session;
  final String? _origin;

  final StreamController<PushStatus> _statuses =
      StreamController<PushStatus>.broadcast();
  final StreamController<void> _openRequests = StreamController<void>.broadcast();

  StreamSubscription<SessionState>? _sessionSubscription;
  PushStatus? _lastStatus;
  String? _token;
  String? _syncedOrigin;
  bool _synced = false;
  bool _paused = false;
  bool _permissionRequested = false;
  bool _initialized = false;
  bool _disposed = false;

  /// 先给订阅者当前状态，再持续推送原生层的最新状态。
  Stream<PushStatus> get statuses async* {
    final status = _lastStatus;
    if (status != null) yield status;
    yield* _statuses.stream;
  }

  /// 用户点击系统推送通知，要求打开通知中心。
  Stream<void> get openRequests => _openRequests.stream;

  PushStatus? get lastStatus => _lastStatus;

  /// 接口根地址对应的 origin；原生 SSE 客户端只接受 scheme://authority。
  static String? originOf(String apiBaseUrl) {
    final uri = Uri.tryParse(apiBaseUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return '${uri.scheme}://${uri.authority}';
  }

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    _gateway.setOpenHandler(() {
      if (!_disposed) _openRequests.add(null);
    });
    _sessionSubscription = _session.events.listen(_applySession);
    _applySession(_session.state);
  }

  /// 冷启动时原生层可能已经暂存了通知点击意图。
  Future<void> consumeStartupOpen() async {
    final pending = await _gateway.consumeOpenRequest();
    if (pending && !_disposed) _openRequests.add(null);
  }

  Future<PushStatus> refreshStatus() async {
    final status = await _gateway.status();
    _publish(status);
    return status;
  }

  /// 登录后自动申请一次系统通知权限；服务端帧在授权前不会被去重，重连会补到通知栏。
  Future<PushStatus> ensureNotificationPermission() async {
    final status = await refreshStatus();
    if (!status.supported || status.allowed || _permissionRequested) {
      return status;
    }
    _permissionRequested = true;
    await _gateway.requestNotificationPermission();
    return refreshStatus();
  }

  Future<PushStatus> start() async {
    _paused = false;
    final status = await _gateway.start();
    _publish(status);
    return status;
  }

  Future<PushStatus> stop() async {
    _paused = true;
    final status = await _gateway.stop();
    _publish(status);
    return status;
  }

  Future<PushStatus> restart() async {
    _paused = false;
    final status = await _gateway.restart();
    _publish(status);
    return status;
  }

  Future<PushStatus> requestNotificationPermission() async {
    await _gateway.requestNotificationPermission();
    return refreshStatus();
  }

  void _applySession(SessionState state) {
    if (state.canUseBusinessApis) {
      final token = _session.sessionToken;
      final origin = _origin;
      if (token == null || origin == null) return;
      if (_synced && token == _token && origin == _syncedOrigin) return;
      _token = token;
      _syncedOrigin = origin;
      _synced = true;
      unawaited(_sync(origin, token));
      return;
    }
    // 启动校验、离线核验期间保留当前连接；真正退出或失效才清理。
    final ended = state.phase == SessionPhase.unauthenticated ||
        state.phase == SessionPhase.expired ||
        state.phase == SessionPhase.restricted;
    if (!ended) return;
    final hadSynced = _synced;
    _synced = false;
    _token = null;
    _syncedOrigin = null;
    _paused = false;
    // 无会话时也清理一次：应用数据被清空/上次退出中断后，原生存储可能还留着旧 token。
    if (hadSynced || _lastStatus == null || _lastStatus?.running == true) {
      unawaited(_clear());
    }
  }

  Future<void> _sync(String origin, String token) async {
    try {
      final status = await _gateway.syncSession(
        origin: origin,
        token: token,
        start: !_paused,
      );
      _publish(status);
    } catch (_) {
      // 原生侧暂不可用：标记未同步，下一次会话事件（如前台恢复）再重试。
      _synced = false;
    }
  }

  Future<void> _clear() async {
    try {
      final status = await _gateway.clearSession();
      _publish(status);
    } catch (_) {
      // 本地清理失败不能阻断退出登录；下次启动会按无会话处理。
    }
  }

  void _publish(PushStatus status) {
    _lastStatus = status;
    if (!_disposed && !_statuses.isClosed) _statuses.add(status);
  }

  void dispose() {
    _disposed = true;
    _sessionSubscription?.cancel();
    _sessionSubscription = null;
    _statuses.close();
    _openRequests.close();
  }
}
