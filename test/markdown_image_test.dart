import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/markdown_view.dart';
import 'package:path/path.dart' as p;

/// Markdown 预览中图片引用解析的单元测试。
/// 覆盖粘贴图片写入的相对路径能否被正确还原成绝对路径。
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('jn_md_');
    Directory(p.join(root.path, 'images')).createSync(recursive: true);
    File(p.join(root.path, 'images', 'a.png')).writeAsBytesSync([1]);
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('相对路径基于数据目录解析为绝对路径', () {
    final ref = resolveMarkdownImage(Uri.parse('images/a.png'), root: root.path);

    expect(ref.kind, MarkdownImageKind.localFile);
    expect(ref.target, p.normalize(p.join(root.path, 'images', 'a.png')));
  });

  test('http/https 图片走网络加载', () {
    for (final url in ['http://x.com/a.png', 'https://x.com/a.png']) {
      final ref = resolveMarkdownImage(Uri.parse(url));
      expect(ref.kind, MarkdownImageKind.network);
      expect(ref.target, url);
    }
  });

  test('data URI（Web 端 Base64 图片）走网络加载', () {
    final ref =
        resolveMarkdownImage(Uri.parse('data:image/png;base64,aGVsbG8='));
    expect(ref.kind, MarkdownImageKind.network);
  });

  test('file:// 绝对路径直接使用，不再拼接数据目录', () {
    final abs = p.join(root.path, 'images', 'a.png');
    final ref = resolveMarkdownImage(Uri.file(abs), root: root.path);

    expect(ref.kind, MarkdownImageKind.localFile);
    expect(ref.target, abs);
  });

  test('Windows 盘符绝对路径（被 Uri 误当成 scheme）也能解析', () {
    final abs = p.join(root.path, 'images', 'a.png');
    // Markdown 里直接写 C:\...\a.png 时，Uri.parse 会把 "c" 当作 scheme
    final ref = resolveMarkdownImage(Uri.parse(abs), root: root.path);

    expect(ref.kind, MarkdownImageKind.localFile,
        reason: 'Windows 盘符路径不能被误判成网络协议');
    expect(p.equals(ref.target!, abs), isTrue);
  }, skip: !Platform.isWindows);

  test('文件名含空格（URI 转义为 %20）能正确还原', () {
    File(p.join(root.path, 'images', 'my pic.png')).writeAsBytesSync([1]);

    final ref = resolveMarkdownImage(
      Uri.parse('images/my%20pic.png'),
      root: root.path,
    );

    expect(ref.kind, MarkdownImageKind.localFile);
    expect(ref.target, endsWith('my pic.png'));
  });

  test('绝对路径不做 existsSync 预判，交给 Image.file 加载老版相册图片', () {
    final abs = p.join(root.path, 'images', 'missing_abs.png');
    final ref = resolveMarkdownImage(
      Uri.file(abs),
      root: root.path,
      fileExists: (_) => false,
    );
    expect(ref.kind, MarkdownImageKind.localFile,
        reason: '老版正文里的绝对路径由 Image.file 实际加载，不应被预判隐藏');
    expect(ref.target, abs);
  });

  test('含短横线的文件名严格按原名完全匹配，不做任何模糊改写', () {
    File(p.join(root.path, 'images', 'IMG-2026-12-29.png'))
        .writeAsBytesSync([3]);

    final exact = resolveMarkdownImage(
      Uri.parse('images/IMG-2026-12-29.png'),
      root: root.path,
    );
    expect(exact.kind, MarkdownImageKind.localFile);
    expect(exact.target,
        p.normalize(p.join(root.path, 'images', 'IMG-2026-12-29.png')));

    final different = resolveMarkdownImage(
      Uri.parse('images/IMG_2026_12_29.png'),
      root: root.path,
    );
    expect(different.kind, MarkdownImageKind.unresolved,
        reason: '文件名不同就是找不到，不猜测、不模糊匹配');
  });

  test('文件不存在时返回 unresolved，不让预览崩溃', () {
    final ref = resolveMarkdownImage(
      Uri.parse('images/missing.png'),
      root: root.path,
    );
    expect(ref.kind, MarkdownImageKind.unresolved);
  });

  test('Web 平台的本地路径解析为 unresolved', () {
    final ref = resolveMarkdownImage(
      Uri.parse('images/a.png'),
      root: root.path,
      isWeb: true,
    );
    expect(ref.kind, MarkdownImageKind.unresolved);
  });

  test('未初始化数据目录（root 为 null）时不抛异常', () {
    final ref = resolveMarkdownImage(Uri.parse('images/a.png'));
    expect(ref.kind, MarkdownImageKind.unresolved);
  });

  test('切换数据目录后，同一相对路径解析到新目录', () {
    final newRoot = Directory.systemTemp.createTempSync('jn_md_new_');
    Directory(p.join(newRoot.path, 'images')).createSync(recursive: true);
    File(p.join(newRoot.path, 'images', 'a.png')).writeAsBytesSync([2]);

    final ref =
        resolveMarkdownImage(Uri.parse('images/a.png'), root: newRoot.path);

    expect(ref.target, p.normalize(p.join(newRoot.path, 'images', 'a.png')),
        reason: '相对路径的意义就在于跟着数据目录走');
    newRoot.deleteSync(recursive: true);
  });

  test('空路径返回 unresolved', () {
    final ref = resolveMarkdownImage(Uri.parse(''), root: root.path);
    expect(ref.kind, MarkdownImageKind.unresolved);
  });

  group('baseRel（每篇日记一个文件夹）', () {
    test('相对路径基于 root/<baseRel> 解析（日记文件夹内的图片）', () {
      const diaryFolder = '第一篇日记_abcd-1234';
      Directory(p.join(root.path, 'diaries', diaryFolder, 'images'))
          .createSync(recursive: true);
      File(p.join(root.path, 'diaries', diaryFolder, 'images', 'a.png'))
          .writeAsBytesSync([1]);

      final ref = resolveMarkdownImage(
        Uri.parse('images/a.png'),
        root: root.path,
        baseRel: 'diaries/$diaryFolder',
      );

      expect(ref.kind, MarkdownImageKind.localFile);
      expect(
        ref.target,
        p.normalize(
            p.join(root.path, 'diaries', diaryFolder, 'images', 'a.png')),
      );
    });

    test('日记文件夹找不到时回退到数据根旧图库（兼容 v1 图片）', () {
      final ref = resolveMarkdownImage(
        Uri.parse('images/a.png'),
        root: root.path,
        baseRel: 'diaries/missing_folder',
      );

      expect(ref.kind, MarkdownImageKind.localFile);
      expect(ref.target, p.normalize(p.join(root.path, 'images', 'a.png')));
    });

    test('baseRel 为 null 时保持旧行为（解析到数据根）', () {
      final ref = resolveMarkdownImage(
        Uri.parse('images/a.png'),
        root: root.path,
      );
      expect(ref.target, p.normalize(p.join(root.path, 'images', 'a.png')));
    });

    test('SAF 根 + baseRel：target 为 diaries/<folder>/images/xxx 相对串', () {
      const safRoot =
          'content://com.android.externalstorage.documents/tree/primary:JingerNote';
      final ref = resolveMarkdownImage(
        Uri.parse('images/a.png'),
        root: safRoot,
        rootIsSaf: true,
        baseRel: 'diaries/第一篇日记_abcd-1234',
      );
      expect(ref.kind, MarkdownImageKind.localFile);
      expect(ref.target, 'diaries/第一篇日记_abcd-1234/images/a.png');
    });
  });

  group('SAF 根（content:// tree URI）', () {
    const safRoot =
        'content://com.android.externalstorage.documents/tree/primary:JingerNote';

    test('相对图片路径不经 path.join，直接作为相对 target', () {
      final ref = resolveMarkdownImage(
        Uri.parse('images/a.png'),
        root: safRoot,
        rootIsSaf: true,
      );
      expect(ref.kind, MarkdownImageKind.localFile);
      expect(ref.target, 'images/a.png');
    });

    test('rootIsSaf 时跳过 File.existsSync 校验（由上层异步读取校验）', () {
      // SAF 分支不应再用 File.existsSync 判断，因此即使文件实际不存在也返回 localFile，
      // 真正的存在性由 FutureBuilder 读字节失败来兜底（避免误判 unresolved）。
      final ref = resolveMarkdownImage(
        Uri.parse('images/missing.png'),
        root: safRoot,
        rootIsSaf: true,
      );
      expect(ref.kind, MarkdownImageKind.localFile);
      expect(ref.target, 'images/missing.png');
    });
  });
}
