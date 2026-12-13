import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/core/company/workspace_clock.dart';
import 'package:pandora_employee/core/session/credential_store.dart';
import 'package:pandora_employee/core/session/session_manager.dart';
import 'package:pandora_employee/features/auth/data/auth_api.dart';
import 'package:pandora_employee/features/auth/data/auth_gateway.dart';
import 'package:pandora_employee/features/auth/domain/employee_user.dart';
import 'package:pandora_employee/features/push/application/push_controller.dart';
import 'package:pandora_employee/features/push/data/push_gateway.dart';

final _user = EmployeeUser(
  id: 'u1',
  displayName: '亚里士多德',
  role: 'employee',
  phone: '13800000004',
  organizationTimeZone: 'Asia/Shanghai',
);

class _Auth implements AuthGateway {
  _Auth(this.now);

  final DateTime Function() now;
  int _issued = 0;
  Duration expiresIn = const Duration(hours: 1);

  LoginResult _result() {
    _issued++;
    return LoginResult(
      token: 'token-$_issued',
      expiresAt: now().add(expiresIn),
      user: _user,
      passwordChangeRequired: false,
    );
  }

  @override
  Future<LoginResult> login({
    required String phone,
    required String password,
  }) async => _result();

  @override
  Future<LoginResult> refresh(String token) async => _result();

  @override
  Future<EmployeeUser> session(String token) async => _user;

  @override
  Future<void> logout(String token) async {}

  @override
  Future<void> changePassword({
    required String token,
    required String currentPassword,
    required String newPassword,
  }) async {}
}

class _FakePushGateway extends PushGateway {
  bool running = false;
  bool allowed = true;
  bool cleared = false;
  String? syncedOrigin;
  String? syncedToken;
  bool? syncedStart;
  final List<String> calls = <String>[];

  PushStatus _snapshot() => PushStatus(
        supported: true,
        running: running,
        state: running ? '已连接' : '已停止',
        error: '',
        allowed: allowed,
      );

  @override
  Future<PushStatus> status() async => _snapshot();

  @override
  Future<PushStatus> start() async {
    calls.add('start');
    running = true;
    return _snapshot();
  }

  @override
  Future<PushStatus> stop() async {
    calls.add('stop');
    running = false;
    return _snapshot();
  }

  @override
  Future<PushStatus> restart() async {
    calls.add('restart');
    running = true;
    return _snapshot();
  }

  @override
  Future<PushStatus> syncSession({
    required String origin,
    required String token,
    bool start = true,
  }) async {
    calls.add('sync');
    syncedOrigin = origin;
    syncedToken = token;
    syncedStart = start;
    if (start) running = true;
    return _snapshot();
  }

  @override
  Future<PushStatus> clearSession() async {
    calls.add('clear');
    cleared = true;
    running = false;
    return _snapshot();
  }

  @override
  Future<bool> requestNotificationPermission() async => allowed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DateTime now;
  late _Auth auth;
  late SessionManager session;
  late _FakePushGateway gateway;
  late PushController controller;

  Future<void> build({Duration expiresIn = const Duration(hours: 1)}) async {
    now = DateTime.utc(2026, 11, 10, 12);
    auth = _Auth(() => now)..expiresIn = expiresIn;
    session = SessionManager(
      api: auth,
      store: MemoryCredentialStore(),
      clock: WorkspaceClock(now: () => now),
      now: () => now,
    );
    await session.login(phone: '13800000004', password: 'Demo@123456');
    gateway = _FakePushGateway();
    controller = PushController(
      gateway: gateway,
      session: session,
      apiBaseUrl: 'https://test.local/api/v1',
    );
    controller.initialize();
    await pumpEventQueue();
  }

  test('登录后把同一会话同步给原生服务并启动', () async {
    await build();
    expect(gateway.syncedOrigin, 'https://test.local');
    expect(gateway.syncedToken, 'token-1');
    expect(gateway.syncedStart, isTrue);
    expect(gateway.running, isTrue);
    controller.dispose();
    session.dispose();
  });

  test('退出登录清理原生凭证并停止推送', () async {
    await build();
    await session.logout();
    await pumpEventQueue();
    expect(gateway.cleared, isTrue);
    expect(gateway.running, isFalse);
    controller.dispose();
    session.dispose();
  });

  test('暂停后 token 轮换只保存会话，不擅自恢复推送', () async {
    await build(expiresIn: const Duration(minutes: 1));
    await controller.stop();
    expect(gateway.running, isFalse);

    await session.authorize();
    await pumpEventQueue();

    expect(gateway.syncedToken, 'token-2');
    expect(gateway.syncedStart, isFalse);
    expect(gateway.running, isFalse);
    controller.dispose();
    session.dispose();
  });

  test('无会话启动时清理原生残留凭证', () async {
    final fixed = DateTime.utc(2026, 11, 10, 12);
    final manager = SessionManager(
      api: _Auth(() => fixed),
      store: MemoryCredentialStore(),
      clock: WorkspaceClock(now: () => fixed),
      now: () => fixed,
    );
    await manager.initialize();
    final fake = _FakePushGateway();
    final controllerUnderTest = PushController(
      gateway: fake,
      session: manager,
      apiBaseUrl: 'https://test.local/api/v1',
    );
    controllerUnderTest.initialize();
    await pumpEventQueue();
    expect(fake.cleared, isTrue);
    controllerUnderTest.dispose();
    manager.dispose();
  });

  test('同一 token 的重复核验不重置原生连接', () async {
    await build();
    final callsAfterLogin = gateway.calls.length;
    await session.revalidateOnResume();
    await pumpEventQueue();
    expect(gateway.calls.length, callsAfterLogin);
    controller.dispose();
    session.dispose();
  });
}
