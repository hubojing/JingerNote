import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/pages/main_shell.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:path/path.dart' as p;
import 'helpers/mock_path_provider.dart';

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory tempData;

  setUp(() async {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_home_');
    tempData = Directory.systemTemp.createTempSync('jn_data_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    File(p.join(tempHome.path, 'config.json')).writeAsStringSync(
      '{"data_directory": "${tempData.path.replaceAll('\\', '\\\\')}"}',
    );
    DiaryService.resetForTest(rootDirectory: tempData.path);
  });

  tearDown(() {
    Directory.current = origDir;
  });

  testWidgets('HomePage 退出 loading 不卡死', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: MainShell()),
    );
    // flutter_test 的 fake-async 不会自动推进 dart:io 文件 IO 的 Future
    // （如 DiaryService 读取 diaries.json）。用 runAsync 切到真实事件循环，
    // 等多久都不够确定性——给真实的 IO 完成留出时间后再断言。
    await tester.runAsync(() async {
      await Future.delayed(const Duration(seconds: 3));
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '首页不应卡在加载圈');
  });

  testWidgets('EditPage 桌面宽度(1280)正常构建', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    // 飞书式自动保存：顶栏轻量状态 + 预览图标，不再有保存按钮
    expect(find.byTooltip('预览'), findsOneWidget, reason: '预览切换应存在');
    expect(find.text('已保存'), findsOneWidget, reason: '自动保存状态应可见');
    expect(find.text('保存'), findsNothing, reason: '不应再有手动保存按钮');
    tester.view.reset();
  });

  testWidgets('EditPage 手机宽度(400)正常构建', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(home: EditPage()));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(find.byTooltip('预览'), findsOneWidget, reason: '预览切换应存在');
    expect(find.text('已保存'), findsOneWidget, reason: '自动保存状态应可见');
    expect(find.text('保存'), findsNothing, reason: '不应再有手动保存按钮');
    tester.view.reset();
  });

  testWidgets('EditPage 自动保存：有修改时返回不弹确认框', (tester) async {
    // 真实使用场景是 push 进栈（首页点开编辑），用 push 挂载才能测返回行为
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => EditPage()),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '自动保存的标题');
    await tester.pump();

    expect(find.text('保存中…'), findsOneWidget,
        reason: '输入后应进入自动保存待写入状态');
    expect(find.text('保存'), findsNothing, reason: '不再需要手动保存按钮');

    Navigator.of(tester.element(find.byType(EditPage))).maybePop();
    await tester.pumpAndSettle();

    expect(find.text('保存这篇日记？'), findsNothing,
        reason: '自动保存模式下返回不应弹确认框');
    expect(find.byType(EditPage), findsNothing, reason: '应直接离开编辑页');
  });

  testWidgets('EditPage 无修改时返回不弹确认框', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => EditPage()),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    Navigator.of(tester.element(find.byType(EditPage))).maybePop();
    await tester.pumpAndSettle();

    expect(find.text('保存这篇日记？'), findsNothing,
        reason: '没有修改时返回应直接离开');
    expect(find.byType(EditPage), findsNothing);
  });
}
