import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/pages/home_page.dart';

/// 回归测试：新建文件夹弹窗的「创建」按钮必须随输入实时可用。
/// 曾因 onChanged 只在有错误时 setState，导致按钮一直灰色点不动。
void main() {
  Widget buildDialog({List<String> existing = const []}) {
    return MaterialApp(
      home: Scaffold(
        body: NewCategoryDialog(existing: existing),
      ),
    );
  }

  /// 弹窗里唯一的 FilledButton（「创建」）。
  /// 注意：FilledButton.icon 返回的是私有子类，find.byType 匹配不到，
  /// 必须用 byWidgetPredicate 按父类型查找。
  Finder createButtonFinder() =>
      find.byWidgetPredicate((w) => w is FilledButton);

  FilledButton createButton(WidgetTester tester) =>
      tester.widget<FilledButton>(createButtonFinder());

  testWidgets('初始无输入时「创建」不可用', (tester) async {
    await tester.pumpWidget(buildDialog());
    expect(createButton(tester).enabled, isFalse);
  });

  testWidgets('输入名称后「创建」立即可用（按钮灰掉回归）', (tester) async {
    await tester.pumpWidget(buildDialog());
    expect(createButton(tester).enabled, isFalse);

    await tester.enterText(find.byType(TextField), '工作');
    await tester.pumpAndSettle();

    expect(createButton(tester).enabled, isTrue,
        reason: '输入非空名称后「创建」必须可点击');
  });

  testWidgets('清空输入后「创建」重新变灰', (tester) async {
    await tester.pumpWidget(buildDialog());
    await tester.enterText(find.byType(TextField), '工作');
    await tester.pumpAndSettle();
    expect(createButton(tester).enabled, isTrue);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.pumpAndSettle();
    expect(createButton(tester).enabled, isFalse,
        reason: '纯空格不算有效名称');
  });

  testWidgets('点「创建」返回去掉首尾空格的名称', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<String>(
                  context: context,
                  builder: (_) => const NewCategoryDialog(existing: []),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  旅行  ');
    await tester.pumpAndSettle();
    await tester.tap(createButtonFinder());
    await tester.pumpAndSettle();

    expect(result, '旅行');
  });

  testWidgets('重名时显示错误提示且不关闭弹窗', (tester) async {
    await tester.pumpWidget(buildDialog(existing: ['工作']));
    await tester.enterText(find.byType(TextField), '工作');
    await tester.pumpAndSettle();

    await tester.tap(createButtonFinder());
    await tester.pumpAndSettle();

    expect(find.text('该文件夹已存在'), findsOneWidget);
    expect(find.byType(NewCategoryDialog), findsOneWidget);
  });
}
