import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// 是否应为该错误提供「去设置」入口（纯函数，便于单元测试）。
///
/// mobile_scanner 5.1.1 的原生层把「无相机权限」也包成 [genericError]
/// （见 MobileScannerHandler：NoCamera → result.error → PlatformException
/// → Dart 侧 genericError），因此仅对 [permissionDenied] 显示「去设置」
/// 会让真正缺权限的用户彻底卡死、无从补救——genericError 同样可能是权限问题，
/// 必须给出入口。而设备不支持 / 组件状态异常去设置无意义，不给。
bool shouldOfferCameraSettings(MobileScannerErrorCode code) =>
    code == MobileScannerErrorCode.permissionDenied ||
    code == MobileScannerErrorCode.genericError;

/// 把 mobile_scanner 的错误码映射成用户可读的中文提示（纯函数，便于单元测试）。
String cameraErrorText(MobileScannerErrorCode code, {String? message}) {
  switch (code) {
    case MobileScannerErrorCode.permissionDenied:
      return '相机权限被拒绝，无法启动相机。请点击下方「去设置」允许 JingerNote 使用相机后重试。';
    case MobileScannerErrorCode.unsupported:
      return '当前设备不支持相机或相机不可用，无法扫码。';
    case MobileScannerErrorCode.controllerUninitialized:
    case MobileScannerErrorCode.controllerAlreadyInitialized:
    case MobileScannerErrorCode.controllerDisposed:
      return '扫码组件状态异常，请返回后重新进入扫码页。';
    case MobileScannerErrorCode.genericError:
      final detail =
          (message == null || message.isEmpty) ? '' : '\n\n$message';
      return '相机启动失败。请确认 JingerNote 的相机权限已开启'
          '（小米 / Android 16 可在「手机管家 → 权限管理」中开启；'
          '部分系统的「应用设置 → 权限」页不会列出从未主动申请的相机项），'
          '并关闭其它正在使用相机的应用后重试。$detail';
  }
}

/// 扫码失败界面：替代 mobile_scanner 默认的黑底感叹号占位，
/// 展示具体失败原因，并提供「去设置」开启相机权限与「返回」操作。
class ScannerErrorView extends StatelessWidget {
  const ScannerErrorView({
    super.key,
    required this.errorCode,
    this.message,
    this.diagnostics,
    this.onRetry,
    this.onOpenSettings,
    this.onBack,
  });

  final MobileScannerErrorCode errorCode;
  final String? message;

  /// 相机启动链路的诊断日志（原生埋点 + App 侧节点）。
  /// 非空时以可长按复制的小字块展示，便于把真实卡点回传给开发者。
  final String? diagnostics;

  /// 重试回调（重新拉起相机）；为 null 时不展示「重试」按钮。
  final VoidCallback? onRetry;

  /// 打开系统设置的回调；默认跳转本应用设置页。
  final VoidCallback? onOpenSettings;

  /// 返回回调；默认关闭当前页面。
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.scanLine, size: 56, color: scheme.error),
            const SizedBox(height: 16),
            const Text(
              '无法启动相机',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            // 用 SelectableText：相机问题常需跨设备排查，用户可直接长按复制
            // 原始错误（含 CameraX / 权限的具体原因）发给开发者，避免靠猜。
            SelectableText(
              cameraErrorText(errorCode, message: message),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            if (diagnostics != null && diagnostics!.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceVariant,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  diagnostics!,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    fontFamily: 'monospace',
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                  icon: const Icon(LucideIcons.arrowLeft),
                  label: const Text('返回'),
                ),
                if (onRetry != null)
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(LucideIcons.refreshCw),
                    label: const Text('重试'),
                  ),
                if (onOpenSettings != null)
                  FilledButton.icon(
                    onPressed: onOpenSettings,
                    icon: const Icon(LucideIcons.settings),
                    label: const Text('去设置'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
