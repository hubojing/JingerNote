import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ConfigService {
  static Map<String, dynamic>? _config;

  /// 原生通道（复用 SAF 通道名即可，方法名区分）：用 Android 原生
  /// SharedPreferences 持久化关键配置，完全不依赖 path_provider 在部分机型上
  /// 返回不可写目录导致配置静默丢失。
  static const MethodChannel _nativeChannel =
      MethodChannel('com.example.jingernote/saf');

  /// 配置字段名（原生与文件配置共用）。
  static const String _kDataDir = 'data_directory';

  static Future<String?> _nativeGet(String key) async {
    try {
      return await _nativeChannel.invokeMethod<String>('getAppSetting', {
        'key': key,
      });
    } catch (_) {
      // 原生不可用（桌面 / Web / 通道未注册）则忽略，回退文件配置。
      return null;
    }
  }

  static Future<void> _nativeSet(String key, String value) async {
    try {
      await _nativeChannel.invokeMethod('setAppSetting', {
        'key': key,
        'value': value,
      });
    } catch (_) {
      // 原生不可用则忽略，文件配置兜底。
    }
  }

  /// 配置文件的候选存放目录（按优先级）。多个候选都尝试，保证在「某个平台目录
  /// 不可写」时仍有位置能持久化 data_directory（例如部分机型上
  /// getApplicationDocumentsDirectory 会抛异常，导致配置静默丢失、目录被默认覆盖）。
  /// 读时取第一个存在的；写时尽力写第一个成功的即可（不四处散落多份配置）。
  static Future<List<String>> _configDirs() async {
    final dirs = <String>[];
    Future<void> add(Future<Directory?> Function() gen) async {
      try {
        final d = await gen();
        if (d != null) dirs.add(d.path);
      } catch (_) {
        // 该目录不可用则跳过，尝试下一个。
      }
    }

    await add(() => getApplicationDocumentsDirectory());
    await add(() => getExternalStorageDirectory());
    await add(() => getApplicationSupportDirectory());
    final cur = Directory.current.path;
    if (cur.trim().isNotEmpty && cur.trim() != '/') dirs.add(cur);
    return dirs;
  }

  static Future<Map<String, dynamic>> loadConfig() async {
    if (_config != null) return _config!;

    _config = {};

    // 1) 原生 SharedPreferences 优先（最可靠）。
    final nativeDir = await _nativeGet(_kDataDir);
    if (nativeDir != null && nativeDir.isNotEmpty) {
      _config![_kDataDir] = nativeDir;
    }

    // 2) 文件配置兜底（兼容旧版 / 桌面端）。
    try {
      for (final dir in await _configDirs()) {
        final f = File(path.join(dir, 'config.json'));
        if (await f.exists()) {
          final parsed = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
          // 原生无值时用文件里的 data_directory 回填。
          if ((_config![_kDataDir] == null ||
                  _config![_kDataDir].toString().isEmpty) &&
              parsed[_kDataDir] != null &&
              parsed[_kDataDir].toString().isNotEmpty) {
            _config![_kDataDir] = parsed[_kDataDir];
          }
          // 其它字段也合并进来（若有）。
          for (final k in parsed.keys) {
            if (k != _kDataDir) _config![k] ??= parsed[k];
          }
          break;
        }
      }
    } catch (e) {
      debugPrint('加载文件配置失败: $e');
    }

    return _config!;
  }

  static Future<String> getDataDirectory() async {
    // 优先用原生持久化的 data_directory（最可靠，不受 path_provider 异常影响）。
    final nativeDir = await _nativeGet(_kDataDir);
    if (nativeDir != null && nativeDir.isNotEmpty) return nativeDir;

    final config = await loadConfig();
    final customDir = config[_kDataDir] as String?;
    if (customDir != null && customDir.isNotEmpty) {
      return customDir;
    }

    if (kIsWeb) {
      return 'K:\\JingerNote数据';
    }

    // 默认数据目录：统一为 K:\JingerNote数据（与 Web 端一致，可在设置中修改）
    if (Platform.isWindows) {
      return r'K:\JingerNote数据';
    }
    final appDocDir = await getApplicationDocumentsDirectory();
    return path.join(appDocDir.path, 'JingerNote数据');
  }

  /// 持久化自定义数据目录到 data_directory 字段。
  /// 原生 SharedPreferences 为主（可靠持久化），文件配置兜底。
  static Future<void> setDataDirectory(String dir) async {
    final config = await loadConfig();
    config[_kDataDir] = dir;
    _config = config;

    // 1) 原生 SharedPreferences（首要，重启 / 更新后依然有效）。
    await _nativeSet(_kDataDir, dir);

    // 2) 文件配置兜底（桌面端 / 原生不可用时）。
    for (final d in await _configDirs()) {
      try {
        final file = File(path.join(d, 'config.json'));
        await file.writeAsString(jsonEncode(config));
        debugPrint('数据目录已持久化为: $dir');
        return;
      } catch (_) {
        // 该目录不可写则跳过，尝试下一个候选。
      }
    }
    debugPrint('写入数据目录文件配置失败：所有候选目录均不可写'
        '（原生 SharedPreferences 已兜底持久化）');
  }
}
