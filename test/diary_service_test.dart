import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/models/diary.dart';
import 'package:path/path.dart' as p;
import 'helpers/mock_path_provider.dart';

Diary _sample(
  int id, {
  String title = '标题',
  String content = '内容',
  String category = '默认',
  String date = '2026-07-30',
}) =>
    Diary(
      id: id,
      uuid: Diary.generateUuid(),
      title: title,
      content: content,
      date: date,
      category: category,
    );

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory tempData;
  late Directory rootDir;

  setUp(() async {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_home_');
    tempData = Directory.systemTemp.createTempSync('jn_data_');
    rootDir = Directory.systemTemp.createTempSync('jn_root_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    // 通过配置把数据目录指向临时目录，避免落到真实 K:\JingerNote数据
    File(p.join(tempHome.path, 'config.json')).writeAsStringSync(
      '{"data_directory": "${tempData.path.replaceAll('\\', '\\\\')}"}',
    );
    await DiaryService.setRootDirectory(rootDir.path);
    await DiaryService.clearAllDiaries();
  });

  tearDown(() {
    Directory.current = origDir;
    for (final d in [rootDir, tempData, tempHome, tempDocs]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test('addDiary 后 getDiaries 可取到', () async {
    await DiaryService.addDiary(_sample(1, title: '第一篇'));
    final list = await DiaryService.getDiaries();
    expect(list.length, 1);
    expect(list.first.title, '第一篇');
  });

  test('持久化到 diaries.json', () async {
    await DiaryService.addDiary(_sample(2, title: '持久化测试'));
    final file = File(p.join(rootDir.path, 'diaries.json'));
    expect(file.existsSync(), isTrue);
    final content = file.readAsStringSync();
    expect(content, contains('持久化测试'));
  });

  test('updateDiary 修改已存在日记', () async {
    await DiaryService.addDiary(_sample(3, title: '旧标题'));
    final updated = Diary(
      id: 3,
      uuid: Diary.generateUuid(),
      title: '新标题',
      content: 'c',
      date: '2026-07-30',
      category: '默认',
    );
    await DiaryService.updateDiary(updated);
    final list = await DiaryService.getDiaries();
    expect(list.firstWhere((d) => d.id == 3).title, '新标题');
  });

  test('deleteDiary 删除日记', () async {
    await DiaryService.addDiary(_sample(4));
    await DiaryService.deleteDiary(4);
    final list = await DiaryService.getDiaries();
    expect(list.any((d) => d.id == 4), isFalse);
  });

  test('clearAllDiaries 清空', () async {
    await DiaryService.addDiary(_sample(5));
    await DiaryService.addDiary(_sample(6));
    await DiaryService.clearAllDiaries();
    final list = await DiaryService.getDiaries();
    expect(list.isEmpty, isTrue);
  });
}
