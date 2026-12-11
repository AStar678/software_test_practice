import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../application/push_controller.dart';
import '../data/push_gateway.dart';

final pushGatewayProvider = Provider<PushGateway>((ref) => PushGateway());

/// 应用级控制器：会话变化时同步/清理原生推送会话，并转发通知点击。
final pushControllerProvider = Provider<PushController>((ref) {
  final controller = PushController(
    gateway: ref.watch(pushGatewayProvider),
    session: ref.watch(sessionManagerProvider),
    apiBaseUrl: ref.watch(appConfigProvider).apiBaseUrl,
  );
  controller.initialize();
  ref.onDispose(controller.dispose);
  return controller;
});

final pushStatusProvider = StreamProvider<PushStatus>((ref) {
  return ref.watch(pushControllerProvider).statuses;
});
