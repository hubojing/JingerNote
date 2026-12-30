import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 用 MethodChannel 桩模拟 path_provider，让 flutter test 环境下调用
/// getApplicationDocumentsDirectory / getApplicationDocumentsPath 不会抛
/// MissingPluginException。返回指定的临时目录路径。
void mockPathProvider(String directoryPath) {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (MethodCall call) async {
      switch (call.method) {
        case 'getApplicationDocumentsDirectory':
        case 'getApplicationDocumentsPath':
          return directoryPath;
        default:
          return null;
      }
    },
  );
}
