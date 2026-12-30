import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:jingernote/pages/scanner_error_view.dart';
import 'package:jingernote/pages/sync_page.dart';

/// 回归测试：扫码失败时展示可读错误（不再是一个看不懂的感叹号），
/// 并能引导用户去系统设置开启相机权限。
void main() {
  group('shouldOfferCameraSettings 是否提供「去设置」入口', () {
    test('permissionDenied 提供入口', () {
      expect(
        shouldOfferCameraSettings(MobileScannerErrorCode.permissionDenied),
        isTrue,
      );
    });

    // 回归：5.1.1 把「无相机权限」包成 genericError，若这里返回 false，
    // 缺权限的用户会拿不到任何补救入口、彻底卡死。
    test('genericError 提供入口（5.1.1 把缺权限也报成 genericError）', () {
      expect(
        shouldOfferCameraSettings(MobileScannerErrorCode.genericError),
        isTrue,
      );
    });

    test('设备不支持时不提供入口（去设置无意义）', () {
      expect(
        shouldOfferCameraSettings(MobileScannerErrorCode.unsupported),
        isFalse,
      );
    });

    test('控制器状态异常时不提供入口', () {
      expect(
        shouldOfferCameraSettings(
            MobileScannerErrorCode.controllerUninitialized),
        isFalse,
      );
      expect(
        shouldOfferCameraSettings(MobileScannerErrorCode.controllerDisposed),
        isFalse,
      );
    });
  });

  group('cameraErrorText 错误码映射', () {
    test('permissionDenied 提示权限被拒', () {
      final text = cameraErrorText(MobileScannerErrorCode.permissionDenied);
      expect(text, contains('相机权限被拒绝'));
      expect(text, contains('去设置'));
    });

    test('unsupported 提示设备不支持相机', () {
      final text = cameraErrorText(MobileScannerErrorCode.unsupported);
      expect(text, contains('不支持相机'));
    });

    test('controllerUninitialized 提示组件状态异常', () {
      final text =
          cameraErrorText(MobileScannerErrorCode.controllerUninitialized);
      expect(text, contains('状态异常'));
    });

    test('genericError 无详情时给出通用提示', () {
      final text = cameraErrorText(MobileScannerErrorCode.genericError);
      expect(text, contains('相机启动失败'));
    });

    test('genericError 携带详情时展示原始错误信息', () {
      final text = cameraErrorText(
        MobileScannerErrorCode.genericError,
        message: 'CameraX 初始化超时',
      );
      expect(text, contains('CameraX 初始化超时'));
    });
  });

  group('ScannerErrorView 界面', () {
    testWidgets('展示标题、错误说明与操作按钮', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.permissionDenied,
            onOpenSettings: () {},
          ),
        ),
      ));

      expect(find.text('无法启动相机'), findsOneWidget);
      expect(find.textContaining('相机权限被拒绝'), findsOneWidget);
      expect(find.text('返回'), findsOneWidget);
      expect(find.text('去设置'), findsOneWidget);
    });

    testWidgets('传入 diagnostics 时展示可复制的卡点日志', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            message: '相机启动超时',
            diagnostics: '— 原生相机链路 —\n[1234ms] MARKER_卡在CameraX初始化',
            onRetry: () {},
          ),
        ),
      ));

      expect(find.text('无法启动相机'), findsOneWidget);
      expect(find.textContaining('MARKER_卡在CameraX初始化'), findsOneWidget);
    });

    testWidgets('未传 diagnostics 时不渲染日志块', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            message: '相机启动超时',
            onRetry: () {},
          ),
        ),
      ));

      expect(find.textContaining('原生相机链路'), findsNothing);
    });

    testWidgets('点击「返回」触发 onBack 回调', (tester) async {
      var backed = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            onBack: () => backed = true,
          ),
        ),
      ));

      await tester.tap(find.text('返回'));
      expect(backed, isTrue);
    });

    testWidgets('点击「去设置」触发 onOpenSettings 回调', (tester) async {
      var opened = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.permissionDenied,
            onOpenSettings: () => opened = true,
          ),
        ),
      ));

      await tester.tap(find.text('去设置'));
      expect(opened, isTrue);
    });
  });

  group('SyncPage 相机权限流程', () {
    const fakeScannerText = 'FAKE_SCANNER';
    const permissionChannel =
        MethodChannel('flutter.baseflow.com/permissions/methods');

    /// [statusValue]：permission_handler 的 int 状态值
    /// （granted=1，denied=0，permanentlyDenied=4）。
    void mockCameraPermission(int statusValue) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'requestPermissions') {
          return {Permission.camera.value: statusValue};
        }
        return null;
      });
    }

    Widget buildHome() => MaterialApp(
          home: SyncPage(
            scannerBuilder: () =>
                const Center(child: Text(fakeScannerText)),
          ),
        );

    testWidgets('相机权限已授予时，点「扫描二维码」进入扫码界面', (tester) async {
      mockCameraPermission(1); // granted
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null));

      await tester.pumpWidget(buildHome());

      await tester.tap(find.text('扫描二维码'));
      await tester.pumpAndSettle();

      expect(find.text(fakeScannerText), findsOneWidget);
      expect(find.widgetWithText(AppBar, '扫描二维码'), findsOneWidget);
    });

    testWidgets('普通 denied（可能是 ROM 误报）不阻断，仍进入扫码界面',
        (tester) async {
      mockCameraPermission(0); // denied
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null));

      await tester.pumpWidget(buildHome());

      await tester.tap(find.text('扫描二维码'));
      await tester.pumpAndSettle();

      // 系统已授权却被误报为 denied 时，必须放行，否则用户永远打不开相机。
      expect(find.text(fakeScannerText), findsOneWidget);
      expect(find.text('需要相机权限'), findsNothing);
    });

    testWidgets('永久拒绝时才拦截，并引导去设置（含「仍要打开」逃生通道）',
        (tester) async {
      mockCameraPermission(4); // permanentlyDenied
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger
          .setMockMethodCallHandler(permissionChannel, null));

      await tester.pumpWidget(buildHome());

      await tester.tap(find.text('扫描二维码'));
      await tester.pumpAndSettle();

      expect(find.text('需要相机权限'), findsOneWidget);
      expect(find.text('去设置'), findsOneWidget);
      expect(find.text('仍要打开'), findsOneWidget);
      // 未直接强行进入扫码界面。
      expect(find.text(fakeScannerText), findsNothing);
    });
  });

  group('ScannerErrorView 重试入口', () {
    testWidgets('传入 onRetry 时展示「重试」按钮且可触发', (tester) async {
      var retried = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            message: '相机启动超时（等待 12 秒无响应）',
            onRetry: () => retried++,
          ),
        ),
      ));

      expect(find.textContaining('相机启动超时'), findsOneWidget);
      final retryButton = find.ancestor(
        of: find.text('重试'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      );
      expect(retryButton, findsOneWidget);

      await tester.tap(retryButton);
      expect(retried, 1);
    });

    // 回归：genericError 同样可能是缺权限，调用方（SyncPage）传入
    // onOpenSettings 后必须能显示「去设置」，否则用户无从补救。
    testWidgets('genericError 且传入 onOpenSettings 时展示「去设置」',
        (tester) async {
      var opened = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            message: '相机启动失败',
            onRetry: () {},
            onOpenSettings: () => opened = true,
          ),
        ),
      ));

      expect(find.text('去设置'), findsOneWidget);
      await tester.tap(find.text('去设置'));
      expect(opened, isTrue);
    });

    testWidgets('未传 onRetry / onOpenSettings 时不展示「重试」与「去设置」',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.permissionDenied,
          ),
        ),
      ));

      expect(find.text('重试'), findsNothing);
      expect(find.text('去设置'), findsNothing);
    });

    testWidgets('非权限错误（genericError）不显示「去设置」，避免误导',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ScannerErrorView(
            errorCode: MobileScannerErrorCode.genericError,
            message: '相机启动超时（等待 12 秒无响应）',
            onRetry: () {},
          ),
        ),
      ));

      expect(find.text('重试'), findsOneWidget);
      expect(find.text('去设置'), findsNothing);
    });
  });
}
