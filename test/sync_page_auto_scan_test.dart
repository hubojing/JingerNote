import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';

import 'package:jingernote/pages/sync_page.dart';
import 'package:jingernote/pages/sync_center_page.dart';
import 'package:jingernote/services/camera_diagnostics.dart';
import 'package:jingernote/services/sync_client.dart';

/// 回归测试：
/// 1. 同步中心「扫码连接电脑」直达扫码界面（而不是先进功能堆砌页）；
/// 2. **相机权限必须在构造 MobileScanner 之前确认**，且**只有永久拒绝才拦截**——
///    permission_handler 在部分 ROM 上会把已授权误报为未授权，若一律硬拦就会出现
///    「系统里明明开了相机权限，App 却一直弹需要相机权限」；
/// 3. 手机端「一键同步」必须在当前页直接同步，不跳转到功能列表页。
void main() {
  const fakeScannerText = 'FAKE_SCANNER';
  const methodChannel =
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
  const eventChannel =
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
  const permChannel =
      MethodChannel('flutter.baseflow.com/permissions/methods');

  /// Mock mobile_scanner 的原生通道，让 MobileScanner 在测试环境中可正常构建。
  void mockScannerChannels() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
      switch (call.method) {
        case 'state':
          return 1; // authorized，跳过权限请求
        case 'start':
          return {
            'textureId': 1,
            'numberOfCameras': 1,
            'currentTorchState': -1,
            'size': {'width': 640.0, 'height': 480.0},
          };
        default:
          return null;
      }
    });
    // EventChannel 的 listen/cancel 也必须 mock，否则 MissingPluginException
    // 会以未处理 stream error 的形式炸掉测试。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventChannel, (call) async => null);
  }

  void clearScannerChannels() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(eventChannel, null);
  }

  /// Mock permission_handler：控制相机权限结果（granted=1 / denied=0）。
  void mockPermissionChannel({bool granted = true}) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permChannel, (call) async {
      switch (call.method) {
        case 'requestPermissions':
          final perms = (call.arguments as List).cast<int>();
          return {for (final p in perms) p: granted ? 1 : 0};
        case 'checkPermissionStatus':
          return granted ? 1 : 0;
        default:
          return null;
      }
    });
  }

  void clearPermissionChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(permChannel, null);
  }

  group('SyncPage 相机权限判定', () {
    testWidgets('已授权时进入页面直接显示扫码界面', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async => PermissionStatus.granted,
        ),
      ));
      await tester.pump();

      expect(find.widgetWithText(AppBar, '扫描二维码'), findsOneWidget);
      expect(find.text(fakeScannerText), findsOneWidget);
      expect(find.text('双向同步'), findsNothing);
    });

    testWidgets('普通 denied（可能是 ROM 误报）仍放行，不阻断相机', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async => PermissionStatus.denied,
        ),
      ));
      await tester.pump();

      // 关键回归：非永久拒绝一律放行，交扫码插件自行申请，
      // 否则「系统已授权却被误报」的用户会永远打不开相机。
      expect(find.text(fakeScannerText), findsOneWidget);
      expect(find.text('需要相机权限'), findsNothing);
    });

    testWidgets('永久拒绝才拦截并引导去设置', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async =>
              PermissionStatus.permanentlyDenied,
        ),
      ));
      await tester.pump();

      expect(find.text(fakeScannerText), findsNothing);
      expect(find.text('需要相机权限'), findsOneWidget);
      // 提供「仍要打开」逃生通道，防止误判把用户彻底堵死。
      expect(find.text('仍要打开'), findsOneWidget);
    });

    testWidgets('引导框点「仍要打开」可强制进入扫码', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async =>
              PermissionStatus.permanentlyDenied,
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();

      expect(find.text(fakeScannerText), findsOneWidget);
    });

    testWidgets('默认（autoOpenScanner=false）仍进入数据同步主页', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async => PermissionStatus.granted,
        ),
      ));

      expect(find.widgetWithText(AppBar, '数据同步'), findsOneWidget);
      expect(find.text('双向同步'), findsOneWidget);
    });

    testWidgets('扫码页提供「取消」出口，可退回功能列表', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          scannerBuilder: () => const Center(child: Text(fakeScannerText)),
          cameraPermissionRequester: () async => PermissionStatus.granted,
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('取消'));
      await tester.pump();

      expect(find.widgetWithText(AppBar, '数据同步'), findsOneWidget);
      expect(find.text('自动同步'), findsOneWidget);
    });

    testWidgets('扫码成功后回到主页并填入电脑地址', (tester) async {
      mockScannerChannels();
      addTearDown(clearScannerChannels);

      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          cameraPermissionRequester: () async => PermissionStatus.granted,
        ),
      ));
      await tester.pump();

      expect(find.byType(MobileScanner), findsOneWidget);

      final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
      scanner.onDetect!(const BarcodeCapture(barcodes: [
        Barcode(rawValue: 'http://192.168.1.10:8080'),
      ]));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, '数据同步'), findsOneWidget);
      expect(find.text('http://192.168.1.10:8080'), findsOneWidget);
    });

    testWidgets('打开扫码后 MobileScanner 挂载了显式 controller（回归：复用带 controller 的扫码区）',
        (tester) async {
      mockScannerChannels();
      addTearDown(clearScannerChannels);

      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          cameraPermissionRequester: () async => PermissionStatus.granted,
        ),
      ));
      // 第一次 pump：initState 的 postFrame 触发 _openScanner，置 _showScanner；
      // 后续 pump：MobileScanner 用显式 controller 自动启动相机。
      await tester.pump();
      await tester.pump();
      await tester.pump();

      final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
      // 关键回归：之前 _showScanner 分支内联了无 controller 的 MobileScanner，
      // 导致显式创建的 _scannerController 没挂上去、相机启动/超时/重试逻辑全成死代码。
      // 修复后必须挂载 controller，相机启动逻辑才会真正生效。
      expect(scanner.controller, isNotNull);
    });

    testWidgets('相机启动挂起时超时兜底显示重试，不再无限转圈', (tester) async {
      // 错误视图内容较高，默认 800x600 测试视口会让「重试」落到屏幕外，
      // tap 打空后误判成状态机没重置——放大视口再验证真实交互。
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // 自定义 mock：state 授权，但 start 永远不返回——模拟小米 HyperOS /
      // Android 16 上相机初始化挂起（既不就绪也不报错）的真实场景。
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'state':
            return 1; // authorized
          case 'start':
            // 用 Completer 让 start 永远不完成（模拟相机初始化挂起），
            // 但不创建 timer——否则 FakeAsync 会在测试结束时报 pending timer 断言失败。
            return Completer<dynamic>().future;
          default:
            return null;
        }
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(eventChannel, (call) async => null);
      addTearDown(clearScannerChannels);

      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          cameraPermissionRequester: () async => PermissionStatus.granted,
          // 缩短超时以便测试在毫秒级验证，而非真的等 12 秒。
          cameraStartTimeout: const Duration(milliseconds: 100),
        ),
      ));
      await tester.pump();
      await tester.pump();

      // 先进入「正在启动相机…」加载态。
      expect(find.text('正在启动相机…'), findsOneWidget);

      // 第一次超时：先自动自救重试，而不是立刻把错误抛给用户
      // （原生 CameraX 初始化卡住常第二次就能起来）。
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('正在启动相机…（正在重试 1/2）'), findsOneWidget);
      expect(find.text('重试'), findsNothing);

      // 自动重试次数用尽后才切到错误视图，给出「重试」入口。
      // 关键回归：曾因加载态只依赖 controller 回调关闭，挂起时永远转圈。
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump();
      expect(find.textContaining('正在启动相机…'), findsNothing);
      expect(find.text('重试'), findsOneWidget);

      // 点「重试」应重置回加载态，错误视图消失（验证重试能重新拉起相机），
      // 且自动重试计数被重置（不再带「正在重试 N/2」后缀）。
      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(find.text('正在启动相机…'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('相机静默挂起超时后，错误页展示诊断日志（定位卡在哪一步）',
        (tester) async {
      // 回归：本次真机问题的核心是「不报错也不成功」，只给一句笼统提示
      // 无法定位。fork 版插件在原生链路埋点，这里验证诊断能显示到界面上。
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'state':
            return 1; // authorized
          case 'start':
            return Completer<dynamic>().future; // 永不返回：模拟挂起
          case 'diagnostics':
            return <String>['[1234ms] MARKER_卡在CameraX初始化'];
          default:
            return null;
        }
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(eventChannel, (call) async => null);
      addTearDown(clearScannerChannels);
      addTearDown(CameraDiagnostics.reset);

      await tester.pumpWidget(MaterialApp(
        home: SyncPage(
          autoOpenScanner: true,
          cameraPermissionRequester: () async => PermissionStatus.granted,
          cameraStartTimeout: const Duration(milliseconds: 100),
        ),
      ));
      await tester.pump();
      await tester.pump();

      // 走完自动重试，落到错误视图。
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pump();

      expect(find.text('重试'), findsOneWidget);
      // 原生埋点必须显示出来，用户长按即可复制回传真实卡点。
      expect(find.textContaining('MARKER_卡在CameraX初始化'), findsOneWidget);
    });
  });

  group('SyncCenterPage 手机端入口', () {
    setUp(() {
      mockScannerChannels();
      mockPermissionChannel();
    });
    tearDown(() {
      clearScannerChannels();
      clearPermissionChannel();
    });

    testWidgets('点「一键同步」原地完成同步，不跳到功能列表页', (tester) async {
      const resultMsg = '同步完成：上传 1 条，下载 2 条';
      await tester.pumpWidget(MaterialApp(
        home: SyncCenterPage(
          autoSyncRunner: (onStatus) async {
            onStatus('正在合并电脑日记…');
            return const SyncResult(success: true, message: resultMsg);
          },
        ),
      ));

      expect(find.text('一键同步'), findsOneWidget);
      await tester.tap(find.text('一键同步'));
      await tester.pump();

      // 仍停留在同步中心（没有跳到「数据同步」功能堆砌页）。
      expect(find.widgetWithText(AppBar, '同步'), findsOneWidget);
      expect(find.widgetWithText(AppBar, '数据同步'), findsNothing);
      // 结果就地展示。
      expect(find.text(resultMsg), findsOneWidget);
    });

    testWidgets('点「扫码连接电脑」直达扫码界面', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SyncCenterPage()));

      await tester.tap(find.text('扫码连接电脑'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppBar, '扫描二维码'), findsOneWidget);
      expect(find.text('双向同步'), findsNothing);
    });
  });
}
