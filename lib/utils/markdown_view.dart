import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:path/path.dart' as path;

import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/storage_backend.dart';

/// Markdown 图片引用的解析结果类型。
enum MarkdownImageKind {
  /// 网络图片或 data URI，交给 Image.network 处理。
  network,

  /// 本地文件，[MarkdownImageRef.target] 为可直接读取的绝对路径或相对路径。
  localFile,

  /// 无法解析（Web 平台的本地路径、文件不存在等），渲染为占位空组件。
  unresolved,
}

class MarkdownImageRef {
  final MarkdownImageKind kind;
  final String? target;
  const MarkdownImageRef(this.kind, [this.target]);
}

/// 把 Markdown 里的图片 URI 还原成本地文件路径。
///
/// 需要处理几种 Windows 上的坑：
/// - `file:///C:/a.png` → 用 [Uri.toFilePath] 还原为 `C:\a.png`；
/// - `C:\a.png` 被 [Uri.parse] 误当成 scheme 为 `c` 的 URI，需要拼回盘符；
/// - 路径中的 `%20` 等转义要还原，否则带空格的文件名找不到。
///
/// [rootIsSaf] 为 true 时，[root] 是一个 SAF tree URI，相对路径不应经
/// [path.join] 拼接（会破坏 URI），直接作为相对 target 返回，存在性由上层
/// 异步读取校验（FutureBuilder 读字节失败即显示占位）。
String _toLocalPath(Uri uri) {
  try {
    if (uri.scheme == 'file') return uri.toFilePath();
    // 单字母 scheme 实际是 Windows 盘符
    if (uri.scheme.length == 1) {
      return Uri.decodeComponent('${uri.scheme.toUpperCase()}:${uri.path}');
    }
    return Uri.decodeComponent(uri.path);
  } catch (_) {
    return uri.path;
  }
}

/// 解析 Markdown 中的图片引用，纯逻辑、无 UI 依赖，便于单元测试。
///
/// - `http(s)://` 与 `data:` → [MarkdownImageKind.network]。
/// - Web 平台的本地路径 → [MarkdownImageKind.unresolved]（浏览器无文件系统）。
/// - 绝对路径直接使用；相对路径（如 `images/xxx.png`）基于 [root] 解析；
///   若提供了 [baseRel]（日记文件夹相对路径，如 `diaries/<folder>`），
///   相对路径优先基于 `root/<baseRel>` 解析（每篇日记的图片存于自己文件夹内）。
/// - 解析出的文件不存在 → [MarkdownImageKind.unresolved]，避免整段预览崩溃。
MarkdownImageRef resolveMarkdownImage(
  Uri uri, {
  String? root,
  String? baseRel,
  bool isWeb = false,
  bool rootIsSaf = false,
  bool Function(String path)? fileExists,
}) {
  final scheme = uri.scheme;
  if (scheme == 'http' || scheme == 'https' || scheme == 'data') {
    return MarkdownImageRef(MarkdownImageKind.network, uri.toString());
  }

  // Web 平台没有文件系统，本地图片不应出现（理论上均为 data URI）。
  if (isWeb) return const MarkdownImageRef(MarkdownImageKind.unresolved);

  var filePath = _toLocalPath(uri);
  if (filePath.isEmpty) {
    return const MarkdownImageRef(MarkdownImageKind.unresolved);
  }
  if (root != null && !path.isAbsolute(filePath)) {
    if (rootIsSaf) {
      // SAF 根：相对路径不经 path.join（避免破坏 URI）；存在性由上层异步校验。
      final rel = baseRel != null
          ? '$baseRel/${filePath.replaceAll('\\', '/')}'
          : filePath;
      return MarkdownImageRef(MarkdownImageKind.localFile, rel);
    }
    // IO 根：优先基于日记文件夹（baseRel）解析；找不到时回退到数据根，
    // 兼容 v1 旧格式「根 images/ 共享图库」的日记，避免老图片突然消失。
    final exists = fileExists ?? (p) => File(p).existsSync();
    final candidates = <String>[
      if (baseRel != null) path.join(root, baseRel, filePath),
      path.join(root, filePath),
    ];
    for (final candidate in candidates) {
      final normalized = path.normalize(candidate);
      if (exists(normalized)) {
        return MarkdownImageRef(MarkdownImageKind.localFile, normalized);
      }
    }
    return const MarkdownImageRef(MarkdownImageKind.unresolved);
  }
  filePath = path.normalize(filePath);

  // 老版把相册选图的绝对路径直接写进正文（![Image](<image.path>)），
  // 并由 Image.file 直接加载。这里不做 existsSync 预判，避免 Android
  // 作用域存储下 existsSync 误判为不存在而把老图片静默隐藏。
  if (path.isAbsolute(filePath)) {
    return MarkdownImageRef(MarkdownImageKind.localFile, filePath);
  }

  final exists = fileExists ?? (p) => File(p).existsSync();
  if (exists(filePath)) {
    return MarkdownImageRef(MarkdownImageKind.localFile, filePath);
  }
  return const MarkdownImageRef(MarkdownImageKind.unresolved);
}

