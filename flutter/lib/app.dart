import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/pandora_theme.dart';
import 'features/push/presentation/push_providers.dart';

class PandoraApp extends ConsumerStatefulWidget {
  const PandoraApp({super.key});

  @override
  ConsumerState<PandoraApp> createState() => _PandoraAppState();
}

class _PandoraAppState extends ConsumerState<PandoraApp> with WidgetsBindingObserver {
  StreamSubscription<void>? _pushOpenSubscription;
  bool _pendingPushOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final push = ref.read(pushControllerProvider);
    _pushOpenSubscription = push.openRequests.listen((_) => _openNotifications());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(push.consumeStartupOpen());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushOpenSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 前台恢复重验会话；不重放未决写请求，不展示旧敏感正文。
      ref.read(sessionManagerProvider).revalidateOnResume();
    }
  }

  /// 点击系统推送通知：已登录直接进通知中心，未登录则等登录完成后再进。
  void _openNotifications() {
    if (!ref.read(sessionManagerProvider).state.isAuthenticated) {
      _pendingPushOpen = true;
      return;
    }
    final router = ref.read(appRouterProvider);
    // 通知回调可能发生在首帧/构建期间，导航推迟到帧末，避免路由尚未挂载。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) router.go(AppRoutes.notifications);
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    ref.listen(sessionStateProvider, (previous, next) {
      final state = next.asData?.value;
      if (state == null || !state.isAuthenticated) return;
      if (_pendingPushOpen) {
        _pendingPushOpen = false;
        _openNotifications();
      }
      final wasAuthenticated = previous?.asData?.value.isAuthenticated ?? false;
      if (!wasAuthenticated) {
        // 登录后自动申请一次系统通知权限；拒绝后由设置页提供手动入口。
        unawaited(
          ref.read(pushControllerProvider).ensureNotificationPermission(),
        );
      }
    });
    return MaterialApp.router(
      title: '潘多拉',
      debugShowCheckedModeBanner: false,
      theme: PandoraTheme.build(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (context, child) {
        // 字体放大时不裁切文本：由各页面滚动承接。
        return MediaQuery.withClampedTextScaling(
          minScaleFactor: 0.8,
          maxScaleFactor: 2.0,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}

/// 受限会话下不允许任何业务预取：路由与网络层都已按会话阶段拦截。
bool get isSessionRestricted => false;
