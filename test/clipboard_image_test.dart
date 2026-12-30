import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/clipboard_image.dart';
import 'package:path/path.dart' as p;
import 'package:super_clipboard/super_clipboard.dart';

/// 剪贴板粘贴图片功能的单元测试。
/// 原生剪贴板读取无法在 flutter test 中运行，因此测试的是与插件解耦的
/// 两块核心逻辑：格式挑选（pickImageCandidate）与落盘（saveImageBytesToDataDir）。
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('jn_clip_');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('saveImageBytesToDataDir', () {
    test('把字节写入 images/ 并返回相对路径的 Markdown 标记', () async {
      final md = await saveImageBytesToDataDir(
        Uint8List.fromList([1, 2, 3, 4]),
        'png',
        rootOverride: root.path,
      );

      expect(md, isNotNull);
      expect(md, startsWith('![Image](images/'));
      expect(md, endsWith('.png)'));

      final rel = RegExp(r'\((images/.+?)\)').firstMatch(md!)!.group(1)!;
      final file = File(p.join(root.path, rel));
      expect(file.existsSync(), isTrue, reason: '图片文件应真实落盘');
      expect(file.readAsBytesSync(), [1, 2, 3, 4]);
    });

    test('images/ 目录不存在时自动创建', () async {
      expect(Directory(p.join(root.path, 'images')).existsSync(), isFalse);

      await saveImageBytesToDataDir(
        Uint8List.fromList([9]),
        'png',
        rootOverride: root.path,
      );

      expect(Directory(p.join(root.path, 'images')).existsSync(), isTrue);
    });

    test('用相对路径而非绝对路径，保证换保存目录后图片仍能显示', () async {
      final md = await saveImageBytesToDataDir(
        Uint8List.fromList([1]),
        'png',
        rootOverride: root.path,
      );

      expect(md, isNot(contains(root.path)),
          reason: 'Markdown 里不能出现绝对路径，否则迁移目录后就失效了');
    });

    test('连续粘贴两张图不会重名覆盖', () async {
      final a = await saveImageBytesToDataDir(
        Uint8List.fromList([1]),
        'png',
        rootOverride: root.path,
      );
      final b = await saveImageBytesToDataDir(
        Uint8List.fromList([2]),
        'png',
        rootOverride: root.path,
      );

      expect(a, isNot(equals(b)));
      final files = Directory(p.join(root.path, 'images')).listSync();
      expect(files.length, 2);
    });

    test('按传入扩展名生成文件（jpg/gif 等）', () async {
      final md = await saveImageBytesToDataDir(
        Uint8List.fromList([1]),
        'jpg',
        rootOverride: root.path,
      );
      expect(md, endsWith('.jpg)'));
    });

    test('字节为空或 null 时返回 null，不产生空文件', () async {
      expect(
        await saveImageBytesToDataDir(null, 'png', rootOverride: root.path),
        isNull,
      );
      expect(
        await saveImageBytesToDataDir(
          Uint8List(0),
          'png',
          rootOverride: root.path,
        ),
        isNull,
      );
      expect(Directory(p.join(root.path, 'images')).existsSync(), isFalse);
    });

    test('传入 folder 时写入 diaries/<folder>/images/，引用仍是相对路径', () async {
      final folder = '第一篇日记_abcd-1234';
      final md = await saveImageBytesToDataDir(
        Uint8List.fromList([7, 8, 9]),
        'png',
        rootOverride: root.path,
        folder: folder,
      );

      expect(md, startsWith('![Image](images/'));
      final rel = RegExp(r'\((images/.+?)\)').firstMatch(md!)!.group(1)!;
      final file = File(
        p.join(root.path, 'diaries', folder, 'images', rel.split('/').last),
      );
      expect(file.existsSync(), isTrue,
          reason: '图片应落在该篇日记自己的文件夹里');
      expect(file.readAsBytesSync(), [7, 8, 9]);
      // 不污染共享图库目录
      expect(Directory(p.join(root.path, 'images')).existsSync(), isFalse);
    });
  });

  group('pickImageCandidate', () {
    test('剪贴板同时有多种格式时优先选 PNG', () {
      final picked = pickImageCandidate((_) => true);
      expect(picked?.ext, 'png');
    });

    test('只有 JPEG 时选 JPEG', () {
      final picked = pickImageCandidate((f) => f == Formats.jpeg);
      expect(picked?.ext, 'jpg');
    });

    test('没有任何图片格式（例如只复制了文本）时返回 null', () {
      final picked = pickImageCandidate((_) => false);
      expect(picked, isNull);
    });

    test('支持的格式覆盖 png/jpg/gif/webp/bmp', () {
      expect(
        imageCandidates.map((c) => c.ext).toList(),
        ['png', 'jpg', 'gif', 'webp', 'bmp'],
      );
    });
  });
}
