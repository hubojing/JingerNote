import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/saf_storage.dart';
import 'package:jingernote/utils/storage_backend.dart';

void main() {
  group('isSafUri / backendForRoot', () {
    test('content:// 判定为 SAF，普通路径判定为 IO', () {
      expect(
        isSafUri(
          'content://com.android.externalstorage.documents/tree/primary:JingerNote',
        ),
        isTrue,
      );
      expect(isSafUri('/storage/emulated/0/JingerNote'), isFalse);
      expect(isSafUri(r'K:\JingerNote数据'), isFalse);
    });
    test('backendForRoot 选择正确后端类型', () {
      expect(backendForRoot('content://x'), isA<SafBackend>());
      expect(backendForRoot('/a/b'), isA<IoBackend>());
    });
  });

  group('IoBackend', () {
    late Directory dir;
    late IoBackend b;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('jn_iob_');
      b = IoBackend(dir.path);
    });
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    test('写读字符串与字节（自动建父目录）', () async {
      await b.writeString('a/b.txt', 'hello');
      expect(await b.readString('a/b.txt'), 'hello');
      await b.writeBytes('img.png', [1, 2, 3], mime: 'image/png');
      expect(await b.readBytes('img.png'), [1, 2, 3]);
    });
    test('exists / stat / list / delete', () async {
      await b.writeString('x.txt', '1');
      expect(await b.exists('x.txt'), isTrue);
      expect(await b.exists('nope.txt'), isFalse);
      final st = await b.stat('x.txt');
      expect(st?.exists, isTrue);
      expect(st?.isDir, isFalse);
      await b.createDir('sub');
      final entries = await b.list('');
      expect(entries.any((e) => e.name == 'x.txt'), isTrue);
      expect(entries.any((e) => e.name == 'sub' && e.isDir), isTrue);
      await b.delete('x.txt');
      expect(await b.exists('x.txt'), isFalse);
    });
  });

  group('SafStorage 参数透传', () {
    testWidgets('writeBytes 透传 treeUri/rel/mime/base64', (tester) async {
      final received = <MethodCall>[];
      final channel = MethodChannel('com.example.jingernote/saf');
      channel.setMockMethodCallHandler((call) {
        received.add(call);
        switch (call.method) {
          case 'safWrite':
            return Future.value(true);
          case 'safRead':
            return Future.value(base64Encode([1, 2, 3]));
          case 'safStat':
            return Future.value({
              'exists': true,
              'isDir': false,
              'size': 3,
              'lastModified': 0,
            });
          case 'safList':
            return Future.value([]);
          case 'safExists':
            return Future.value(true);
          case 'safMkdir':
            return Future.value(true);
          case 'safDelete':
            return Future.value(true);
          default:
            return Future.value(null);
        }
      });
      final saf = SafStorage('content://tree', channel);
      await saf.writeBytes('images/a.png', [1, 2, 3], mime: 'image/png');
      expect(received.single.method, 'safWrite');
      final args = received.single.arguments as Map;
      expect(args['treeUri'], 'content://tree');
      expect(args['rel'], 'images/a.png');
      expect(args['mime'], 'image/png');
      expect(base64Decode(args['data'] as String), [1, 2, 3]);

      final bytes = await saf.readBytes('images/a.png');
      expect(bytes, [1, 2, 3]);

      final stat = await saf.stat('images/a.png');
      expect(stat?.size, 3);

      channel.setMockMethodCallHandler(null);
    });
  });
}
