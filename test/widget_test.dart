import 'package:flutter_test/flutter_test.dart';

import 'package:jingernote/main.dart';

void main() {
  testWidgets('App smoke test - 能正常启动并显示标题', (WidgetTester tester) async {
    await tester.pumpWidget(const JingerNoteApp());

    expect(find.text('JingerNote'), findsOneWidget);
  });
}
