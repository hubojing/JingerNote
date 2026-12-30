import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;

/// 系统选择器（ACTION_OPEN_DOCUMENT_TREE）选定的「文档树」中的一个条目。
class SafEntry {
  final String name;
  final bool isDir;
  final int size;
  final int lastModified;
  const SafEntry({
    required this.name,
    required this.isDir,
    required this.size,
    required this.lastModified,
  });
}

/// 单个文件的元信息。
class SafStat {
  final bool exists;
  final bool isDir;
  final int size;
  final int lastModified;
  const SafStat({
    required this.exists,
    required this.isDir,
    required this.size,
    required this.lastModified,
  });
}

/// 把相对路径（相对数据根，如 `images/abc.png`、`diaries.json`）读写到
/// 系统选择器授予的 SAF 文档树下。
///
/// 底层全部走 Android 公开的 `DocumentsContract`/`ContentResolver` API
/// （见 MainActivity.kt），因此在 Android 11+/Android 16 分区存储下也能对任意
/// 用户选定文件夹读写——**不需要**「所有文件访问」权限，与「别的 App」行为一致。
///
/// [channel] 可注入，便于单元测试时用 mock 替换原生通道。
class SafStorage {
  final String treeUri;
  final MethodChannel _channel;

  SafStorage(this.treeUri, [MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.example.jingernote/saf');

  Future<dynamic> _call(String method, String rel,
      {String? mime, String? data}) {
    return _channel.invokeMethod(method, {
      'treeUri': treeUri,
      'rel': rel,
      if (mime != null) 'mime': mime,
      if (data != null) 'data': data,
    });
  }

  /// 条目是否存在（文件或目录）。
  Future<bool> exists(String rel) async =>
      (await _call('safExists', rel)) == true;

  /// 元信息；不存在返回 null。
  Future<SafStat?> stat(String rel) async {
    final r = await _call('safStat', rel);
    if (r == null) return null;
    final m = Map<String, dynamic>.from(r as Map);
    return SafStat(
      exists: m['exists'] == true,
      isDir: m['isDir'] == true,
      size: m['size'] as int? ?? 0,
      lastModified: m['lastModified'] as int? ?? 0,
    );
  }

  /// 列出目录下的直接子项；目录不存在返回空列表。
  Future<List<SafEntry>> list(String rel) async {
    final r = await _call('safList', rel);
    if (r == null) return const [];
    final list = (r as List).cast<Map<Object?, Object?>>();
    return list.map((m) {
      final mm = Map<String, dynamic>.from(m);
      return SafEntry(
        name: mm['name'] as String? ?? '',
        isDir: mm['isDir'] == true,
        size: mm['size'] as int? ?? 0,
        lastModified: mm['lastModified'] as int? ?? 0,
      );
    }).toList();
  }

  /// 创建目录（含中间目录）。已存在视为成功。
  Future<bool> createDir(String rel) async =>
      (await _call('safMkdir', rel)) == true;

  /// 写入字节（覆盖）。[mime] 用于系统识别类型（如图片）。
  Future<void> writeBytes(String rel, List<int> bytes,
      {String mime = 'application/octet-stream'}) async {
    final ok = await _call('safWrite', rel,
        mime: mime, data: base64Encode(bytes));
    if (ok != true) {
      throw Exception('SAF 写入失败: $rel');
    }
  }

  /// 读取字节；不存在抛 [FileSystemException]。
  Future<Uint8List> readBytes(String rel) async {
    final b64 = await _call('safRead', rel);
    if (b64 == null) {
      throw Exception('SAF 文件不存在: $rel');
    }
    return base64Decode(b64 as String);
  }

  /// 删除条目（目录会递归删除子项）。不存在返回 false。
  Future<bool> delete(String rel) async =>
      (await _call('safDelete', rel)) == true;

  /// 检查该 tree URI 的 SAF 持久授权是否仍然有效（重启 / 更新后可能失效）。
  /// 返回 false 时不代表一定不可写，可能只是尚未查询到授权记录；用于诊断与安全网。
  Future<bool> hasPermission() async {
    try {
      final r = await _channel.invokeMethod<bool>('safHasPermission', {
        'treeUri': treeUri,
      });
      return r == true;
    } catch (_) {
      // 查询失败（如旧版原生不支持该方法）保守返回 true，不误伤正常写入。
      return true;
    }
  }

  /// 真正尝试一次访问（探测 diaries.json 是否存在）。若授权失效 / 无法访问，
  /// 底层 MethodChannel 会抛错，这里捕获并返回 false——这是比单纯比对授权记录
  /// 更可靠的「能否读写」判据，用于冷启动自愈：授权丢了就提示用户重新选择。
  Future<bool> canAccess() async {
    try {
      await _call('safExists', 'diaries.json');
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// 根据扩展名推断 MIME 类型，便于系统识别（图片/JSON）。
String guessMime(String rel) {
  final ext = rel.toLowerCase().split('.').last;
  switch (ext) {
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'bmp':
      return 'image/bmp';
    case 'json':
      return 'application/json';
    case 'md':
      return 'text/markdown';
    case 'txt':
      return 'text/plain';
    default:
      return 'application/octet-stream';
  }
}
