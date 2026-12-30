import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 回归测试：首页日记卡片只展示标题与元信息（日期/分类），不渲染正文预览。
/// 用源码守卫的方式确保正文预览逻辑不会被重新加回（完整 widget 测试在
/// 当前沙箱中因非空列表的 Dismissible 与测试框架交互会挂起，故改为源码级守卫）。
void main() {
  test('首页卡片不再渲染正文预览', () {
    final file = File('lib/pages/home_page.dart');
    final source = file.readAsStringSync();

    // 不应再调用任何正文预览渲染（_preview / _previewText）
    expect(source.contains('_preview('), isFalse,
        reason: '首页不应再调用 _preview 渲染正文');
    expect(source.contains('_previewText('), isFalse,
        reason: '不应存在 _previewText 预览函数');
    expect(source.contains('_preview(diary.content)'), isFalse);

    // 标题与元信息（日期）应仍在
    expect(source.contains('_formatDateShort(diary.date)'), isTrue,
        reason: '日期元信息应保留');
    expect(source.contains('diary.title'), isTrue,
        reason: '标题应保留');
  });

  test('首页日记列表为紧凑通栏行 + 缩进分隔线', () {
    final source = File('lib/pages/home_page.dart').readAsStringSync();
    expect(source.contains('EdgeInsets.symmetric(horizontal: 16, vertical: 11)'),
        isTrue,
        reason: '通栏行内边距应紧凑且左右对齐 16dp');
    expect(source.contains('indent: 16'), isTrue,
        reason: '行间分隔线应与标题左对齐');
    expect(source.contains('const Divider('), isTrue,
        reason: '列表层次应由 1px 分隔线提供，而非卡片间距');
    expect(source.contains('_buildDiaryGrid'), isFalse,
        reason: '宽屏也应保持通栏列表，不回退成圆角网格卡片');
  });
}
