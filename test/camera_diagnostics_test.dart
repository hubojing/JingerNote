import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jingernote/services/camera_diagnostics.dart';

/// 回归测试：相机启动诊断收集器。
///
/// 背景：mobile_scanner 5.1.1 在 Android 16 / HyperOS 上会静默挂起
/// （既不回调成功也不回调错误）。fork 版插件在原生链路埋点，Dart 侧
/// 通过 `diagnostics` 方法取回并展示，用户长按复制即可回传真实卡点。
void main() {
  // 这些用例是普通 test()，不会自动初始化 binding；而下面的 mock channel
  // 需要通过 TestDefaultBinaryMessengerBinding.instance 访问，所以显式初始化。
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');

  setUp(() {
    CameraDiagnostics.reset();
    CameraDiagnostics.nativeLogLoaderOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  tearDown(() {
    CameraDiagnostics.reset();
    CameraDiagnostics.nativeLogLoaderOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('CameraDiagnostics 本地节点', () {
    test('note 记录节点并可读回', () {
      CameraDiagnostics.note('进入扫码页');
      CameraDiagnostics.note('权限判定：可打开相机');

      expect(CameraDiagnostics.notes, hasLength(2));
      expect(CameraDiagnostics.notes.first, contains('进入扫码页'));
    });

    test('reset 清空节点', () {
      CameraDiagnostics.note('a');
      CameraDiagnostics.reset();

      expect(CameraDiagnostics.notes, isEmpty);
    });
  });

  group('CameraDiagnostics 读取原生日志', () {
    test('正常返回原生埋点列表', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'diagnostics') {
          return <String>[
            '[100ms] 原生 start() 已进入',
            '[120ms] ProcessCameraProvider.getInstance() 已返回（future 已创建）',
          ];
        }
        return null;
      });

      final log = await CameraDiagnostics.nativeLog();

      expect(log, hasLength(2));
      expect(log.last, contains('future 已创建'));
    });

    test('原生返回 null 时降级为空列表，不抛异常', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);

      expect(await CameraDiagnostics.nativeLog(), isEmpty);
    });

    test('原生调用抛异常时降级为一行说明，不把主流程带崩', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'NO_PLUGIN');
      });

      final log = await CameraDiagnostics.nativeLog();

      expect(log, hasLength(1));
      expect(log.single, contains('无法读取原生诊断信息'));
    });
  });

  group('CameraDiagnostics 汇总报告', () {
    test('原生与 App 侧节点都会出现在报告里', () async {
      CameraDiagnostics.nativeLogLoaderOverride = () async =>
          <String>['[100ms] 原生 start() 已进入'];
      CameraDiagnostics.note('controller 状态：initialized=false running=false');

      final report = await CameraDiagnostics.report();

      expect(report, contains('— 原生相机链路 —'));
      expect(report, contains('原生 start() 已进入'));
      expect(report, contains('— App 侧 —'));
      expect(report, contains('controller 状态'));
    });

    test('两边都为空时报告为空串', () async {
      CameraDiagnostics.nativeLogLoaderOverride = () async => <String>[];

      expect(await CameraDiagnostics.report(), isEmpty);
    });
  });
}
