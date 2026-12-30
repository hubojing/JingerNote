import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/camera_diagnostics.dart';
import '../services/sync_client.dart';
import 'scanner_error_view.dart';

/// 同步页面
/// 手机输入电脑地址或扫码，双向同步日记数据
class SyncPage extends StatefulWidget {
  const SyncPage({
    super.key,
    this.autoOpenScanner = false,
    this.scannerBuilder,
    this.cameraPermissionRequester,
    this.cameraStartTimeout = const Duration(seconds: 12),
  });

  /// 相机启动超时时长。超过此时间既无「就绪」也无「错误」回调，
  /// 视为相机在后台挂起，切到错误视图并给重试入口，避免无限转圈。
  /// 默认 12 秒；测试可传短值以加速验证。
  final Duration cameraStartTimeout;

  /// 进入页面时是否直接打开扫码界面。
  /// 同步中心的「去扫码」入口传 true，让用户点一次就对准电脑屏幕扫码，
  /// 而不是先看到功能列表页。
  final bool autoOpenScanner;

  /// 扫码界面构建器；测试时注入假实现，避免依赖相机插件。
  /// 为 null 时使用 [MobileScanner]。
  final Widget Function()? scannerBuilder;

  /// 相机权限申请器；测试注入以避开原生插件。
  /// 为 null 时使用 permission_handler 的 `Permission.camera.request()`。
  final Future<PermissionStatus> Function()? cameraPermissionRequester;

