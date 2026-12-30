import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/config_service.dart';
import 'package:path/path.dart' as p;

import 'helpers/mock_path_provider.dart';

/// 验证 data_directory 的持久化优先级：原生 SharedPreferences 优先于文件配置，
/// 原生不可用时回退到文件配置（修复部分机型 path_provider 返回不可写目录导致
/// 「更改保存目录」重启后失效、数据被默认覆盖）。
void main() {
  late Directory origCwd;
  late Directory tempDocs;
  late Directory tempHome;

  const channel = MethodChannel('com.example.jingernote/saf');

  void mockNative(Future<dynamic> Function(MethodCall)? handler) {
    TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
  }

  setUp(() {
    origCwd = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_cfg_native_');
    tempHome = Directory.systemTemp.createTempSync('jn_cfg_home_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    mockNative(null);
  });

  tearDown(() {
    Directory.current = origCwd;
    mockNative(null);
    for (final d in [tempDocs, tempHome]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test('原生 SharedPreferences 优先于文件配置', () async {
    // 文件里写一个不同的值，证明原生值胜出。
    File(p.join(tempDocs.path, 'config.json'))
        .writeAsStringSync('{"data_directory":"content://from-file"}');
    mockNative((call) async {
      if (call.method == 'getAppSetting' &&
          call.arguments is Map &&
          (call.arguments as Map)['key'] == 'data_directory') {
        return 'content://from-native';
      }
      return null;
    });

    final dir = await ConfigService.getDataDirectory();
    expect(dir, 'content://from-native');
  });

  test('原生不可用时回退到文件配置', () async {
    File(p.join(tempDocs.path, 'config.json'))
        .writeAsStringSync('{"data_directory":"content://from-file"}');
    // 原生不可用：返回 null。
    mockNative((_) async => null);

    final dir = await ConfigService.getDataDirectory();
    expect(dir, 'content://from-file');
  });
}
