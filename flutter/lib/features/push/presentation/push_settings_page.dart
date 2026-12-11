import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/pandora_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../application/push_controller.dart';
import '../data/push_gateway.dart';
import 'push_providers.dart';

/// 手机推送设置：连接状态、系统通知权限与启停控制。
class PushSettingsPage extends ConsumerStatefulWidget {
  const PushSettingsPage({super.key});

  @override
  ConsumerState<PushSettingsPage> createState() => _PushSettingsPageState();
}

class _PushSettingsPageState extends ConsumerState<PushSettingsPage> {
  Timer? _poll;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(pushControllerProvider);
    unawaited(controller.refreshStatus());
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_busy && mounted) {
        unawaited(ref.read(pushControllerProvider).refreshStatus());
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _perform(
    Future<PushStatus> Function(PushController controller) action,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(ref.read(pushControllerProvider));
    } catch (_) {
      _notice('操作未完成，请稍后重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestPermission() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final status = await ref
          .read(pushControllerProvider)
          .requestNotificationPermission();
      _notice(
        status.allowed ? '已开启系统通知，新消息会推送到通知栏。' : '未开启通知权限，新消息只会在应用内显示。',
      );
    } catch (_) {
      _notice('无法打开系统通知权限，请到系统设置中授权。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(pushStatusProvider);
    final controller = ref.watch(pushControllerProvider);
    final status = async.asData?.value ?? controller.lastStatus;
    return Scaffold(
      appBar: AppBar(title: const Text('手机推送')),
      body: SafeArea(
        child: status == null
            ? const LoadingView(label: '正在读取推送状态')
            : !status.supported
                ? const EmptyView(
                    message: '当前平台暂不支持后台推送',
                    icon: Icons.notifications_off_outlined,
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [_statusCard(status)],
                  ),
      ),
    );
  }

  Widget _statusCard(PushStatus status) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active_outlined),
                const SizedBox(width: 8),
                Text('手机推送', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                if (status.running)
                  const _StateTag(label: '运行中')
                else
                  const _StateTag(label: '未运行', muted: true),
              ],
            ),
            const SizedBox(height: 12),
            Text(_message(status), style: Theme.of(context).textTheme.bodyMedium),
            if (status.allowed && status.error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                status.error,
                style: const TextStyle(color: PandoraColors.overdue),
              ),
            ],
            const SizedBox(height: 16),
            if (!status.allowed)
              FilledButton.icon(
                onPressed: _busy ? null : _requestPermission,
                icon: const Icon(Icons.notifications_outlined),
                label: const Text('开启系统通知权限'),
              )
            else if (!status.running)
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _perform((controller) => controller.start()),
                icon: const Icon(Icons.play_arrow_outlined),
                label: const Text('开启手机推送'),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _perform((controller) => controller.restart()),
                    icon: const Icon(Icons.refresh),
                    label: const Text('重启推送'),
                  ),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _perform((controller) => controller.stop()),
                    icon: const Icon(Icons.pause_circle_outline),
                    label: const Text('暂停推送'),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            const Text(
              '若息屏后偶尔收不到：请在系统设置中允许潘多拉「自启动」与「后台运行」，'
              '并把电池策略设为不受限制。',
              style: TextStyle(color: PandoraColors.muted, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  String _message(PushStatus status) {
    if (!status.allowed) {
      return '系统通知权限未开启，新通知只会在应用内显示。';
    }
    if (status.running) {
      return '推送${status.state}，新通知会像微信一样推到手机通知栏。';
    }
    return '推送未运行。${status.error.isEmpty ? '' : ' ${status.error}'}';
  }
}

class _StateTag extends StatelessWidget {
  const _StateTag({required this.label, this.muted = false});

  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: muted ? PandoraColors.line : PandoraColors.mint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: muted ? PandoraColors.muted : PandoraColors.completed,
          fontSize: 12,
        ),
      ),
    );
  }
}
