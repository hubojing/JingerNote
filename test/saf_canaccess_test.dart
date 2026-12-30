import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/saf_storage.dart';

/// 用 mock 通道验证 SafStorage.canAccess：真实发起一次访问探测，
/// 通道抛错（授权失效）返回 false，正常返回 true——这是冷启动自愈的判据。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('通道正常时 canAccess 返回 true', () async {
    final channel = MethodChannel('test.saf.canaccess.ok');
    final saf = SafStorage('content://tree/x', channel);
    // 直接调用内部 _call 不可达，这里通过替换通道的 handler 模拟：
    // 用 setMockMethodCallHandler 在默认通道上验证。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'safExists') return true;
      return null;
    });
    // canAccess 通过 _channel 调用，使用注入的 channel。
    expect(await saf.canAccess(), isTrue);
  });

  test('通道抛错（授权失效）时 canAccess 返回 false', () async {
    final channel = MethodChannel('test.saf.canaccess.err');
    final saf = SafStorage('content://tree/x', channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'safExists') throw PlatformException(code: 'SAF_ERR');
      return null;
    });
    expect(await saf.canAccess(), isFalse);
  });
}