/// 统一构建支持本地图片的 Markdown 预览。
/// [imageBase] 为当前日记的文件夹名（数据根 `diaries/` 下），用于把正文里
/// `images/xxx.png` 相对引用解析到该篇日记自己的图片目录；为 null 时解析到数据根。
Widget buildAppMarkdown(BuildContext context, String data, {String? imageBase}) {
  final root = DiaryService.cachedRootDirectory;
  final rootIsSaf = root != null && isSafUri(root);
  final baseRel = imageBase != null ? 'diaries/$imageBase' : null;
  return MarkdownBody(
    data: data,
    imageBuilder: (uri, title, alt) {
      final ref = resolveMarkdownImage(
        uri,
        root: root,
        baseRel: baseRel,
        isWeb: kIsWeb,
        rootIsSaf: rootIsSaf,
      );
      switch (ref.kind) {
        case MarkdownImageKind.network:
          final target = ref.target!;
          if (target.startsWith('data:')) {
            // 老版 Web/导入日记把图片以 base64 data URI 内嵌，Image.network 不支持。
            return _dataUriImage(context, target);
          }
          return Image.network(
            target,
            errorBuilder: (ctx, _, __) =>
                _missingImagePlaceholder(ctx, uri.toString()),
          );
        case MarkdownImageKind.localFile:
          if (rootIsSaf) {
            // SAF 根下的图片不能用 Image.file（无文件系统路径），需读字节显示。
            // 优先日记文件夹，失败时回退数据根（兼容 v1 共享图库）。
            return _safImage(
              context,
              root,
              [
                ref.target!,
                if (baseRel != null) uri.path.replaceAll('\\', '/'),
              ],
            );
          }
          return Image.file(
            File(ref.target!),
            errorBuilder: (ctx, _, __) =>
                _missingImagePlaceholder(ctx, uri.toString()),
          );
        case MarkdownImageKind.unresolved:
          return _missingImagePlaceholder(context, uri.toString());
      }
    },
  );
}

/// 从 SAF 文档树异步读取图片字节并以 MemoryImage 显示；逐个尝试候选相对路径。
Widget _safImage(BuildContext context, String root, List<String> rels) {
  final candidates = rels.toSet().toList();
  return FutureBuilder<Uint8List?>(
    future: _readFirstAvailableImage(root, candidates),
    builder: (ctx, snap) {
      if (snap.hasData) return Image.memory(snap.data!);
      if (snap.connectionState == ConnectionState.waiting) {
        return const SizedBox(
          width: 40,
          height: 40,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      return _missingImagePlaceholder(ctx, candidates.join(' / '));
    },
  );
}

Future<Uint8List?> _readFirstAvailableImage(
    String root, List<String> rels) async {
  final backend = backendForRoot(root);
  for (final rel in rels) {
    try {
      final bytes = await backend.readBytes(rel);
      if (bytes.isNotEmpty) return bytes;
    } catch (_) {}
  }
  return null;
}

/// 解码老版日记里内嵌的 base64 data URI 图片。
Widget _dataUriImage(BuildContext context, String uri) {
  final comma = uri.indexOf(',');
  if (comma < 0 || !uri.substring(0, comma).contains(';base64')) {
    return _missingImagePlaceholder(context, uri);
  }
  try {
    return Image.memory(base64Decode(uri.substring(comma + 1)));
  } catch (_) {
    return _missingImagePlaceholder(context, uri);
  }
}

/// 图片找不到时给出可见提示，而不是静默渲染成空白，便于排查路径或授权问题。
Widget _missingImagePlaceholder(BuildContext context, String ref) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    margin: const EdgeInsets.symmetric(vertical: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: scheme.onSurface.withOpacity(0.06),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.broken_image_outlined, size: 18,
            color: scheme.onSurfaceVariant),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(
            '图片未找到：$ref',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}
