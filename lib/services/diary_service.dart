import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'package:jingernote/utils/web_export.dart'
    if (dart.library.io) 'package:jingernote/utils/platform_stub.dart';
import 'package:jingernote/models/diary.dart';
import 'config_service.dart';
import 'package:jingernote/utils/storage_backend.dart';

class DiaryService {
  /// 数据变更通知，供 UI（如首页列表）自动刷新。
  static final ValueNotifier<int> dataVersion = ValueNotifier(0);
  static void notifyDataChanged() => dataVersion.value++;

  static List<Diary> _webDiaries = [];
  static List<Diary> _desktopDiaries = [];
  static String? _rootDirectory;
  static bool _isLoaded = false;

  /// 最近一次加载失败的原因（如 SAF 授权失效导致的读取异常）。
  /// 供 UI 在冷启动后判断是否需提示用户重新选择保存目录。
  static String? lastLoadError;

  /// 标记「本次会话内刚刚通过选择器设定过数据目录」。用于在冷启动自检时
  /// 区分「刚选完、临时授权有效」与「重启/重开后授权失效」：刚选完不弹
  /// 重新选择提示，避免误扰；重启后该标记为假，自检才会触发提示。
  static bool _safJustPicked = false;
  static bool get safJustPicked => _safJustPicked;

  /// 缓存当前数据根的存储后端；根变化（切换目录）时置空重建。
  static StorageBackend? _backendCache;
  static StorageBackend get _backend {
    _backendCache ??= backendForRoot(_rootDirectory!);
    return _backendCache!;
  }

  /// 原生通道（复用 SAF 通道名）：用于把 SAF tree URI 解析为真实文件路径等。
  static const MethodChannel _safChannel =
      MethodChannel('com.example.jingernote/saf');

  /// 数据根下的日记索引文件相对路径。
  static const String _jsonRel = 'diaries.json';

  /// 数据根下的日记文件夹根目录（每篇日记一个子文件夹）。
  static const String _diariesDir = 'diaries';

  /// 类别（文件夹）列表文件相对路径：持久化用户创建的文件夹，
  /// 空文件夹在重启后也不会消失。
  static const String _categoriesRel = 'categories.json';

  /// 把字符串清洗为合法文件名（去除 Windows 非法字符、首尾空白）。
  /// 空串退化为「未命名」。用于导出文件名等场景。
  static String sanitizeFileName(String s) {
    final t = s.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return t.isEmpty ? '未命名' : t;
  }

  /// 某篇日记的文件夹名 = 纯 uuid（稳定不随标题变化，标题可随意改）。
  static String _folderOf(Diary diary) => diary.uuid;

  /// 同步返回已缓存的数据目录根路径。若尚未初始化则为 null。
  /// 用于 Markdown 图片渲染时把相对路径解析为绝对路径。
  static String? get cachedRootDirectory => _rootDirectory;

  /// 仅供测试：重置所有静态缓存，避免用例之间互相污染。
  /// [rootDirectory] 传入非空值时直接指定根目录（跳过 config 查找与迁移）。
  @visibleForTesting
  static void resetForTest({String? rootDirectory}) {
    _rootDirectory = rootDirectory;
    _backendCache = null;
    _desktopDiaries = [];
    _webDiaries = [];
    _isLoaded = false;
  }

