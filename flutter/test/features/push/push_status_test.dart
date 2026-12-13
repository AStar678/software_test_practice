import 'package:flutter_test/flutter_test.dart';
import 'package:pandora_employee/features/push/application/push_controller.dart';
import 'package:pandora_employee/features/push/data/push_gateway.dart';

void main() {
  group('PushStatus', () {
    test('读取原生状态字段', () {
      final status = PushStatus.fromMap({
        'supported': true,
        'running': true,
        'state': '已连接',
        'error': '',
        'allowed': true,
      });
      expect(status.supported, isTrue);
      expect(status.running, isTrue);
      expect(status.state, '已连接');
      expect(status.error, isEmpty);
      expect(status.allowed, isTrue);
    });

    test('缺少字段按未运行处理，不伪装成可用', () {
      final status = PushStatus.fromMap(const <String, Object?>{});
      expect(status.supported, isFalse);
      expect(status.running, isFalse);
      expect(status.allowed, isFalse);
    });

    test('非 map 返回值视为不支持', () {
      expect(PushStatus.fromMap(null).supported, isFalse);
      expect(PushStatus.fromMap('已连接').supported, isFalse);
    });
  });

  group('PushController.originOf', () {
    test('保留端口并去掉 /api/v1 路径', () {
      expect(
        PushController.originOf('https://8.141.96.122:6644/api/v1'),
        'https://8.141.96.122:6644',
      );
    });

    test('无端口时只保留 scheme 与主机', () {
      expect(
        PushController.originOf('https://pandora.example/api/v1'),
        'https://pandora.example',
      );
    });

    test('非法地址返回 null', () {
      expect(PushController.originOf(''), isNull);
      expect(PushController.originOf('/api/v1'), isNull);
    });
  });
}
