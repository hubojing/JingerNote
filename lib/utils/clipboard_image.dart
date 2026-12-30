import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:super_clipboard/super_clipboard.dart';

import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/storage_backend.dart';

/// 候选图片格式，按优先级排列。PNG 优先，体积小且无损。
const List<ImageCandidate> imageCandidates = [
  ImageCandidate(Formats.png, 'png'),
  ImageCandidate(Formats.jpeg, 'jpg'),
  ImageCandidate(Formats.gif, 'gif'),
  ImageCandidate(Formats.webp, 'webp'),
  ImageCandidate(Formats.bmp, 'bmp'),
];

@visibleForTesting
class ImageCandidate {
  final FileFormat format;
  final String ext;
  const ImageCandidate(this.format, this.ext);
}

/// 一次剪贴板读取的结果：图片优先于纯文本。
class ClipboardPastePayload {
  final Uint8List? imageBytes;
  final String? imageExt;
  final String? text;

  const ClipboardPastePayload({this.imageBytes, this.imageExt, this.text});

  bool get hasImage => imageBytes != null && imageBytes!.isNotEmpty;
  bool get hasText => text != null && text!.isNotEmpty;
}

/// 把剪贴板读到的图片字节写入数据目录，返回 Markdown 图片标记。
///
/// - [folder] 非空时写入 `diaries/<folder>/images/`（每篇日记一个文件夹），
///   否则写入根 `images/`（兼容旧调用/旧数据）。
/// - 与剪贴板/原生插件解耦，便于单元测试：
///   - 目录不存在时自动创建（由后端处理）；
///   - 文件名用 UUID，避免重名覆盖；
///   - 返回相对路径标记，保证数据目录整体迁移/导出后图片仍可访问。
///
/// 写入走 [DiaryService] 当前数据根对应的存储后端（IO 或 SAF），
/// 因此「更改保存目录」到任意文件夹后图片仍能正确落盘。
/// [rootOverride] 仅供测试注入临时根目录。
Future<String?> saveImageBytesToDataDir(
  Uint8List? bytes,
  String ext, {
  String? rootOverride,
  String? folder,
}) async {
  if (bytes == null || bytes.isEmpty) return null;

  final backend = rootOverride != null
      ? IoBackend(rootOverride)
      : backendForRoot(await DiaryService.getRootDirectory());
  final fileName = '${Diary.generateUuid()}.$ext';
  final rel = folder != null ? 'diaries/$folder/images/$fileName' : 'images/$fileName';
  await backend.writeBytes(rel, bytes, mime: guessMime(fileName));

  // 使用相对路径，保证数据目录整体迁移/导出时图片仍可访问。
  return '![Image](images/$fileName)';
}

/// 按优先级挑选剪贴板中可用的图片格式。[canProvide] 由调用方注入，
/// 生产环境传 `reader.canProvide`，测试时可传桩函数。
@visibleForTesting
ImageCandidate? pickImageCandidate(bool Function(FileFormat) canProvide) {
  for (final candidate in imageCandidates) {
    if (canProvide(candidate.format)) return candidate;
  }
  return null;
}

/// 从 [reader] 读取剪贴板内容：优先图片，其次纯文本。
/// [readBytes] 可注入以解耦原生插件，便于单元测试。
Future<ClipboardPastePayload> readClipboardPaste(
  ClipboardDataReader reader, {
  Future<Uint8List?> Function(ClipboardDataReader, FileFormat)? readBytes,
}) async {
  final candidate = pickImageCandidate(reader.canProvide);
  if (candidate != null) {
    final fetch = readBytes ?? _readFileBytes;
    final bytes = await fetch(reader, candidate.format);
    if (bytes != null && bytes.isNotEmpty) {
      return ClipboardPastePayload(imageBytes: bytes, imageExt: candidate.ext);
    }
  }
  String? text;
  if (reader.canProvide(Formats.plainText)) {
    try {
      text = await reader.readValue(Formats.plainText);
    } catch (_) {
      text = null;
    }
  }
  return ClipboardPastePayload(text: text);
}

/// 读取一次系统剪贴板内容（图片优先，其次纯文本）。
/// Web 平台或原生剪贴板不可用时返回空载荷。
Future<ClipboardPastePayload> readSystemClipboardPaste() async {
  if (kIsWeb) return const ClipboardPastePayload();

  final clipboard = SystemClipboard.instance;
  if (clipboard == null) return const ClipboardPastePayload();

  final reader = await clipboard.read();
  return readClipboardPaste(reader);
}

/// 从系统剪贴板读取图片，保存到数据目录（[folder] 非空时保存到该日记文件夹
/// 的 images/ 子目录），并返回 Markdown 图片标记，例如 `![Image](images/xxxx.png)`。
///
/// 若剪贴板中没有图片（例如只有文本），返回 null。
/// Web 平台目前不支持读取剪贴板图片，直接返回 null。
Future<String?> pasteImageFromClipboard({String? folder}) async {
  final payload = await readSystemClipboardPaste();
  if (!payload.hasImage) return null;
  return saveImageBytesToDataDir(payload.imageBytes!, payload.imageExt!,
      folder: folder);
}

/// 通过 super_clipboard 的 getFile 读取图片字节。
Future<Uint8List?> _readFileBytes(
  ClipboardDataReader reader,
  FileFormat format,
) {
  final completer = Completer<Uint8List?>();
  final progress = reader.getFile(
    format,
    (file) async {
      try {
        final all = await file.readAll();
        completer.complete(all);
      } catch (e) {
        completer.completeError(e);
      }
    },
    onError: (e) => completer.completeError(e),
  );
  if (progress == null) return Future.value(null);
  return completer.future;
}