  @override
  State<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends State<SyncPage> with WidgetsBindingObserver {
  final TextEditingController _urlController = TextEditingController();
  bool _isLoading = false;
  String? _status;
  bool _statusSuccess = false;
  bool _showScanner = false;

  /// 是否正在申请相机权限（展示「正在准备相机…」，避免出现空白页）。
  bool _preparingCamera = false;

  /// 扫码控制器。显式持有（而非让 MobileScanner 隐式创建）原因：
  /// 1. 自行管理生命周期——从后台回前台、出错重试时都要能重拉相机；
  /// 2. 通过 addListener 监听相机状态，驱动「正在启动相机…」加载态与错误视图，
  ///    而不是对着黑屏干等。
  /// 采用默认 autoStart（true）：让 MobileScanner 在把 controller attach 上去后
  /// 自动启动相机。这是 mobile_scanner 官方推荐的时序，比「autoStart:false +
  /// 手动 start()」更稳定，能规避部分机型（小米 HyperOS / Android 16）上
  /// start() 挂起或静默失败导致相机永远起不来的问题。
  MobileScannerController? _scannerController;

  /// 相机正在启动（展示加载态，避免黑屏被当成卡死）。
  bool _startingCamera = false;

  /// 相机启动超时标记：用于在无任何回调（既无就绪也无错误）时给出
  /// 兜底提示与重试入口，避免无限转圈。
  bool _cameraTimeout = false;

  /// 相机启动已自动重试次数。原生层（CameraX）在新系统上偶发初始化卡住
  /// ——ProcessCameraProvider 的 future 永不完成，Dart 层收不到任何回调。
  /// 超时后自动重建控制器重试，往往第二次就能起来。
  int _autoRetries = 0;

  /// 自动重试上限；用尽后才展示错误视图，交给用户手动处理。
  static const int _maxAutoRetries = 2;

  /// 相机启动超时定时器。
  Timer? _startTimer;

  /// 当前扫码区 widget 的 key；每次重建控制器时更换，强制 MobileScanner
  /// 重建 State 以正确 attach 新的 controller（否则新控制器永远不初始化，
  /// 表现为「重试没反应 / 一直转圈」）。
  Key? _scannerKey;

  /// 相机启动链路诊断文本（超时/报错时展示，可长按复制回传）。
  String? _cameraDiag;

  /// 上一次记录过的 controller 状态签名，避免重复刷屏诊断项。
  String? _lastStateSignature;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 「去扫码」入口：先申请相机权限，拿到授权后再构建扫码器。
    //
    // 关键：绝不能在未授权时 build 出 MobileScanner。
    // mobile_scanner 的 controller.start() 才会去申请权限，而系统权限弹窗
    // 会让 Activity 走 paused → resumed，插件的生命周期监听随即把「正在启动」
    // 的相机 stop 掉，结果就是黑屏、相机永远起不来。
    // 因此这里把权限申请前置到构建扫码器之前。
    if (widget.autoOpenScanner) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openScanner());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 手动持有 controller 时，插件不再自动处理生命周期，需自行恢复：
    // 从后台回到前台时若相机既没在跑、也没有出错，重新拉起一次（重建控制器）。
    if (state != AppLifecycleState.resumed) return;
    final controller = _scannerController;
    if (!_showScanner || controller == null) return;
    if (controller.value.isRunning) return;
    if (controller.value.error != null) return; // 已出错则等用户重试 / 去设置
    unawaited(_retryCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _urlController.dispose();
    final controller = _scannerController;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      controller.dispose();
    }
    _scannerController = null;
    _startTimer?.cancel();
    super.dispose();
  }

  /// 处理扫码结果
  void _onDetect(BarcodeCapture capture) {
    final Barcode? barcode = capture.barcodes.firstOrNull;
    final String? code = barcode?.rawValue;
    if (code != null && code.isNotEmpty) {
      // 先关闭扫码页并释放相机，再回填地址，避免相机在后台继续占用。
      _closeScanner();
      setState(() => _urlController.text = code);
    }
  }

  /// 请求相机权限；部分系统（小米 HyperOS 等）权限 API 可能抛异常，
  /// 一律 try/catch 包裹，失败按未授权处理（由扫码页错误视图兜底）。
  /// 相机权限判定：true 表示可以打开扫码器。
  ///
  /// **只有「永久拒绝」才拦截**。permission_handler 在部分 ROM（小米 HyperOS 等）
  /// 会把系统里已授权的权限误报为未授权，若一律硬拦就会出现
  /// 「明明开了相机权限，App 却一直弹需要相机权限」。
  /// 因此：已授权 → 放行；非永久拒绝 → 也放行，交给 mobile_scanner 自行向系统
  /// 申请（失败由 ScannerErrorView 兜底并提供「去设置」入口）；
  /// 永久拒绝（系统不会再弹授权框）→ 才引导去设置。
  Future<bool> _ensureCameraPermission() async {
    PermissionStatus status;
    final injected = widget.cameraPermissionRequester;
    if (injected != null) {
      try {
        status = await injected();
      } catch (_) {
        return true; // 拿不到结论时不拦，避免误伤
      }
    } else {
      try {
        // 加超时兜底：小米 HyperOS / Android 16 上 permission_handler 有极小概率
        // 不返回，卡住会让用户以为「点了没反应」。
        status = await Permission.camera.request().timeout(
              const Duration(seconds: 10),
              onTimeout: () => PermissionStatus.denied,
            );
      } catch (_) {
        return true;
      }
    }
    if (status.isGranted) return true;
    return !status.isPermanentlyDenied;
  }

  /// 权限被拒时弹出引导。返回 true 表示用户选择「仍要打开」。
  Future<bool> _showPermissionGuide() async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('需要相机权限'),
        content: const Text(
          '扫码连接电脑需要相机权限。\n\n'
          '若你已在系统设置中允许 JingerNote 使用相机，可直接点「仍要打开」。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'open'),
            child: const Text('仍要打开'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'settings'),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (action == 'settings' && mounted) {
      await openAppSettings();
      return false;
    }
    return action == 'open';
  }

  /// 创建扫码控制器：显式持有以便自行管理生命周期。
  /// 用默认 autoStart（true），由 MobileScanner 在 attach 后自动启动相机，
  /// 这是 mobile_scanner 官方推荐时序，比手动 start() 在部分机型上更稳。
  MobileScannerController _createController() {
    final controller = MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
    );
    controller.addListener(_onControllerChanged);
    // 每次重建控制器都换 key，强制下方 MobileScanner 重建 State 并重新
    // attach 新控制器（否则 Flutter 复用旧 State，新控制器永远停在初始态）。
    _scannerKey = UniqueKey();
    _lastStateSignature = null;
    CameraDiagnostics.note('已创建 controller（autoStart 默认 true）并挂载监听');
    return controller;
  }

  /// 监听相机状态：初始化完成且正在运行 => 关闭加载态；
  /// 出现错误 => 关闭加载态，交给 errorBuilder 显示错误视图；
  /// 只要收到任何一次明确响应（就绪或错误），就取消超时定时器（不再需要兜底）。
  void _onControllerChanged() {
    if (!mounted) return;
    final value = _scannerController?.value;
    final hasError = value?.error != null;
    final busy = !hasError &&
        (value == null || !value.isInitialized || !value.isRunning);
    // 把状态变化记进诊断（去重，避免 torch/zoom 抖动刷屏）。
    final signature =
        'initialized=${value?.isInitialized} running=${value?.isRunning} '
        'error=${value?.error?.errorCode}';
    if (signature != _lastStateSignature) {
      _lastStateSignature = signature;
      CameraDiagnostics.note('controller 状态：$signature');
    }
    if (busy) {
      // 仍在启动中：不动超时定时器，让它继续计时（防止「挂起」被误判为成功）。
      return;
    }
    // 明确响应（成功或错误）：取消超时、清超时标记、关闭加载态。
    _startTimer?.cancel();
    if (hasError) {
      // 真实报错也要带上诊断，便于定位（例如 NoCamera / 权限）。
      unawaited(_loadCameraDiagnostics());
    }
    if (_startingCamera || _cameraTimeout) {
      setState(() {
        _startingCamera = false;
        _cameraTimeout = false;
      });
    }
  }

  /// 拉取相机启动诊断（原生埋点 + App 侧节点）并缓存，供错误视图展示。
  Future<void> _loadCameraDiagnostics() async {
    final report = await CameraDiagnostics.report();
    if (!mounted) return;
    setState(() => _cameraDiag = report.isEmpty ? null : report);
  }

  /// 启动相机启动超时定时器：超时既无「就绪」也无「错误」回调即视为挂起，
  /// 切到错误视图并给重试入口，杜绝「一直转圈」无反馈。
  void _armTimeout() {
    _startTimer?.cancel();
    _startTimer = Timer(widget.cameraStartTimeout, _onCameraTimeout);
  }

  /// 超时回调：相机在后台挂起（既不就绪也不报错）。关闭加载态并标记超时，
  /// 由 _buildScannerArea 显示可重试的错误视图。
  void _onCameraTimeout() {
    if (!mounted) return;
    if (!_startingCamera) return; // 期间已就绪/出错，无需兜底
    // 原生 CameraX 在部分新系统上会偶发初始化卡住（future 永不完成）。
    // 超时后先自动重建控制器重试——实测这类卡住往往第二次就能起来，
    // 用尽重试次数后才交给用户手动处理。
    if (_autoRetries < _maxAutoRetries) {
      _autoRetries++;
      CameraDiagnostics.note('相机启动超时（$_autoRetries/$_maxAutoRetries），自动重建重试');
      unawaited(_retryCamera());
      return;
    }
    CameraDiagnostics.note('相机启动超时且重试用尽，展示错误视图');
    setState(() {
      _startingCamera = false;
      _cameraTimeout = true;
    });
    // 卡点诊断：原生埋点能说明卡在「权限 / CameraX 初始化 / bindToLifecycle」哪一步。
    unawaited(_loadCameraDiagnostics());
  }

  /// 打开扫码界面：先确认相机权限，被永久拒绝才引导去设置。
  Future<void> _openScanner() async {
    if (!mounted) return;
    CameraDiagnostics.reset();
    CameraDiagnostics.note('进入扫码页，开始确认相机权限');
    setState(() => _preparingCamera = true);
    final canOpen = await _ensureCameraPermission();
    if (!mounted) return;
    setState(() => _preparingCamera = false);
    CameraDiagnostics.note(
      canOpen ? '权限判定：可打开相机（非永久拒绝）' : '权限判定：被永久拒绝，弹引导框',
    );
    if (!canOpen) {
      final forceOpen = await _showPermissionGuide();
      if (!mounted || !forceOpen) return;
    }
    // 测试注入了假扫码器时不创建真实 controller，避免触碰原生插件。
    if (widget.scannerBuilder == null) {
      // 释放可能残留的旧控制器（如反复进出扫码页）。
      final old = _scannerController;
      if (old != null) {
        old.removeListener(_onControllerChanged);
        old.dispose();
      }
      _scannerController = _createController();
      // 立即同步一次状态（避免错过注册前已完成的初始化），并启动超时兜底。
      _onControllerChanged();
      _armTimeout();
    }
    setState(() {
      _showScanner = true;
      _cameraTimeout = false;
      _autoRetries = 0;
      // 仅有真实相机（未注入假扫码器）时才进入加载态；测试注入的假扫码器
      // 不会驱动 controller 状态，若进入加载态会留下无限旋转的进度条，
      // 既无必要也让 pumpAndSettle 无法结束。
      _startingCamera = widget.scannerBuilder == null;
    });
  }

  /// 关闭扫码界面并释放相机。
  void _closeScanner() {
    _startTimer?.cancel();
    setState(() {
      _showScanner = false;
      _startingCamera = false;
      _cameraTimeout = false;
      _autoRetries = 0;
      _cameraDiag = null;
    });
    final controller = _scannerController;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      unawaited(controller.stop());
      controller.dispose();
      _scannerController = null;
    }
  }

  /// 重试相机：彻底释放旧 controller 并重建一个全新的。
  ///
  /// 关键：mobile_scanner 在启动失败后 controller 会停在错误态，
  /// 复用同一个 controller 再 start() 往往依旧失败（表现为「重试没反应」）。
  /// 重建后能真正重新初始化相机管线。
  Future<void> _retryCamera() async {
    _startTimer?.cancel();
    final old = _scannerController;
    if (old != null) {
      old.removeListener(_onControllerChanged);
      try {
        await old.stop();
      } catch (_) {
        // 已停止 / 未启动都忽略。
      }
      old.dispose();
    }
    if (!mounted) return;
    // 重建控制器并换 key：强制 MobileScanner 重建 State 重新 attach，
    // 否则复用旧 State 会让新控制器永不初始化（「重试没反应」根因之一）。
    _scannerController = _createController();
    _onControllerChanged();
    _armTimeout();
    setState(() {
      _cameraTimeout = false;
      _startingCamera = true;
      _cameraDiag = null;
    });
  }

  /// 用户手动点「重试」：重置自动重试计数，让用户这次重试重新获得
  /// 自动重试机会（自动重试内部不能重置，否则永远用不尽、不会放弃）。
  Future<void> _manualRetry() async {
    _autoRetries = 0;
    await _retryCamera();
  }

  /// 推送数据到电脑
  Future<void> _pushDataToServer() async {
    setState(() {
      _isLoading = true;
      _status = '正在连接电脑...';
      _statusSuccess = false;
    });

    final result = await SyncClient.pushDiaries(_urlController.text);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _status = result.message;
      _statusSuccess = result.success;
    });
  }

  /// 从电脑拉取数据
  /// [forcedMode] 非空时跳过选择对话框，直接按指定模式导入（'merge' / 'replace'），
  /// 供「双向同步」一键调用。
  Future<void> _pullDataFromServer({String? forcedMode}) async {
    var mode = forcedMode ?? '';
    if (mode.isEmpty) {
      final chosen = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('从电脑导入'),
          content: const Text(
            '请选择导入方式：\n\n'
            '· 合并：保留本机现有日记，只补充电脑有而本机没有的\n'
            '· 替换：清空本机日记，完全以电脑端为准',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'merge'),
              child: const Text('合并（保留现有）'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'replace'),
              child: const Text('替换（清空现有）'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (chosen == null || chosen == 'cancel') {
        setState(() => _status = '已取消');
        return;
      }
      mode = chosen;
    }

    setState(() {
      _isLoading = true;
      _status = '正在连接电脑...';
      _statusSuccess = false;
    });

    final result = await SyncClient.pullDiaries(_urlController.text, mode: mode);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _status = result.message;
      _statusSuccess = result.success;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(result.message)));
  }

  /// 双向同步：先把手机日记推送到电脑，再从电脑拉取（合并）到手机。
  Future<void> _syncBoth() async {
    setState(() {
      _isLoading = true;
      _status = '正在双向同步...';
      _statusSuccess = false;
    });

    final result = await SyncClient.syncBoth(
      _urlController.text,
      onStatus: (s) {
        if (mounted) setState(() => _status = s);
      },
    );
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _status = result.message;
      _statusSuccess = result.success;
    });
  }

  /// 同一 Wi-Fi 下一键同步：先局域网发现电脑，找到后直接双向同步；
  /// 未发现则提示用扫码/手动连接。
  Future<void> _autoSync() async {
    setState(() {
      _isLoading = true;
      _status = '正在同一 Wi-Fi 下搜索电脑…';
      _statusSuccess = false;
      _showScanner = false;
    });

    final result = await SyncClient.discoverAndSync(
      onStatus: (s) {
        if (mounted) setState(() => _status = s);
      },
    );
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _status = result.message;
      _statusSuccess = result.success;
    });
  }

  /// 扫码区域：底层是相机预览，上层叠加「启动中」提示。
  ///
  /// 之所以要叠加状态层：相机在部分机型上会静默失败——既不报错也不出画面，
  /// 用户只看到黑屏，无法判断是卡住还是坏了。
  Widget _buildScannerArea() {
    // 超时兜底：相机在后台挂起时显示可重试的错误视图，而不是无限转圈。
    if (_cameraTimeout) {
      return ScannerErrorView(
        errorCode: MobileScannerErrorCode.genericError,
        message: '相机启动超时（${widget.cameraStartTimeout.inSeconds} 秒未就绪）。'
            '可能是系统相机服务被占用，或当前机型与相机组件不兼容。'
            '请点「重试」重新拉起；若仍失败，可返回后重启 JingerNote 或手机再试。',
        diagnostics: _cameraDiag,
        onRetry: _manualRetry,
        onBack: _closeScanner,
      );
    }
    final fakeScanner = widget.scannerBuilder?.call();
    final Widget scanner = fakeScanner ??
        MobileScanner(
          key: _scannerKey,
          controller: _scannerController,
          onDetect: _onDetect,
          errorBuilder: (context, error, child) {
            // 是否给「去设置」入口由纯函数判定（见 scanner_error_view.dart）：
            // 5.1.1 把「无相机权限」也包成 genericError，因此 genericError
            // 也必须有补救入口，否则缺权限的用户彻底卡死。
            final canFixInSettings =
                shouldOfferCameraSettings(error.errorCode);
            return ScannerErrorView(
              errorCode: error.errorCode,
              message: error.errorDetails?.message ?? error.toString(),
              diagnostics: _cameraDiag,
              onRetry: _manualRetry,
              onBack: _closeScanner,
              onOpenSettings: canFixInSettings
                  ? () async {
                      await openAppSettings();
                      if (mounted) _retryCamera();
                    }
                  : null,
            );
          },
        );

    return Stack(
      children: [
        Positioned.fill(child: scanner),
        if (_startingCamera) _buildCameraLoading(),
      ],
    );
  }

  /// 相机启动中的加载层。自动重试期间显示重试进度，
  /// 避免用户只看到转圈却不知道 App 正在自救。
  Widget _buildCameraLoading() {
    final retryHint = _autoRetries > 0
        ? '（正在重试 $_autoRetries/$_maxAutoRetries）'
        : '';
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x99000000),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                '正在启动相机…$retryHint',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 正在申请相机权限：给出明确反馈，避免「点了没反应」的空白页。
    if (_preparingCamera && !_showScanner) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('扫描二维码'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('正在准备相机，请在弹窗中允许使用相机…',
                    textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );
    }

    if (_showScanner) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('扫描二维码'),
          backgroundColor: Theme.of(context).colorScheme.inversePrimary,
          actions: [
            // 给一个显式出口：手机端此前一进同步就是扫码页，
            // 无法退回功能列表去用「一键同步 / 手动连接」。
            TextButton(
              onPressed: () => setState(() => _showScanner = false),
              child: const Text('取消'),
            ),
          ],
        ),
        body: Column(
          children: [
            // 复用 _buildScannerArea()：把显式创建的 _scannerController 挂到
            // MobileScanner 上，由其自动启动相机，并叠加「正在启动相机…」状态层
            // 与「失败可重试」错误视图。
            Expanded(child: _buildScannerArea()),
            // 扫码取景框下方的操作提示
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.surface,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '将手机对准电脑屏幕上的二维码，自动识别后即可同步',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  // 免扫码通道：同一 Wi-Fi 下局域网发现电脑后直接同步。
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : _autoSync,
                    icon: const Icon(LucideIcons.wifi, size: 16),
                    label: const Text('同 Wi-Fi 一键同步（免扫码）'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('数据同步'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '⚡ 一键同步（同一 Wi-Fi）',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('手机与电脑连接同一 Wi-Fi 后，点击即可自动发现并'
                        '双向同步，无需手动输入地址。'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _autoSync,
                      icon: const Icon(LucideIcons.wifi),
                      label: const Text('自动同步'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '🔗 手动连接电脑',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _urlController,
                      decoration: InputDecoration(
                        labelText: '电脑地址',
                        hintText: 'http://192.168.1.xxx:8080',
                        prefixIcon: const Icon(LucideIcons.link),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: const Icon(LucideIcons.scanLine),
                          onPressed: _openScanner,
                        ),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _openScanner,
                      icon: const Icon(LucideIcons.qrCode),
                      label: const Text('扫描二维码'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '🔄 一键同步两边',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('手机与电脑互相合并日记（同 Wi-Fi 扫码连接后点击）'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _syncBoth,
                      icon: const Icon(LucideIcons.refreshCw),
                      label: const Text('双向同步'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '📱 手机 → 电脑',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('发送手机日记到电脑'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _pushDataToServer,
                      icon: const Icon(LucideIcons.upload),
                      label: const Text('发送数据到电脑'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '💻 电脑 → 手机',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text('从电脑获取日记到手机'),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _isLoading ? null : _pullDataFromServer,
                      icon: const Icon(LucideIcons.download),
                      label: const Text('从电脑获取数据'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        minimumSize: const Size(double.infinity, 48),
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📋 使用说明',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 12),
                    Text('1. 电脑与手机连同一 Wi-Fi，打开电脑「与手机同步」'),
                    SizedBox(height: 8),
                    Text('2. 手机点「自动同步」即可免输入直接同步'),
                    SizedBox(height: 8),
                    Text('3. 或点「扫描二维码」手动连接电脑屏幕'),
                    SizedBox(height: 8),
                    Text('4. 两边日记按唯一 ID 自动合并，无需手动处理'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            if (_isLoading)
              const Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在处理...'),
                  ],
                ),
              )
            else if (_status != null)
              Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  return Card(
                    color: _statusSuccess
                        ? scheme.primaryContainer
                        : scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        children: [
                          Icon(
                            _statusSuccess ? LucideIcons.checkCircle : LucideIcons.alertCircle,
                            color: _statusSuccess
                                ? scheme.onPrimaryContainer
                                : scheme.onErrorContainer,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _status!,
                              style: TextStyle(
                                color: _statusSuccess
                                    ? scheme.onPrimaryContainer
                                    : scheme.onErrorContainer,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
