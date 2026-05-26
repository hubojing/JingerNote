import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ConfigService {
  static const String defaultDataDir = r'K:\JingerNote数据';
  static Map<String, dynamic>? _config;

  static Future<Map<String, dynamic>> loadConfig() async {
    if (_config != null) return _config!;
    
    _config = {};
    
    try {
      // 先尝试从应用目录读取
      Directory appDocDir = await getApplicationDocumentsDirectory();
      File? configFile;
      
      // 先尝试项目根目录（开发环境）
      final possiblePaths = [
        path.join(Directory.current.path, 'config.json'),
        path.join(appDocDir.path, 'config.json'),
      ];
      
      for (final p in possiblePaths) {
        final f = File(p);
        if (await f.exists()) {
          configFile = f;
          break;
        }
      }
      
      if (configFile != null) {
        final jsonString = await configFile.readAsString();
        _config = jsonDecode(jsonString) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('加载配置失败: $e');
    }
    
    return _config!;
  }

  static Future<String> getDataDirectory() async {
    final config = await loadConfig();
    final dir = config['data_directory'] as String?;
    return dir ?? defaultDataDir;
  }
}
