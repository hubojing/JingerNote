import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/pages/home_page.dart';
import 'package:jingernote/pages/main_shell.dart';
import 'package:jingernote/pages/sync_center_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'helpers/mock_path_provider.dart';

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory tempData;

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_nav_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_nav_home_');
    tempData = Directory.systemTemp.createTempSync('jn_nav_data_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    File('${tempHome.path}/config.json').writeAsStringSync(
      '{"data_directory": "${tempData.path.replaceAll('\\', '\\\\')}"}',
    );
    DiaryService.resetForTest(rootDirectory: tempData.path);
  });

  tearDown(() {
    Directory.current = origDir;
  });

  Future<void> settleIO(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future.delayed(const Duration(seconds: 3));
    });
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pumpFrames(WidgetTester tester, [int times = 10]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('日历纯逻辑', () {
    test('按日期聚合日记', () {
      final a = Diary(id: 1, uuid: 'a', title: 'A', content: '', date: '2026-12-24');
      final b = Diary(id: 2, uuid: 'b', title: 'B', content: '', date: '2026-12-24');
      final c = Diary(id: 3, uuid: 'c', title: 'C', content: '', date: '2026-12-20');
      final grouped = groupDiariesByDate([a, b, c]);
      expect(grouped['2026-12-24']?.length, 2);
      expect(grouped['2026-12-20']?.length, 1);
    });

    test('生成月历格子，周一为第一列且天数正确', () {
      final cells = calendarCells(2026, 12);
      // 2026-12-01 是周二 → 前导 1 个空格；12 月共 31 天
      expect(cells.first, isNull);
      expect(cells.whereType<DateTime>().length, 31);
      expect(cells.whereType<DateTime>().first, DateTime(2026, 12, 1));
    });

    test('日期 key 补零', () {
      expect(dateKey(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });

  group('导航结构', () {
    testWidgets('窄屏底部为日记/分类/我的，没有同步与搜索栏', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await settleIO(tester);

      final nav = find.byType(NavigationBar);
      expect(nav, findsOneWidget);
      expect(
        find.descendant(of: nav, matching: find.text('日记')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: nav, matching: find.text('分类')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: nav, matching: find.text('我的')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: nav, matching: find.text('同步')),
        findsNothing,
      );
      expect(
        find.descendant(of: nav, matching: find.text('搜索')),
        findsNothing,
      );
      tester.view.reset();
    });

    testWidgets('「我的」顶部有同步中心入口，点开进入同步页', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await settleIO(tester);

      final nav = find.byType(NavigationBar);
      await tester.tap(find.descendant(of: nav, matching: find.text('我的')));
      await pumpFrames(tester);

      expect(find.text('同步中心'), findsOneWidget);
      await tester.tap(find.text('同步中心'));
      await pumpFrames(tester);
      expect(find.byType(SyncCenterPage), findsOneWidget,
          reason: '同步中心页面应正常打开');
      tester.view.reset();
    });

    testWidgets('宽屏 NavigationRail 为日记/分类/我的', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await settleIO(tester);

      final rail = find.byType(NavigationRail);
      expect(rail, findsOneWidget);
      expect(
          find.descendant(of: rail, matching: find.text('分类')), findsOneWidget);
      expect(
          find.descendant(of: rail, matching: find.text('同步')), findsNothing);
      tester.view.reset();
    });

    testWidgets('列表/日历切换在顶栏图标，不单独占一行', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await settleIO(tester);

      final toggle = find.byTooltip('日历视图');
      expect(toggle, findsOneWidget);
      expect(
        find.ancestor(of: toggle, matching: find.byType(AppBar)),
        findsOneWidget,
        reason: '视图切换应集成在 AppBar 内，不单占一行',
      );
      // 右上角就地搜索仍在
      expect(find.byTooltip('搜索'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byTooltip('列表视图'), findsOneWidget);
      expect(find.byTooltip('上个月'), findsOneWidget);
      expect(find.byTooltip('下个月'), findsOneWidget);

      await tester.tap(find.byTooltip('列表视图'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byTooltip('日历视图'), findsOneWidget);
      tester.view.reset();
    });

    testWidgets('通栏列表层次：无圆角卡片、行间缩进分隔线、文字 Tab 筛选',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      await tester.runAsync(() async {
        await DiaryService.addDiary(Diary(
          id: 1,
          uuid: 'flat-1',
          title: '第一篇',
          content: '',
          date: '2026-12-24',
          category: '生活',
        ));
        await DiaryService.addDiary(Diary(
          id: 2,
          uuid: 'flat-2',
          title: '第二篇',
          content: '',
          date: '2026-12-20',
          category: '技术',
        ));
      });
      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await settleIO(tester);

      // 分类筛选改为无框文字 Tab，不再有灰框 ChoiceChip。
      expect(find.byType(ChoiceChip), findsNothing);
      // 列表行无圆角卡片，层次靠缩进分隔线而非色块。
      expect(
        find.byWidgetPredicate((w) =>
            w is Card &&
            w.shape is RoundedRectangleBorder &&
            (w.shape as RoundedRectangleBorder).borderRadius !=
                BorderRadius.zero),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
            (w) => w is Divider && w.indent == 16 && w.endIndent == 0),
        findsWidgets,
        reason: '日记行之间应有与标题对齐的缩进分隔线',
      );
      expect(find.text('第一篇'), findsOneWidget);
      expect(find.text('第二篇'), findsOneWidget);

      // 文字 Tab「生活」可点击筛选。
      final lifeTab = find.widgetWithText(InkWell, '生活');
      expect(lifeTab, findsOneWidget);
      await tester.tap(lifeTab);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('第一篇'), findsOneWidget);
      expect(find.text('第二篇'), findsNothing);
      tester.view.reset();
    });
  });
}