  /// 解析一个不依赖任何平台通道的本地回退目录：优先用可执行文件所在目录
  /// （保证可写），拿不到时退而用当前工作目录。绝不会触发平台异常。
  static String _localFallbackDir() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      return path.join(exeDir, 'JingerNote数据');
    } catch (_) {
      try {
        return path.join(Directory.current.path, 'JingerNote数据');
      } catch (_) {
        return 'JingerNote数据';
      }
    }
  }

  /// 逐级尝试候选目录，返回第一个可创建/可写的目录。
  /// 文档目录（平台通道）仅作为「非致命增强」：即使 getApplicationDocumentsDirectory
  /// 抛 PlatformException（插件未注册/环境无用户目录），也会被忽略，绝不冒泡。
  static Future<String> _resolveWritableDir(String preferred) async {
    final candidates = <String>[_localFallbackDir()];
    if (preferred.trim().isNotEmpty) candidates.insert(0, preferred);

    try {
      final docs = await getApplicationDocumentsDirectory();
      candidates.add(path.join(docs.path, 'JingerNote数据'));
    } catch (e) {
      debugPrint('文档目录不可用，跳过（不影响保存）: $e');
    }

    // 额外候选：部分机型上 getApplicationDocumentsDirectory 会抛异常，
    // 此时退而用外部存储 / 应用支持目录，避免最终兜底成文件系统根 '/'。
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) candidates.add(path.join(ext.path, 'JingerNote数据'));
    } catch (_) {}
    try {
      final support = await getApplicationSupportDirectory();
      candidates.add(path.join(support.path, 'JingerNote数据'));
    } catch (_) {}

    for (final c in candidates) {
      try {
        final d = Directory(c);
        if (!d.existsSync()) d.createSync(recursive: true);
        return c;
      } catch (_) {
        // 该候选不可用，尝试下一个。
      }
    }
    // 极端兜底：用当前工作目录，但绝不能是文件系统根 '/'（否则后续读写会因
    // 权限不足而失败，且存在误删系统根的风险）。若兜底也是 '/'，退回本地回退
    // 目录（即便只读也不会是系统根），保证永远返回一个非 '/' 的路径。
    final cur = Directory.current.path;
    if (cur.trim().isNotEmpty && cur.trim() != '/') return cur;
    return _localFallbackDir();
  }

  static Future<String> getRootDirectory() async {
    if (_rootDirectory != null) {
      return _rootDirectory!;
    }

    if (kIsWeb) {
      throw UnimplementedError('Web平台不支持本地文件系统操作');
    }

    // 优先使用配置目录（Windows 默认 K:\JingerNote数据，可设置修改）；
    // 若配置读取失败，直接用本地回退目录，避免异常冒泡。
    String preferred;
    try {
      preferred = await ConfigService.getDataDirectory();
    } catch (e) {
      debugPrint('读取数据目录配置失败，使用本地回退: $e');
      preferred = _localFallbackDir();
    }

    // SAF tree URI 不是文件系统路径，无法用 dart:io 校验/创建，直接作为根返回。
    if (isSafUri(preferred)) {
      _rootDirectory = preferred;
      return _rootDirectory!;
    }

    // 逐级解析出可写目录；即便所有候选都异常也只降级，不抛 PlatformException。
    _rootDirectory = await _resolveWritableDir(preferred);
    debugPrint('使用数据目录: $_rootDirectory');
    return _rootDirectory!;
  }

  /// 切换数据保存目录：把旧目录下的全部数据（diaries.json、diaries/、images/ 等）
  /// 迁移到新目录。采用「先整体复制、复制成功后再删除源」的策略，跨存储后端
  /// （IO ↔ SAF）也安全，且任一复制失败都会整体中止、源数据原封不动，绝不会清空原有日记。
  /// 迁移成功后，旧目录的数据文件（及陈旧的 config.json）会被删除；为保证不误删
  /// 用户选中的文件夹，旧目录本身不被删除（仅清空其内容）。
  static Future<void> setRootDirectory(String newRoot) async {
    if (kIsWeb) {
      throw UnimplementedError('Web平台不支持本地文件系统操作');
    }

    final oldRoot = await getRootDirectory();

    // 归一化后比对，避免 'K:\a' 与 'K:\a\'、content:// 末斜杠等被误判为不同目录
    final oldNorm = _normalizeRoot(oldRoot);
    final newNorm = _normalizeRoot(newRoot);
    if (oldNorm == newNorm) {
      debugPrint('数据目录未变化: $newRoot');
      return;
    }

    final oldB = backendForRoot(oldRoot);
    final newB = backendForRoot(newRoot);

    // 安全护栏（最高优先级）：若新旧目录经 tree URI→路径解析后指向「同一物理文件夹」
    // （典型场景：用户此前用 SAF 选了 JingerNoteData，重启授权失效后重新选择同一
    // 文件夹、但这次授予了「所有文件访问」从而拿到绝对路径），则只重新指向、绝不
    // 复制/删除——否则会先复制自身、再删掉同一份文件，把数据清空。
    final oldPhys = await _physicalPathOf(oldRoot);
    final newPhys = await _physicalPathOf(newRoot);
    if (isSamePhysicalDir(oldPhys, newPhys)) {
      debugPrint('新旧目录为同一物理文件夹（$newPhys），仅重新指向，跳过迁移/删除');
      _rootDirectory = newRoot;
      _backendCache = null;
      _isLoaded = false;
      _desktopDiaries = [];
      try {
        await ConfigService.setDataDirectory(newRoot);
      } catch (e) {
        debugPrint('持久化数据目录失败: $e');
      }
      await getDiaries();
      _safJustPicked = true;
      notifyDataChanged();
      return;
    }

    // 安全护栏：若旧根无效（空、文件系统根 '/'、或无法列出，例如 dart:io 在
    // 分区存储下对 '/' 列目录会抛 Permission denied），说明没有可迁移的既有数据，
    // 直接切换到新根，绝不尝试列/删系统根目录，避免 PathAccessException 与误删。
    if (await _isOldRootMigratable(oldB, oldRoot)) {
      // 第一遍：整体复制（diaries.json 按 id 合并而非覆盖；config.json 不迁移）
      await _copyTree(oldB, newB, '');

      // 第二遍：复制成功后才删除源数据，避免数据丢失
      await _deleteTree(oldB, '');

      // 清理旧目录里陈旧的 config.json（真正的配置写在 appDocDir）
      try {
        await oldB.delete('config.json');
      } catch (_) {
        // 忽略。
      }

      // 旧目录内容已清空；若其为本地文件系统根（非 SAF 用户选定的文件夹），
      // 移除空的旧目录本身，避免残留空文件夹。SAF 根绝不删除，防止误删用户数据。
      if (!isSafUri(oldRoot)) {
        try {
          await oldB.delete('');
        } catch (_) {
          // 非空或删除失败则保留，绝不强制。
        }
      }
    } else {
      debugPrint('旧数据根无效或不可用（$oldRoot），跳过迁移，直接切换到新根');
    }

    _rootDirectory = newRoot;
    _backendCache = null;
    _isLoaded = false;
    _desktopDiaries = [];
    debugPrint('数据目录已切换为: $newRoot');
    try {
      await ConfigService.setDataDirectory(newRoot);
    } catch (e) {
      debugPrint('持久化数据目录失败: $e');
    }
    await getDiaries();
    // 标记本次会话刚设定过目录：冷启动自检据此跳过，避免选完即误弹「重新选择」。
    _safJustPicked = true;
    // 通知首页等监听者刷新列表（例如冷启动授权失效后用户重新选择目录时，
    // 重新加载的数据能立即显示，无需手动返回再进入）。
    notifyDataChanged();
  }

  /// 目录根的归一化：去掉末尾斜杠（同时兼容 Windows 反斜杠）；
  /// SAF URI 原样（含 scheme 区分，不会被误归一化）。
  static String _normalizeRoot(String r) => r.replaceAll(RegExp(r'[\\/]*$'), '');

  /// 归一化后比较两个数据根是否指向「同一物理文件夹」。
  /// 用于切换目录时防止把「SAF tree URI 重新用绝对路径指向同一文件夹」误判为
  /// 不同目录而触发「先复制自身、再删除自身」导致数据被清空。
  /// 任一为 null 视为不同。纯逻辑，可单测。
  @visibleForTesting
  static bool isSamePhysicalDir(String? a, String? b) {
    if (a == null || b == null) return false;
    return _normalizeRoot(a) == _normalizeRoot(b);
  }

  /// 把一个数据根解析为「真实文件系统路径」（用于跨后端判定是否同一物理文件夹）。
  /// - 普通路径：原样返回；
  /// - SAF tree URI：经原生 `treeUriToPath` 派生真实路径（纯字符串，无需授权），
  ///   非主存储无法转换时返回 null。
  static Future<String?> _physicalPathOf(String root) async {
    if (!isSafUri(root)) return root;
    try {
      return await _safChannel.invokeMethod<String>('treeUriToPath', {
        'treeUri': root,
      });
    } catch (_) {
      return null;
    }
  }

  /// 判断旧数据根是否可安全迁移：非空、非文件系统根 '/'，且能正常列出内容。
  /// 旧根为 '/'（安卓上 _resolveWritableDir 的兜底偶发退化为 '/'）时返回 false，
  /// 避免对系统根目录执行列目录/删除，从而规避
  /// 「PathAccessException: Directory listing failed. Path='/' (errno=13)」。
  static Future<bool> _isOldRootMigratable(StorageBackend b, String oldRoot) async {
    final r = oldRoot.trim();
    if (r.isEmpty || r == '/' || r == '\\') return false;
    try {
      await b.list('');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 递归复制 [oldB] 下的全部数据到 [newB]（跳过 config.json）。
  static Future<void> _copyTree(
    StorageBackend oldB,
    StorageBackend newB,
    String rel,
  ) async {
    final entries = await oldB.list(rel);
    for (final e in entries) {
      if (e.name == 'config.json') continue;
      final childRel = rel.isEmpty ? e.name : '$rel/${e.name}';
      if (e.isDir) {
        await newB.createDir(childRel);
        await _copyTree(oldB, newB, childRel);
      } else if (e.name == 'diaries.json') {
        // JSON 合并而非覆盖：目标已有时按 id 去重，旧目录数据优先。
        await _mergeJsonAcross(oldB, newB, childRel);
      } else {
        final bytes = await oldB.readBytes(childRel);
        await newB.writeBytes(childRel, bytes, mime: guessMime(childRel));
      }
    }
  }

  /// 跨后端合并两个 diaries.json：按 id 去重，旧目录数据优先保留。
  ///
  /// 容错（修复真机「切换目录到已含残缺 diaries.json 的文件夹时报 FormatException」）：
  /// - 源（旧）目录文件损坏：原样把原始字节迁移过去，避免丢失数据，交由用户后续修复；
  /// - 目标（新）目录文件损坏：忽略其数据，以源目录为准覆盖恢复。
  static Future<void> _mergeJsonAcross(
    StorageBackend oldB,
    StorageBackend newB,
    String rel,
  ) async {
    // 源目录（旧）数据优先，作为合并基线。
    List<Map<String, dynamic>> merged;
    if (await oldB.exists(rel)) {
      final raw = await oldB.readString(rel);
      try {
        merged = _parseDiaries(raw);
      } catch (e) {
        // 源目录文件损坏：原样迁移原始字节，避免丢失数据。
        debugPrint('源目录 diaries.json 解析失败，原样保留: $e');
        await newB.writeString(rel, raw, mime: 'application/json');
        return;
      }
    } else {
      merged = <Map<String, dynamic>>[];
    }

    // 目标目录（新）已有数据：补充源里没有的条目（按 id 去重）。
    // 若目标文件损坏则忽略其数据，以源为准覆盖恢复。
    if (await newB.exists(rel)) {
      try {
        final newList = _parseDiaries(await newB.readString(rel));
        final ids = <int>{for (final d in merged) d['id'] as int};
        for (final d in newList) {
          final id = d['id'] as int;
          if (!ids.contains(id)) {
            merged.add(d);
            ids.add(id);
          }
        }
      } catch (e) {
        debugPrint('目标目录 diaries.json 损坏，已忽略并以源数据覆盖恢复: $e');
      }
    }

    await newB.writeString(rel, jsonEncode(merged), mime: 'application/json');
  }

  /// 递归删除 [oldB] 下的全部数据（跳过 config.json）。目录由后端自行递归删除。
  static Future<void> _deleteTree(StorageBackend oldB, String rel) async {
    final entries = await oldB.list(rel);
    for (final e in entries) {
      if (e.name == 'config.json') continue;
      final childRel = rel.isEmpty ? e.name : '$rel/${e.name}';
      await oldB.delete(childRel);
    }
  }

  static List<Map<String, dynamic>> _parseDiaries(String content) {
    if (content.trim().isEmpty) return [];
    final parsed = jsonDecode(content);
    if (parsed is List) {
      return parsed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return [];
  }

  static Future<String> getJsonFilePath() async {
    final rootDirectory = await getRootDirectory();
    return path.join(rootDirectory, _jsonRel);
  }

  static Future<void> _loadFromJson() async {
    if (kIsWeb) return;

    // 确保数据根已解析（设置 _rootDirectory，供 _backend 使用）。
    await getRootDirectory();
    lastLoadError = null;

    final rootForLog = _rootDirectory ?? '(null)';
    debugPrint('[DiaryService] 冷启动加载：根=$rootForLog, '
        'isSaf=${isSafUri(rootForLog)}');

    // 解析数据目录若失败（盘符不可用等），直接以空列表开始，避免异常冒泡导致首页一直转圈。
    try {
      if (!await _backend.exists(_jsonRel)) {
        if (isSafUri(rootForLog)) {
          // SAF 根下找不到索引文件：列出该 tree 实际可见的文件，便于真机定位
          // 「权限在但读不到」究竟是因为授权失效，还是冷启动读到了不同的 tree。
          try {
            final listing = await SafStorage(rootForLog).list('');
            debugPrint('[DiaryService] SAF 根实际可见文件: '
                '${listing.map((e) => '${e.name}${e.isDir ? "/" : ""}').toList()}');
          } catch (e) {
            // 列根目录抛异常（典型：冷启动 SAF 授权失效，SecurityException 等）→
            // 记为加载失败，供冷启动自检据此弹出「重新选择」，恢复数据。
            lastLoadError = 'SAF 列根目录失败（授权失效）: $e';
            debugPrint('[DiaryService] $lastLoadError');
          }
          debugPrint('[DiaryService] SAF 根下 diaries.json 不存在（exists=false）。'
              '若文件管理器里明明有该文件，多半是冷启动 SAF 授权失效，或读到的并非同一 tree');
        } else {
          debugPrint('[DiaryService] diaries.json 不存在（exists=false），从空列表开始');
        }
        _isLoaded = true;
        return;
      }
      final jsonString = await _backend.readString(_jsonRel);
      debugPrint('[DiaryService] 读取到 diaries.json，长度=${jsonString.length}');
      if (jsonString.trim().isEmpty) {
        debugPrint('JSON文件为空，从空列表开始');
        _isLoaded = true;
        return;
      }

      final dynamic parsed = jsonDecode(jsonString);
      if (parsed is List) {
        var maps = parsed
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        // 数据迁移（幂等，每次加载只补必要项）：
        // v1（diaries.json 内嵌正文 + 根 images/ 共享图库）→ 正文落盘 content.md、图片拷进文件夹；
        // v2（文件夹名 <标题>_<uuid>）→ 文件夹安全重命名为纯 uuid（标题可改，uuid 稳定）；
        // 时间戳：缺 updatedAt 的补全为创建日期。
        if (_needsMigration(maps)) {
          debugPrint('[DiaryService] 检测到旧版存储格式，开始迁移…');
          maps = await _migrateEntries(maps);
          debugPrint('[DiaryService] 迁移完成，共 ${maps.length} 条');
        }

        final loaded = <Diary>[];
        for (final meta in maps) {
          final diary = Diary.fromMap(meta);
          var content = diary.content;
          final folder = diary.folder;
          if (folder != null && content.isEmpty) {
            // 正文以文件夹里的 content.md 为准（新格式下 diaries.json 不内嵌正文）。
            try {
              final rel = '$_diariesDir/$folder/content.md';
              if (await _backend.exists(rel)) {
                content = await _backend.readString(rel);
              }
            } catch (e) {
              debugPrint('[DiaryService] 读取 $folder/content.md 失败: $e');
            }
          }
          loaded.add(diary.copyWith(content: content));
        }
        _desktopDiaries = loaded;
        debugPrint('从JSON加载了 ${_desktopDiaries.length} 条日记');
      } else {
        debugPrint('JSON格式不是列表');
      }
    } catch (e) {
      lastLoadError = e.toString();
      debugPrint('[DiaryService] 从 JSON 文件加载日记失败: $e');
    }
    _isLoaded = true;
  }

  /// 判断是否需要迁移：存在条目内嵌正文（content 非空）、文件夹名不是纯 uuid、
  /// 或缺少 updatedAt。空列表无需迁移。
  static bool _needsMigration(List<Map<String, dynamic>> maps) {
    for (final m in maps) {
      final content = m['content'] as String?;
      final folder = m['folder'] as String?;
      final uuid = m['uuid'] as String?;
      if ((content != null && content.isNotEmpty) ||
          m['updatedAt'] == null ||
          (uuid != null && folder != null && folder != uuid)) {
        return true;
      }
    }
    return false;
  }

  /// 数据迁移（幂等）：
  /// 1) v1：正文内嵌 → 写入 diaries/<uuid>/content.md，并把引用的根 images/xxx
  ///    图片复制进该文件夹 images/（引用不变，解析基准改为文件夹内）；根 images/ 保留（零丢失）；
  /// 2) v2：旧文件夹 <标题>_<uuid> → 安全重命名为 <uuid>；
  /// 3) 补全 updatedAt（缺省=创建日期）。
  static Future<List<Map<String, dynamic>>> _migrateEntries(
    List<Map<String, dynamic>> legacy,
  ) async {
    final migrated = <Map<String, dynamic>>[];
    final imgRegex = RegExp(r'!\[[^\]]*\]\((images/[^)]+)\)');

    for (final m in legacy) {
      final diary = Diary.fromMap(m);
      final uuid = diary.uuid;

      // 1) v1：正文落盘 + 拷图
      if (diary.content.isNotEmpty) {
        await _backend.writeString(
          '$_diariesDir/$uuid/content.md',
          diary.content,
        );
        for (final match in imgRegex.allMatches(diary.content)) {
          final ref = match.group(1)!;
          final name = ref.split('/').last;
          try {
            if (await _backend.exists(ref)) {
              final bytes = await _backend.readBytes(ref);
              await _backend.writeBytes(
                '$_diariesDir/$uuid/images/$name',
                bytes,
                mime: guessMime(name),
              );
            }
          } catch (e) {
            debugPrint('[DiaryService] 迁移图片 $ref 失败（跳过）: $e');
          }
        }
      }

      // 2) v2：旧文件夹 <标题>_<uuid> → 重命名为纯 uuid
      final oldFolder = m['folder'] as String?;
      if (oldFolder != null &&
          oldFolder != uuid &&
          await _backend.exists('$_diariesDir/$oldFolder')) {
        await _renameDiaryFolder(oldFolder, uuid);
      }

      // 3) 元数据：去 content、folder=uuid、补时间戳与标签
      migrated.add({
        'id': m['id'],
        'uuid': uuid,
        'title': diary.title,
        'date': diary.date,
        'updatedAt': m['updatedAt'] as String? ?? diary.date,
        'tags': diary.tags,
        'category': diary.category,
        'folder': uuid,
      });
    }

    await _backend.writeString(
      _jsonRel,
      jsonEncode(migrated),
      mime: 'application/json',
    );
    return migrated;
  }

  /// 写入单篇日记的正文到其文件夹。
  static Future<void> _writeContent(String folder, String content) async {
    await _backend.writeString(
      '$_diariesDir/$folder/content.md',
      content,
    );
  }

  /// 把 diaries.json 重写为纯元数据索引（不含正文）。
  static Future<void> _saveMeta() async {
    if (kIsWeb) return;
    final meta = _desktopDiaries.map((d) => d.toMetaMap()).toList();
    await _backend.writeString(
      _jsonRel,
      jsonEncode(meta),
      mime: 'application/json',
    );
    debugPrint('已保存 ${_desktopDiaries.length} 条日记元数据');
  }

  /// 安全重命名日记文件夹：先整体复制到新名 → 校验新目录 content.md 存在 →
  /// 再删除旧目录。任一复制失败则丢弃半成品、保留旧目录，绝不丢数据。
  static Future<void> _renameDiaryFolder(String oldFolder, String newFolder) async {
    if (oldFolder == newFolder) return;
    final oldRel = '$_diariesDir/$oldFolder';
    final newRel = '$_diariesDir/$newFolder';
    if (!await _backend.exists(oldRel)) return;
    if (await _backend.exists(newRel)) return; // 目标已存在，不覆盖

    try {
      await _copyFolder(oldRel, newRel);
      if (await _backend.exists('$newRel/content.md')) {
        await _backend.delete(oldRel);
      } else {
        // 复制未完成（无 content.md），丢弃半成品，保留旧目录。
        try {
          await _backend.delete(newRel);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[DiaryService] 重命名文件夹 $oldFolder → $newFolder 失败: $e');
      try {
        await _backend.delete(newRel);
      } catch (_) {}
    }
  }

  /// 递归复制一个后端目录树。
  static Future<void> _copyFolder(String srcRel, String dstRel) async {
    final entries = await _backend.list(srcRel);
    for (final e in entries) {
      final s = '$srcRel/${e.name}';
      final d = '$dstRel/${e.name}';
      if (e.isDir) {
        await _backend.createDir(d);
        await _copyFolder(s, d);
      } else {
        final bytes = await _backend.readBytes(s);
        await _backend.writeBytes(d, bytes, mime: guessMime(e.name));
      }
    }
  }

  /// 解析日记的目标文件夹：以 uuid 为准，标题变化时安全重命名。
  /// 返回最终生效的文件夹名。
  static Future<String> _resolveFolder(Diary diary) async {
    final desired = _folderOf(diary);
    final existing = diary.folder;
    if (existing == null || existing == desired) return desired;
    await _renameDiaryFolder(existing, desired);
    return desired;
  }

  static Future<List<Diary>> getDiaries() async {
    if (kIsWeb) {
      return _webDiaries;
    }

    if (!_isLoaded) {
      await _loadFromJson();
    }
    return _desktopDiaries;
  }

  static Future<void> addDiary(Diary diary) async {
    if (kIsWeb) {
      _webDiaries.add(diary);
      return;
    }

    if (!_isLoaded) {
      await _loadFromJson();
    }
    final folder = await _resolveFolder(diary);
    final now = DateTime.now();
    final stamped = diary.copyWith(
      folder: folder,
      date: diary.date.isEmpty
          ? now.toString().split(' ')[0]
          : diary.date,
      updatedAt: now.toIso8601String(),
    );
    await _writeContent(folder, stamped.content);
    _desktopDiaries.add(stamped);
    await _saveMeta();
  }

  /// 计算更新后的时间戳：只有标题或正文发生变化时才刷新「更新时间」，
  /// 单纯改标签 / 移动文件夹 / 删除文件夹都保持原时间不变。
  static String _nextUpdatedAt(Diary old, Diary next) {
    final changed = old.title != next.title || old.content != next.content;
    if (!changed) {
      return old.updatedAt.isNotEmpty ? old.updatedAt : old.date;
    }
    return DateTime.now().toIso8601String();
  }

  static Future<void> updateDiary(Diary diary) async {
    if (kIsWeb) {
      final index = _webDiaries.indexWhere((d) => d.id == diary.id);
      if (index != -1) {
        final old = _webDiaries[index];
        _webDiaries[index] = diary.copyWith(
          updatedAt: _nextUpdatedAt(old, diary),
        );
      }
      return;
    }

    if (!_isLoaded) {
      await _loadFromJson();
    }
    final index = _desktopDiaries.indexWhere((d) => d.id == diary.id);
    if (index == -1) {
      // id 不存在：按新增处理（与旧行为一致）。
      await addDiary(diary);
      return;
    }

    // 以存储中的记录为准：uuid/folder/创建日期保持不变。
    final old = _desktopDiaries[index];
    final merged = Diary(
      id: diary.id,
      uuid: old.uuid,
      title: diary.title,
      content: diary.content,
      date: old.date,
      // 只改标签 / 移动文件夹不算「修改日记」，更新时间保持不变。
      updatedAt: _nextUpdatedAt(old, diary),
      tags: diary.tags,
      category: diary.category,
      folder: old.folder,
    );
    final folder = await _resolveFolder(merged);
    final finalDiary = merged.copyWith(folder: folder);
    await _writeContent(folder, finalDiary.content);
    _desktopDiaries[index] = finalDiary;
    await _saveMeta();
  }

  static Future<void> deleteDiary(int id) async {
    if (kIsWeb) {
      _webDiaries.removeWhere((d) => d.id == id);
      return;
    }

    if (!_isLoaded) {
      await _loadFromJson();
    }
    final index = _desktopDiaries.indexWhere((d) => d.id == id);
    if (index != -1) {
      final folder = _desktopDiaries[index].folder;
      if (folder != null) {
        try {
          await _backend.delete('$_diariesDir/$folder');
        } catch (e) {
          debugPrint('[DiaryService] 删除日记文件夹失败（忽略）: $e');
        }
      }
      _desktopDiaries.removeAt(index);
      await _saveMeta();
    }
  }

  /// 删除某个日记文件夹（不存在时静默成功）。供编辑页在「新建且未保存」
  /// 取消时清理编辑期间粘贴图片创建的临时文件夹；不影响 diaries.json。
  static Future<void> deleteDiaryFolderIfExists(String folder) async {
    try {
      if (await _backend.exists('$_diariesDir/$folder')) {
        await _backend.delete('$_diariesDir/$folder');
      }
    } catch (e) {
      debugPrint('[DiaryService] 清理临时文件夹失败（忽略）: $e');
    }
  }

  /// 把单张图片字节写入某篇日记文件夹的 images/ 子目录（兼容 IO 与 SAF 后端）。
  static Future<void> writeImageBytes(
    String folder,
    String fileName,
    List<int> bytes,
  ) async {
    await _backend.writeBytes(
      '$_diariesDir/$folder/images/$fileName',
      bytes,
      mime: guessMime(fileName),
    );
  }

  /// 从某篇日记文件夹的 images/ 子目录读取图片字节；不存在返回 null。
  static Future<Uint8List?> readImageBytes(
    String folder,
    String fileName,
  ) async {
    final rel = '$_diariesDir/$folder/images/$fileName';
    if (!await _backend.exists(rel)) return null;
    return _backend.readBytes(rel);
  }

  static Future<void> exportDiary(Diary diary, String exportPath) async {
    if (kIsWeb) {
      final content = diary.content;
      final fileName =
          '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md';
      await exportDiaryWeb(content, fileName);
      return;
    }

    final folderName =
        '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}_${diary.uuid}';
    final diaryFolder = Directory(path.join(exportPath, folderName));
    await diaryFolder.create(recursive: true);

    final RegExp imgRegex = RegExp(r'!\[.*?\]\((.*?)\)');
    final matches = imgRegex.allMatches(diary.content);
    String updatedContent = diary.content;
    int imgIndex = 1;

    for (var match in matches) {
      final imgRef = match.group(1);
      if (imgRef == null) continue;
      final destImgPath =
          path.join(diaryFolder.path, '${diary.uuid}_$imgIndex.png');
      final bytes = await _readExportImage(diary, imgRef);
      if (bytes != null) {
        await File(destImgPath).writeAsBytes(bytes);
        updatedContent =
            updatedContent.replaceAll(imgRef, path.basename(destImgPath));
        imgIndex++;
      }
    }

    final textFileName =
        '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md';
    final textFile = File(path.join(diaryFolder.path, textFileName));
    await textFile.writeAsString(updatedContent);
  }

  /// 导出时解析图片来源，按优先级：
  /// 1) 新格式：当前日记文件夹 `diaries/<folder>/images/xxx`；
  /// 2) 旧格式：数据根 `images/xxx`（旧数据共享图库）；
  /// 3) 绝对路径（更早的 IO 数据）回退到 dart:io；
  /// 网络/其它返回 null。
  static Future<Uint8List?> _readExportImage(
    Diary diary,
    String imgRef,
  ) async {
    if (imgRef.startsWith('images/')) {
      final folder = diary.folder;
      if (folder != null) {
        final inFolder = '$_diariesDir/$folder/$imgRef';
        if (await _backend.exists(inFolder)) {
          return _backend.readBytes(inFolder);
        }
      }
      if (await _backend.exists(imgRef)) {
        return _backend.readBytes(imgRef);
      }
      return null;
    }
    if (File(imgRef).existsSync()) {
      return File(imgRef).readAsBytes();
    }
    return null;
  }

  static Future<void> exportAllDiaries() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final diaries = await getDiaries();
    final jsonData = diaries.map((d) => d.toMap()).toList();
    final jsonString = jsonEncode(jsonData);
    await exportAllDiariesWeb(jsonString);
  }

  static Future<void> importSingleDiaryWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final content = await importSingleDiaryWebImpl();
    if (content != null) {
      final diary = Diary(
        id: DateTime.now().millisecondsSinceEpoch,
        uuid: Diary.generateUuid(),
        title: '导入的日记',
        content: content,
        date: DateTime.now().toString().split(' ')[0],
        category: '默认',
      );

      await addDiary(diary);
    }
  }

  static Future<void> importAllDiariesWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final jsonString = await importAllDiariesWebImpl();
    if (jsonString != null) {
      try {
        final List<dynamic> jsonData = jsonDecode(jsonString);

        for (var data in jsonData) {
          final diary = Diary.fromMap(Map<String, dynamic>.from(data));
          await addDiary(diary);
        }
      } catch (e) {
        debugPrint('导入失败: $e');
      }
    }
  }

  /// 从某个数据根（IO 路径或 SAF tree URI）导入一篇日记。
  /// 读取 content.md 与 images/，图片复制到新日记自己的文件夹（纯 uuid），
  /// 引用替换为文件夹内相对路径 `images/xxx`。
  static Future<Diary> importDiaryFromRoot(
    String importRoot,
    String folderName,
  ) async {
    final srcB = backendForRoot(importRoot);
    final content = await srcB.readString('content.md');

    final uuid = Diary.generateUuid();
    // 导出文件夹形如「标题_uuid」：剥离尾部 uuid 段得到标题；
    // 纯 uuid 文件夹（老导出/新布局）回退为「导入的日记」。
    final title = folderName
        .replaceAll(RegExp(r'_[\da-f-]{16,}$'), '')
        .trim()
        .isEmpty
        ? '导入的日记'
        : folderName.replaceAll(RegExp(r'_[\da-f-]{16,}$'), '').trim();
    final folder = _folderOf(Diary(
      id: DateTime.now().millisecondsSinceEpoch,
      uuid: uuid,
      title: title,
      content: '',
      date: DateTime.now().toString().split(' ')[0],
    ));

    String updatedContent = content;
    final RegExp imgRegex = RegExp(r'!\[.*?\]\((images/.*?)\)');
    final matches = imgRegex.allMatches(content);

    for (var match in matches) {
      final imgRelativePath = match.group(1);
      if (imgRelativePath != null) {
        final imgName = imgRelativePath.split('/').last;
        if (await srcB.exists(imgRelativePath)) {
          final bytes = await srcB.readBytes(imgRelativePath);
          await writeImageBytes(folder, imgName, bytes);
          updatedContent =
              updatedContent.replaceAll(imgRelativePath, 'images/$imgName');
        }
      }
    }

    final now = DateTime.now();
    final diary = Diary(
      id: now.millisecondsSinceEpoch,
      uuid: uuid,
      title: title,
      content: updatedContent,
      date: now.toString().split(' ')[0],
      updatedAt: now.toIso8601String(),
      category: '默认',
      folder: folder,
    );

    await addDiary(diary);
    return diary;
  }

  static Future<void> clearAllDiaries() async {
    if (kIsWeb) {
      _webDiaries.clear();
      return;
    }

    _desktopDiaries.clear();
    // 同时清掉所有日记文件夹，避免残留陈旧数据。
    try {
      await _backend.delete(_diariesDir);
    } catch (e) {
      debugPrint('[DiaryService] 清空日记文件夹失败（忽略）: $e');
    }
    await _saveMeta();
  }

  /// 获取持久化的类别（文件夹）列表（不含日记推导，避免重入加载）。
  /// 「默认」始终存在。首页加载完日记后再自行合并日记用到的类别。
  static Future<List<String>> getCategories() async {
    if (kIsWeb) return const ['默认'];
    await getRootDirectory();
    final set = <String>{'默认'};
    try {
      if (await _backend.exists(_categoriesRel)) {
        final raw = jsonDecode(await _backend.readString(_categoriesRel));
        if (raw is List) {
          for (final e in raw) {
            if (e is String && e.trim().isNotEmpty) set.add(e.trim());
          }
        }
      }
    } catch (e) {
      debugPrint('[DiaryService] 读取类别列表失败（忽略）: $e');
    }
    return set.toList();
  }

  /// 新增类别（文件夹）并持久化；已存在则忽略。
  static Future<void> addCategory(String name) async {
    final t = name.trim();
    if (t.isEmpty || kIsWeb) return;
    await getRootDirectory();
    final list = await getCategories();
    if (list.contains(t)) return;
    list.add(t);
    await _backend.writeString(
      _categoriesRel,
      jsonEncode(list),
      mime: 'application/json',
    );
  }

  /// 删除类别（文件夹）。该类别下的所有日记**转移到「默认」类别**，不会被删除；
  /// 日记在磁盘上的独立文件夹（`diaries/<uuid>`）保持不变，因此零数据丢失。
  /// 「默认」本身不可删除；Web 端无类别概念，直接忽略。
  static Future<void> deleteCategory(String name) async {
    final t = name.trim();
    if (t.isEmpty || t == '默认' || kIsWeb) return;
    if (!_isLoaded) {
      await _loadFromJson();
    }
    // 1) 该类别下的日记全部改挂「默认」类别（仅元数据，不移动磁盘文件）。
    var changed = false;
    for (var i = 0; i < _desktopDiaries.length; i++) {
      final d = _desktopDiaries[i];
      if (d.category == t) {
        _desktopDiaries[i] = d.copyWith(category: '默认');
        changed = true;
      }
    }
    if (changed) {
      await _saveMeta();
    }
    // 2) 从持久化的类别列表移除该类别。
    final list = await getCategories();
    if (list.remove(t)) {
      await _backend.writeString(
        _categoriesRel,
        jsonEncode(list),
        mime: 'application/json',
      );
    }
  }
}
