import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/pages/settings_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'helpers/mock_path_provider.dart';

void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory tempData;

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_about_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_about_home_');
    tempData = Directory.systemTemp.createTempSync('jn_about_data_');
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

  testWidgets('关于区块显示作者 jinger 与可点击的 GitHub 账号链接',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      home: SettingsPage(urlLauncher: (uri) async {
        opened = uri;
        return true;
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('关于'), findsOneWidget);
    expect(find.text('作者'), findsOneWidget);
    expect(find.text('jinger'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('github.com/hubojing'), findsOneWidget);

    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    expect(opened?.toString(), 'https://github.com/hubojing');
  });
}
