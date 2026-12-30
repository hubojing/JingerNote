import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/pages/categories_page.dart';
import 'package:jingernote/theme/app_theme.dart';

Diary _diary(int i, String title, String category,
        {String date = '2026-12-26'}) =>
    Diary(
      id: i,
      uuid: 'u$i',
      title: title,
      content: '内容 $i',
      date: date,
      updatedAt: '2026-12-26T10:00:00',
      category: category,
    );

void main() {
  late List<Diary> diaries;
  late List<String> categories;

  setUp(() {
    diaries = [
      _diary(1, '默认日记', '默认'),
      _diary(2, '爬山', '生活', date: '2026-12-24'),
      _diary(3, '做饭', '生活', date: '2026-12-20'),
      _diary(4, 'Flutter 笔记', '技术'),
    ];
    categories = ['默认', '生活', '技术', '读书'];
  });

  group('分类纯逻辑', () {
    test('统计每个分类的日记篇数，空分类也有 0', () {
      final counts = categoryCounts(diaries);
      expect(counts['默认'], 1);
      expect(counts['生活'], 2);
      expect(counts['技术'], 1);
      expect(counts['读书'], isNull);
      expect(categoryCounts([_diary(9, '空类', '')])['默认'], 1);
    });

    test('合并持久化分类与日记实际使用的分类，默认在前且去重排序', () {
      final effective = effectiveCategories(
        ['默认', '生活', '读书', '  '],
        [...diaries, _diary(5, '旅行', '旅行')],
      );
      expect(effective.first, '默认');
      expect(effective.toSet().length, effective.length, reason: '不应重复');
      expect(effective, containsAll(['生活', '技术', '读书', '旅行']));
      final sorted = effective.sublist(1)..sort();
      expect(effective.sublist(1), sorted, reason: '默认之外的分类应有序');
    });

    test('移动日记只改目标类别、不修改原列表且保持 updatedAt', () {
      final moved = moveDiariesToCategory(diaries, ['u2', 'u3'], '技术');
      expect(moved.where((d) => d.category == '生活'), isEmpty);
      expect(moved.firstWhere((d) => d.uuid == 'u2').category, '技术');
      expect(moved.firstWhere((d) => d.uuid == 'u2').updatedAt,
          diaries[1].updatedAt);
      expect(diaries[1].category, '生活', reason: '入参不可被修改');
      expect(moved.length, diaries.length);
    });
  });

  Widget buildPage() => MaterialApp(
        theme: AppTheme.light,
        home: CategoriesPage(
          diariesOverride: diaries,
          categoriesOverride: categories,
        ),
      );

  group('分类总览页', () {
    testWidgets('展示全部分类与篇数', (tester) async {
      await tester.pumpWidget(buildPage());
      expect(find.text('分类'), findsOneWidget);
      for (final c in categories) {
        expect(find.text(c), findsOneWidget);
      }
      expect(find.text('2 篇日记'), findsOneWidget);
      expect(find.text('0 篇日记'), findsOneWidget);
    });

    testWidgets('默认文件夹不显示删除按钮，其它分类显示', (tester) async {
      await tester.pumpWidget(buildPage());
      final defaultTile = find.ancestor(
        of: find.text('默认'),
        matching: find.byType(ListTile),
      );
      final lifeTile = find.ancestor(
        of: find.text('生活'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(
            of: defaultTile, matching: find.byTooltip('删除文件夹')),
        findsNothing,
      );
      expect(
        find.descendant(of: lifeTile, matching: find.byTooltip('删除文件夹')),
        findsOneWidget,
      );
    });

    testWidgets('删除普通分类需二次确认，取消则不触发', (tester) async {
      await tester.pumpWidget(buildPage());
      final lifeTile = find.ancestor(
        of: find.text('生活'),
        matching: find.byType(ListTile),
      );
      await tester.tap(find.descendant(
          of: lifeTile, matching: find.byTooltip('删除文件夹')));
      await tester.pumpAndSettle();
      expect(find.text('删除文件夹「生活」？'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(find.text('生活'), findsOneWidget);
    });

    testWidgets('点分类进入整理页，只显示该分类的日记', (tester) async {
      await tester.pumpWidget(buildPage());
      await tester.tap(find.text('生活'));
      await tester.pumpAndSettle();
      expect(find.text('爬山'), findsOneWidget);
      expect(find.text('做饭'), findsOneWidget);
      expect(find.text('Flutter 笔记'), findsNothing);
    });
  });

  group('分类内批量移动', () {
    testWidgets('全选后移动到目标文件夹，回调收到全部选中日记', (tester) async {
      final moved = <Diary>[];
      String? target;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: CategoryOrganizePage(
          category: '生活',
          diaries: diaries,
          categories: categories,
          onMove: (items, t) async {
            moved.addAll(items);
            target = t;
          },
        ),
      ));

      await tester.tap(find.byTooltip('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 篇'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, '移动到'));
      await tester.pumpAndSettle();
      expect(find.text('移动到文件夹'), findsOneWidget);
      // 当前分类「生活」不出现在目标列表里
      expect(find.widgetWithText(SimpleDialogOption, '生活'), findsNothing);

      await tester.tap(find.widgetWithText(SimpleDialogOption, '技术'));
      await tester.pumpAndSettle();

      expect(target, '技术');
      expect(moved.map((d) => d.uuid).toSet(), {'u2', 'u3'});
      expect(find.text('已移动 2 篇到「技术」'), findsOneWidget);
    });

    testWidgets('单篇快速移动只提交该篇日记', (tester) async {
      final moved = <Diary>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: CategoryOrganizePage(
          category: '生活',
          diaries: diaries,
          categories: categories,
          onMove: (items, t) async => moved.addAll(items),
        ),
      ));

      final firstRow = find.ancestor(
        of: find.text('爬山'),
        matching: find.byType(Card),
      );
      await tester.tap(find.descendant(
          of: firstRow, matching: find.byTooltip('移动到')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SimpleDialogOption, '读书'));
      await tester.pumpAndSettle();

      expect(moved.length, 1);
      expect(moved.single.uuid, 'u2');
      expect(find.text('已移动 1 篇到「读书」'), findsOneWidget);
    });

    testWidgets('点日记行直接打开查看，而非切换勾选', (tester) async {
      Diary? opened;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: CategoryOrganizePage(
          category: '生活',
          diaries: diaries,
          categories: categories,
          onOpenDiary: (d) => opened = d,
        ),
      ));

      await tester.tap(find.text('爬山'));
      await tester.pump();

      expect(opened?.uuid, 'u2');
      expect(find.text('已选 1 篇'), findsNothing,
          reason: '点行应打开查看，不应进入批量选择态');
    });

    testWidgets('勾选或长按进入批量选择态后，点行切换勾选而非打开', (tester) async {
      final opened = <Diary>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: CategoryOrganizePage(
          category: '生活',
          diaries: diaries,
          categories: categories,
          onOpenDiary: opened.add,
        ),
      ));

      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(find.text('已选 1 篇'), findsOneWidget);

      await tester.tap(find.text('做饭'));
      await tester.pump();
      expect(find.text('已选 2 篇'), findsOneWidget);
      expect(opened, isEmpty);

      await tester.tap(find.text('爬山'));
      await tester.pump();
      expect(find.text('已选 1 篇'), findsOneWidget);
      expect(opened, isEmpty);
    });

    testWidgets('未注入回调时点行默认 push 编辑页', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: CategoryOrganizePage(
          category: '生活',
          diaries: diaries,
          categories: categories,
        ),
      ));

      await tester.tap(find.text('爬山'));
      await tester.pumpAndSettle();

      expect(find.text('请输入标题'), findsOneWidget,
          reason: '应打开编辑页查看该日记');
    });
  });
}
