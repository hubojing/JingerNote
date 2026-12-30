import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/data_io.dart';

void main() {
  test('isDirectoryWritable 可写目录返回 true', () async {
    final dir = Directory.systemTemp.createTempSync('jn_writable').path;
    expect(await isDirectoryWritable(dir), isTrue);
  });

  test('isDirectoryWritable 不可写路径返回 false（不抛异常）', () async {
    final bad = Platform.isWindows
        ? r'Z:\jingernote_should_not_exist_xyz'
        : '/proc/jingernote_should_not_exist_xyz';
    expect(await isDirectoryWritable(bad), isFalse);
  });
}
