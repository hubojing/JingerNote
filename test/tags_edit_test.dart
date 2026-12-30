import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:path/path.dart' as p;

import 'helpers/mock_path_provider.dart';

/// 回归测试：
/// 1) 旧日记（JSON 里没有 tags 字段）在编辑页添加标签不应报
///    「Cannot add to an unmodifiable list」（曾因 `_parseTags` 返回 const []）；
/// 2) 添加标签后保存必须成功并持久化到 diaries.json。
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
    File(p.join(tempHome.path, 'config.json')).writeAsStringSync(
      '{"data_directory": "${tempData.path.replaceAll('\\', '\\\\')}"}',
    );
  });

  tearDown(() {
    Directory.current = origDir;
    for (final d in [rootDir, tempData, tempHome, tempDocs]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  /// 把 EditPage push 进路由栈（真实场景即如此，保存后 pop 才不会出问题）。
  Future<void> pushEditPage(WidgetTester tester, Diary diary) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => EditPage(diary: diary)),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  test('旧数据（JSON 无 tags）解析出的标签列表是可变列表', () {
    final diary = Diary.fromMap(<String, dynamic>{
      'id': 1,
      'uuid': 'u1',
      'title': 't',
      'date': '2026-01-01',
    });
    expect(() => diary.tags.add('生活'), returnsNormally,
        reason: '旧数据的 tags 不能是不可变列表，否则编辑页添加标签会抛异常');
    expect(diary.tags, ['生活']);
  });

  test('未显式传 tags 的 Diary 其标签列表也是可变列表', () {
    final diary = Diary(
      id: 1,
      uuid: 'u1',
      title: 't',
      content: '',
      date: '2026-01-01',
    );
    expect(() => diary.tags.add('a'), returnsNormally);
    expect(diary.tags, ['a']);
  });

  testWidgets('编辑旧日记时可以添加标签（不可变列表回归）', (tester) async {
    // 直接用 fromMap 构造，避免 fake-async 下的文件 IO 挂起。
    final diary = Diary.fromMap(<String, dynamic>{
      'id': 1,
      'uuid': 'u1',
      'title': '旧日记',
      'date': '2026-01-01',
      'category': '默认',
      'folder': 'u1',
    });

    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pushEditPage(tester, diary);

    await tester.tap(
      find.ancestor(of: find.text('标签'), matching: find.byType(ActionChip)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '生活');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull,
        reason: '添加标签不应抛异常（曾因 const [] 不可变列表崩溃）');
    expect(find.text('生活'), findsOneWidget, reason: '标签 chip 应出现');
    expect(find.text('添加标签'), findsOneWidget, reason: '添加后应仍可继续加标签');
  });

  test('带标签保存后标签持久化到 diaries.json', () async {
    // 真实文件 IO 在 widget 测试的 fake-async 下不会推进，持久化验证放在
    // 真实异步的 service 层测试里（编辑页「添加标签不崩溃」由上面的用例覆盖）。
    await DiaryService.setRootDirectory(rootDir.path);
    await DiaryService.addDiary(
      Diary(
        id: 9,
        uuid: 'taguuid00000001',
        title: '带标签的日记',
        content: '正文',
        date: '2026-01-01',
        tags: ['随笔', '生活'],
      ),
    );

    final json = File(p.join(rootDir.path, 'diaries.json')).readAsStringSync();
    expect(json, contains('随笔'));
    expect(json, contains('生活'));

    // 重新加载后标签仍在（往返不丢）。
    DiaryService.resetForTest(rootDirectory: rootDir.path);
    final reloaded = await DiaryService.getDiaries();
    final diary = reloaded.firstWhere((d) => d.uuid == 'taguuid00000001');
    expect(diary.tags, ['随笔', '生活']);
  });
}
