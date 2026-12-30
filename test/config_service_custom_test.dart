import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/config_service.dart';
import 'package:path/path.dart' as p;
import 'helpers/mock_path_provider.dart';

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_cfg_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_cfg_home_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    // 写入自定义 data_directory，确保首次加载即生效
    File(p.join(tempHome.path, 'config.json'))
        .writeAsStringSync('{"data_directory": "D:\\\\jn_data"}');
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

  test('自定义 data_directory 优先返回', () async {
    final dir = await ConfigService.getDataDirectory();
    expect(dir, r'D:\jn_data');
  });

  test('setDataDirectory 持久化到 config.json', () async {
    await ConfigService.setDataDirectory(r'E:\new_data');
    final dir = await ConfigService.getDataDirectory();
    expect(dir, r'E:\new_data');
    final cfg = File(p.join(tempDocs.path, 'config.json'));
    expect(cfg.existsSync(), isTrue);
    final content = cfg.readAsStringSync();
    expect(content, contains('new_data'));
  });
}
