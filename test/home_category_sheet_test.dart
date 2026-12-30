import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/pages/home_page.dart';
import 'package:jingernote/theme/app_theme.dart';

void main() {
  group('快捷分类数量策略', () {
    test('分类少时全部铺开', () {
      const cats = ['全部', '生活', '技术'];
      expect(quickCategories(cats), cats);
      expect(quickCategories(cats), isNot(same(cats)),
          reason: '返回副本，避免调用方改动原列表');
    });

    test('分类多时只留前四个，其余收进弹层', () {
      final cats = ['全部', '生活', '技术', '读书', '工作', '灵感'];
      expect(quickCategories(cats), ['全部', '生活', '技术', '读书']);
      expect(quickCategories(cats).length, quickCategoryLimit);
    });
  });

  group('完整分类弹层', () {
    const categories = [
      '全部',
      '默认',
      '生活',
      '技术',
      '读书',
      '工作',
      '灵感',
      '旅行',
      '财务',
      '健康',
      '待整理',
      '归档',
    ];

    Widget buildSheet({
      required List<String> categories,
      String selected = '全部',
      ValueChanged<String>? onSelected,
      VoidCallback? onCreate,
      ValueChanged<String>? onDelete,
    }) {
      return MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: CategorySheet(
            categories: categories,
            selected: selected,
            onSelected: onSelected ?? (_) {},
            onCreate: onCreate ?? () {},
            onDelete: onDelete ?? (_) {},
          ),
        ),
      );
    }

    testWidgets('分类再多也能一次看全', (tester) async {
      await tester.pumpWidget(buildSheet(categories: categories));
      for (final category in categories) {
        expect(find.text(category), findsOneWidget,
            reason: '弹层应展示全部分类：$category');
      }
    });

    testWidgets('点分类回传所选名称', (tester) async {
      String? picked;
      await tester.pumpWidget(buildSheet(
        categories: categories,
        onSelected: (c) => picked = c,
      ));
      await tester.tap(find.text('技术'));
      await tester.pumpAndSettle();
      expect(picked, '技术');
    });

    testWidgets('新建文件夹入口可点击', (tester) async {
      var created = false;
      await tester.pumpWidget(buildSheet(
        categories: categories,
        onCreate: () => created = true,
      ));
      await tester.tap(find.text('新建文件夹'));
      await tester.pumpAndSettle();
      expect(created, isTrue);
    });

    testWidgets('长按普通文件夹触发删除，长按「默认」不会', (tester) async {
      final deleted = <String>[];
      await tester.pumpWidget(buildSheet(
        categories: categories,
        onDelete: deleted.add,
      ));

      await tester.longPress(find.text('工作'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('默认'));
      await tester.pumpAndSettle();

      expect(deleted, ['工作']);
    });
  });

  group('首页布局守卫（源码级）', () {
    late String source;

    setUp(() {
      source = File('lib/pages/home_page.dart').readAsStringSync();
    });

    test('主操作是普通 FAB，不再是窄屏 extended FAB', () {
      expect(source.contains('FloatingActionButton.extended'), isFalse,
          reason: 'M3 规范：图标语义明确时用普通 FAB，extended 适合大屏');
      expect(source.contains('floatingActionButton: FloatingActionButton('),
          isTrue);
      expect(source.contains("tooltip: '写日记'"), isTrue);
    });

    test('新建文件夹不再混进滚动 chips，改为固定入口 + 弹层', () {
      expect(source.contains('ActionChip('), isFalse,
          reason: '「新建文件夹」是操作，不应混在筛选 chips 里');
      expect(source.contains("tooltip: '全部文件夹'"), isTrue,
          reason: '行尾应有固定的全部文件夹入口');
      expect(source.contains('ChoiceChip('), isFalse,
          reason: '分类筛选改为无框文字 Tab，不再用灰框 ChoiceChip');
      expect(source.contains('ColoredBox(color: scheme.primary)'), isTrue,
          reason: '文字 Tab 选中应有底部短横条');
      expect(source.contains('showModalBottomSheet<String>'), isTrue);
      expect(source.contains('FilledButton.tonalIcon('), isTrue,
          reason: '弹层内应提供新建文件夹入口');
    });
  });
}
