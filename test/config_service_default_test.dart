import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/config_service.dart';
import 'helpers/mock_path_provider.dart';

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_cfg_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_cfg_home_');
    Directory.current = tempHome; // 无 config.json，走默认路径
    mockPathProvider(tempDocs.path);
  });

  tearDown(() {
    Directory.current = origDir;
    try {
      tempDocs.deleteSync(recursive: true);
    } catch (_) {}
    try {
      tempHome.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('无配置时默认数据目录', () async {
    final dir = await ConfigService.getDataDirectory();
    if (Platform.isWindows) {
      expect(dir, r'K:\JingerNote数据');
    } else {
      expect(dir, contains('JingerNote数据'));
    }
  });
}
