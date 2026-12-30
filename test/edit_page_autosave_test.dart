import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/clipboard_image.dart';

import 'helpers/mock_path_provider.dart';

/// 飞书式 Markdown 编辑器（自动保存 + `/` 与 ＋ 插入 + 悬浮格式条）回归测试。
void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory rootDir;

  setUp(() async {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_ed_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_ed_home_');
    rootDir = Directory.systemTemp.createTempSync('jn_ed_root_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    DiaryService.resetForTest(rootDirectory: rootDir.path);
  });

  tearDown(() {
    Directory.current = origDir;
    DiaryService.resetForTest();
    for (final d in [rootDir, tempHome, tempDocs]) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
  });

  testWidgets('纸张式无框编辑：无表单 label、无保存按钮、有轻量保存状态',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    expect(find.text('请输入标题'), findsOneWidget);
    expect(find.text('请输入正文… 输入 / 快速插入'), findsOneWidget);
    expect(find.text('标题'), findsNothing, reason: '不再使用表单 label');
    expect(find.text('内容 (支持Markdown)'), findsNothing);
    expect(find.text('保存'), findsNothing, reason: '改为自动保存');
    expect(find.text('已保存'), findsOneWidget);
    expect(find.byTooltip('预览'), findsOneWidget);
    expect(find.byTooltip('插入内容块'), findsOneWidget);
    expect(find.byTooltip('粘贴图片'), findsOneWidget,
        reason: '剪贴板图片粘贴入口必须保留');
  });

  testWidgets('输入 / 触发快速插入菜单，选中后替换斜杠并插入 Markdown',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    final body = find.byType(TextField).at(1);
    await tester.enterText(body, '今天\n/');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('/ 快速插入，输入名称或缩写'), findsOneWidget,
        reason: '斜杠应自动打开快速插入菜单');

    await tester.enterText(find.byType(TextField).last, 'h2');
    await tester.pumpAndSettle();

    expect(find.text('二级标题'), findsOneWidget);
    await tester.tap(find.text('二级标题'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(body);
    expect(field.controller!.text, '今天\n## ');
  });

  testWidgets('底部 ＋ 按钮打开插入菜单并可插入待办清单', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    await tester.tap(find.byTooltip('插入内容块'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('待办清单'));
    await tester.pumpAndSettle();

    final body = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(body.controller!.text, contains('- [ ] '));
  });

  testWidgets('选中文字弹出悬浮格式条，点击加粗包裹 Markdown 语法',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    final bodyFinder = find.byType(TextField).at(1);
    final controller = tester.widget<TextField>(bodyFinder).controller!;
    controller.value = const TextEditingValue(
      text: '今天天气好',
      selection: TextSelection(baseOffset: 2, extentOffset: 4),
    );
    await tester.pump();

    expect(find.byTooltip('加粗'), findsOneWidget,
        reason: '选中文字后应出现悬浮格式条');

    await tester.tap(find.byTooltip('加粗'));
    await tester.pump();

    expect(controller.text, '今天**天气**好');
  });

  testWidgets('顶栏图标切换预览，预览时隐藏底部工具条', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.byTooltip('插入内容块'), findsOneWidget);

    await tester.tap(find.byTooltip('预览'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('编辑'), findsOneWidget);
    expect(find.byTooltip('插入内容块'), findsNothing,
        reason: '预览模式不显示编辑工具条');
  });

  testWidgets('桌面宽屏含标题时显示自动目录', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final diary = Diary(
      id: 1,
      uuid: 'u-outline',
      title: '目录测试',
      content: '# 大标题\n正文\n## 小节',
      date: '2026-12-29',
      folder: 'u-outline',
    );
    await tester.pumpWidget(MaterialApp(home: EditPage(diary: diary)));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    expect(find.text('目录'), findsOneWidget);
    expect(find.text('大标题'), findsOneWidget);
    expect(find.text('小节'), findsOneWidget);
  });

  /// 模拟按下 Ctrl+V（不在此处 pump，可在 runAsync 中使用）。
  Future<void> sendCtrlV(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  testWidgets('Ctrl+V 剪贴板有图片时落盘并插入 Markdown 图片标记',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: EditPage(
        clipboardReaderOverride: () async => ClipboardPastePayload(
          imageBytes: Uint8List.fromList([1, 2, 3, 4]),
          imageExt: 'png',
        ),
      ),
    ));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    final body = find.byType(TextField).at(1);
    await tester.tap(body);
    await tester.pump();

    // 真实 dart:io 写盘需要真异步 zone 推进，并等待写盘完成。
    await tester.runAsync(() async {
      await sendCtrlV(tester);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    final controller = tester.widget<TextField>(body).controller!;
    expect(controller.text, matches(r'^!\[Image\]\(images/.+\.png\)\n$'),
        reason: 'Ctrl+V 检测到剪贴板图片后应直接插入 Markdown 标记');

    final name = RegExp(r'images/(.+\.png)')
        .firstMatch(controller.text)!
        .group(1)!;
    final files = rootDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith(name))
        .toList();
    expect(files.length, 1, reason: '图片应落在该篇日记的 images/ 下');
    expect(files.first.readAsBytesSync(), [1, 2, 3, 4]);
  });

  testWidgets('Ctrl+V 剪贴板只有文本时照常插入光标处，替换选区', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: EditPage(
        clipboardReaderOverride: () async =>
            const ClipboardPastePayload(text: '天气'),
      ),
    ));
    await tester.pumpAndSettle(const Duration(seconds: 3));

    final body = find.byType(TextField).at(1);
    await tester.tap(body);
    await tester.pump();

    final controller = tester.widget<TextField>(body).controller!;
    controller.value = const TextEditingValue(
      text: '今天很好',
      selection: TextSelection(baseOffset: 2, extentOffset: 4),
    );
    await tester.pump();

    await sendCtrlV(tester);
    await tester.pump();

    expect(controller.text, '今天天气',
        reason: '接管图片快捷键后不能吞掉文本粘贴');
  });

  test('空标题正文可正常自动落盘，显示标题走兜底', () async {
    final diary = Diary(
      id: 9,
      uuid: 'u-no-title',
      title: '',
      content: '只写了正文',
      date: '2026-12-29',
      folder: 'u-no-title',
    );
    await DiaryService.addDiary(diary);
    final loaded = (await DiaryService.getDiaries())
        .firstWhere((d) => d.id == diary.id);

    expect(loaded.title, '');
    expect(loaded.content, '只写了正文');
    expect(loaded.displayTitle, '无标题日记');
  });
}
