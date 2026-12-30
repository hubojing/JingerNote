import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

import 'saf_storage.dart';
export 'saf_storage.dart';

/// 数据根下的一个条目（文件或目录）的元信息。
class StorageEntry {
  final String name;
  final bool isDir;
  final int size;
  final int lastModified;
  const StorageEntry({
    required this.name,
    required this.isDir,
    required this.size,
    required this.lastModified,
  });
}

/// 单文件/目录元信息。
class StorageStat {
  final bool exists;
  final bool isDir;
  final int size;
  final int lastModified;
  const StorageStat({
    required this.exists,
    required this.isDir,
    required this.size,
    required this.lastModified,
  });
}

/// 统一的「数据根」存储抽象。
///
/// 两种实现：
/// - [IoBackend]：基于 `dart:io` 文件路径（App 私有目录、Android/data、桌面端）。
/// - [SafBackend]：基于 SAF 文档树（用户通过系统选择器选定的任意文件夹，
///   Android 11+/Android 16 分区存储下唯一能写的方式）。
///
/// 数据层（DiaryService / 图片）只依赖此抽象，不关心底层是路径还是 content URI。
abstract class StorageBackend {
  Future<bool> exists(String rel);
  Future<void> writeBytes(String rel, List<int> bytes, {String? mime});
  Future<Uint8List> readBytes(String rel);
  Future<bool> delete(String rel);
  Future<List<StorageEntry>> list(String rel);
  Future<void> createDir(String rel);
  Future<StorageStat?> stat(String rel);

  /// 便捷：读取为文本。
  Future<String> readString(String rel) async {
    return utf8.decode(await readBytes(rel));
  }

  /// 便捷：写入文本。
  Future<void> writeString(String rel, String s, {String? mime}) async {
    await writeBytes(rel, utf8.encode(s), mime: mime ?? 'text/plain');
  }
}

/// 基于本地文件系统的后端（路径根）。
class IoBackend extends StorageBackend {
  final String root;
  IoBackend(this.root);

  String _p(String rel) => path.join(root, rel);

  @override
  Future<bool> exists(String rel) async {
    if (await File(_p(rel)).exists()) return true;
    return Directory(_p(rel)).existsSync();
  }

  @override
  Future<void> writeBytes(String rel, List<int> bytes, {String? mime}) async {
    final f = File(_p(rel));
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes);
  }

  @override
  Future<Uint8List> readBytes(String rel) async =>
      await File(_p(rel)).readAsBytes();

  @override
  Future<bool> delete(String rel) async {
    final fp = _p(rel);
    if (await File(fp).exists()) {
      await File(fp).delete();
      return true;
    }
    final dir = Directory(fp);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
      return true;
    }
    return false;
  }

  @override
  Future<List<StorageEntry>> list(String rel) async {
    final d = Directory(_p(rel));
    if (!await d.exists()) return const [];
    final out = <StorageEntry>[];
    for (final e in d.listSync()) {
      final st = e.statSync();
      out.add(StorageEntry(
        name: path.basename(e.path),
        isDir: st.type == FileSystemEntityType.directory,
        size: st.size,
        lastModified: st.modified.millisecondsSinceEpoch,
      ));
    }
    return out;
  }

  @override
  Future<void> createDir(String rel) async =>
      await Directory(_p(rel)).create(recursive: true);

  @override
  Future<StorageStat?> stat(String rel) async {
    final st = await FileStat.stat(_p(rel));
    if (st.type == FileSystemEntityType.notFound) return null;
    return StorageStat(
      exists: true,
      isDir: st.type == FileSystemEntityType.directory,
      size: st.size,
      lastModified: st.modified.millisecondsSinceEpoch,
    );
  }
}

/// 基于 SAF 文档树的后端（content:// tree URI 根）。
class SafBackend extends StorageBackend {
  final SafStorage saf;
  SafBackend(this.saf);

  @override
  Future<bool> exists(String rel) => saf.exists(rel);

  @override
  Future<void> writeBytes(String rel, List<int> bytes, {String? mime}) async =>
      saf.writeBytes(rel, bytes, mime: mime ?? guessMime(rel));

  @override
  Future<Uint8List> readBytes(String rel) => saf.readBytes(rel);

  @override
  Future<bool> delete(String rel) async {
    final st = await saf.stat(rel);
    if (st?.isDir == true) {
      for (final e in await saf.list(rel)) {
        await delete('$rel/${e.name}');
      }
    }
    return saf.delete(rel);
  }

  @override
  Future<List<StorageEntry>> list(String rel) async {
    final entries = await saf.list(rel);
    return entries
        .map((e) => StorageEntry(
              name: e.name,
              isDir: e.isDir,
              size: e.size,
              lastModified: e.lastModified,
            ))
        .toList();
  }

  @override
  Future<void> createDir(String rel) async {
    if (!await saf.createDir(rel)) {
      throw Exception('SAF 创建目录失败: $rel');
    }
  }

  @override
  Future<StorageStat?> stat(String rel) async {
    final s = await saf.stat(rel);
    if (s == null) return null;
    return StorageStat(
      exists: s.exists,
      isDir: s.isDir,
      size: s.size,
      lastModified: s.lastModified,
    );
  }
}

/// 判断一个数据根字符串是否为 SAF tree URI。
bool isSafUri(String root) => root.startsWith('content://');

/// 根据数据根字符串构造对应的存储后端。
StorageBackend backendForRoot(String root) =>
    isSafUri(root) ? SafBackend(SafStorage(root)) : IoBackend(root);
