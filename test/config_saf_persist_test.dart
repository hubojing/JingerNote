import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/config_service.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:path/path.dart' as p;

import 'helpers/mock_path_provider.dart';

/// 回归：选中的 SAF tree URI 必须真正持久化到 config.json 并被回读，
/// 绝不能启动后回退成默认的「JingerNote数据」。
///
/// 背景：部分机型上 getApplicationDocumentsDirectory() 会抛异常，导致
/// ConfigService.setDataDirectory 静默失败，data_directory 没写进文件，
/// 重启后 getRootDirectory 回退到默认路径——用户看到「目录没改、写死 JingerNote数据」。
void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_saf_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_saf_home_');
    Directory.current = tempHome;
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

  test('SAF tree URI 作为 data_directory 能被持久化并回读', () async {
    const safUri =
        'content://com.android.externalstorage.documents/tree/primary:JingerNoteData';
    await ConfigService.setDataDirectory(safUri);

    // 模拟「重启后」从文件重新加载配置
    final read = await ConfigService.getDataDirectory();
    expect(read, safUri,
        reason: '持久化后的 data_directory 必须能原样读回，不能回退默认');

    final cfgFile = File(p.join(tempDocs.path, 'config.json'));
    expect(cfgFile.existsSync(), isTrue);
    expect(cfgFile.readAsStringSync(), contains('JingerNoteData'));
  });

  test('端到端：setRootDirectory(SAF) 后 getRootDirectory 返回 content URI',
      () async {
    const safUri =
        'content://com.android.externalstorage.documents/tree/primary:JingerNoteData';
    DiaryService.resetForTest();

    await DiaryService.setRootDirectory(safUri);

    final root = await DiaryService.getRootDirectory();
    expect(root, safUri,
        reason: '设置后数据根必须是用户选的 SAF 目录，而非默认 JingerNote数据');
    expect(root.startsWith('content://'), isTrue);
  });
}
