import 'package:flutter/services.dart';

/// 相机启动诊断收集器。
///
/// 为什么需要：`mobile_scanner` 5.1.1 的原生 `start()` 在部分机型
/// （Android 16 / 小米 HyperOS）上会**静默挂起**——既不回调成功也不回调错误，
/// Dart 侧永远等不到结果，用户只看到转圈或一句笼统的失败提示，无法定位。
///
/// 做法：本项目 fork 了 mobile_scanner（见 `third_party/mobile_scanner`），
/// 在原生启动链路的每个关键节点埋点，通过 method channel 的 `diagnostics`
/// 方法回传；这里再叠加 Dart 侧的节点，汇总后显示在错误页上供用户长按复制。
class CameraDiagnostics {
  CameraDiagnostics._();

  /// 与 mobile_scanner 插件共用的 method channel（fork 版新增了 `diagnostics` 方法）。
  static const MethodChannel channel =
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');

  static const int _maxNotes = 40;

  static final List<String> _notes = <String>[];

  /// 测试注入：替换原生日志读取实现，避免依赖真实插件。
  static Future<List<String>> Function()? nativeLogLoaderOverride;

  /// 清空 Dart 侧节点（每次重新打开扫码器时调用）。
  static void reset() => _notes.clear();

  /// 记录一个 Dart 侧节点。
  static void note(String stage) {
    _notes.add(stage);
    while (_notes.length > _maxNotes) {
      _notes.removeAt(0);
    }
  }

  /// 当前 Dart 侧节点（只读副本）。
  static List<String> get notes => List<String>.unmodifiable(_notes);

  /// 读取原生埋点日志。
  ///
  /// 诊断本身绝不能让主流程崩溃：任何异常都降级为一行说明。
  static Future<List<String>> nativeLog() async {
    final override = nativeLogLoaderOverride;
    if (override != null) {
      return override();
    }

    try {
      final raw = await channel.invokeMethod<List<Object?>>('diagnostics');
      if (raw == null) {
        return const <String>[];
      }
      return raw.map((Object? e) => '$e').toList();
    } catch (e) {
      return <String>['（无法读取原生诊断信息：$e）'];
    }
  }

  /// 汇总成用户可直接复制回传的文本。
  static Future<String> report() async {
    final lines = <String>[];

    final native = await nativeLog();
    if (native.isNotEmpty) {
      lines.add('— 原生相机链路 —');
      lines.addAll(native);
    }

    final notes = _notes;
    if (notes.isNotEmpty) {
      lines.add('— App 侧 —');
      lines.addAll(notes);
    }

    return lines.join('\n');
  }
}
