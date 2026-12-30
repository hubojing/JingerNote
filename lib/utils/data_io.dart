import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/saf_storage.dart';

/// 数据导入/导出/目录设置的共享操作，供「设置」页面统一调用。
/// 任何会改数据的操作结束后都通知 [DiaryService.notifyDataChanged]，
/// 首页监听后自动刷新列表。

/// 探测目录是否可写：创建临时文件并立即删除。
/// 返回 (是否可写, 真实错误信息)。错误信息用于在真机上诊断（如权限未真正生效）。
Future<(bool, String?)> isDirectoryWritableDetailed(String dir) async {
  try {
    final d = Directory(dir);
    if (!d.existsSync()) d.createSync(recursive: true);
    final probe = File(path.join(
      dir,
      '.jingernote_probe_${DateTime.now().microsecondsSinceEpoch}',
    ));
    await probe.writeAsString('ok');
    await probe.delete();
    return (true, null);
  } catch (e) {
    return (false, e.toString());
  }
}

/// 便捷布尔版（保留既有调用语义）。
Future<bool> isDirectoryWritable(String dir) =>
    isDirectoryWritableDetailed(dir).then((r) => r.$1);

/// 由 path_provider 的外部存储目录反推外部存储根（如 /storage/emulated/0）。
/// file_picker 在 Android 16 上取不到该路径，这里给出可靠默认值。
Future<String> _externalStorageRoot() async {
  try {
    final ext = await getExternalStorageDirectory();
    if (ext != null) {
      final parts = path.split(ext.path);
      final idx = parts.indexOf('Android');
      if (idx > 0) return path.joinAll(parts.sublist(0, idx));
    }
  } catch (_) {
    // 忽略，退回字面默认。
  }
  return '/storage/emulated/0';
}

/// 安卓上要写用户指定的任意文件夹，需要的能力分三类（抽成纯函数便于单测）。
enum AndroidStorageNeed {
  /// 已具备「所有文件访问」或直接可写。
  granted,
  /// 旧安卓（API < 30）：MANAGE 权限恒为 restricted，用普通存储权限即可。
  legacyStorage,
  /// 安卓 11+：必须到系统设置页手动开启「所有文件访问」。
  manageSettings,
}

/// 根据 manageExternalStorage 的授权状态判断下一步要走哪条路。
/// 不依赖平台通道，纯逻辑，可单测。
@visibleForTesting
AndroidStorageNeed classifyAndroidStorage(PermissionStatus manageStatus) {
  if (manageStatus.isGranted) return AndroidStorageNeed.granted;
  // 安卓 11 以下（API < 30）没有 MANAGE 概念，该权限恒为 restricted；
  // 此时只要普通存储权限（Permission.storage）即可写外部存储。
  if (manageStatus == PermissionStatus.restricted) {
    return AndroidStorageNeed.legacyStorage;
  }
  // 安卓 11+：必须到系统设置页手动开启「所有文件访问」。
  return AndroidStorageNeed.manageSettings;
}

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// 原生 SAF 文件夹选择通道：由 MainActivity 经 ACTION_OPEN_DOCUMENT_TREE 调起
/// 系统选择器，返回 tree 的 document id（如 primary:MyFolder）。用公开 API 解析，
/// 不依赖反射，在 Android 11+/Android 16 上可拿到真实可写路径——与「别的 App」一致。
const MethodChannel _safChannel = MethodChannel('com.example.jingernote/saf');

/// 实测 SAF 选中的 tree URI 是否可写：创建一个探针文件再删除。
/// 走 DocumentsContract，不依赖「所有文件访问」权限，与「别的 App」一致。
Future<bool> isSafWritable(String treeUri) async {
  final saf = SafStorage(treeUri);
  final probe = '.jingernote_probe_${DateTime.now().microsecondsSinceEpoch}';
  try {
    await saf.writeBytes(probe, [0], mime: 'application/octet-stream');
    await saf.delete(probe);
    return true;
  } catch (_) {
    return false;
  }
}

/// 通过原生系统选择器挑选内部存储的任意文件夹，返回数据根字符串；
/// 取消 / 不可用 / 不可写时返回 null（已提示）。
///
/// 返回值的语义：
/// - 若已授予「所有文件访问」权限且选中的是主存储目录，原生会一并返回真实绝对
///   路径，这里优先返回该路径（[IoBackend]，dart:io 直写，跨重启稳定，彻底规避
///   SAF 持久授权在部分 ROM 上重启后失效的问题）；
/// - 否则返回 SAF tree URI（[SafBackend]，依赖持久授权，重启可能需重新选择）。
Future<String?> _pickDirectoryViaNative(BuildContext context) async {
  dynamic result;
  try {
    result = await _safChannel
        .invokeMethod('pickDirectory')
        .timeout(const Duration(seconds: 30));
  } on PlatformException catch (e) {
    _toast(context, '无法打开系统选择器: ${e.message}');
    return null;
  } catch (_) {
    return null;
  }
  if (result == null) return null; // 用户取消

  String? treeUri;
  String? path;
  if (result is Map) {
    treeUri = result['treeUri'] as String?;
    final p = result['path'];
    if (p is String && p.isNotEmpty) path = p;
  } else if (result is String) {
    treeUri = result; // 兼容旧版原生返回纯字符串
  }
  if (treeUri == null || treeUri.isEmpty) return null;

  // 优先「绝对路径 + dart:io」模式（跨重启稳定）。不直接依赖 permission_handler
  // 的授权状态判断（部分 ROM 上已授予却仍报未授予），而是实测目录是否真的可写——
  // 可写即用绝对路径；不可写多半是缺「所有文件访问」，引导授予后复测一次。
  bool pathWritable = false;
  if (path != null) {
    final (writable, err) = await isDirectoryWritableDetailed(path);
    pathWritable = writable;
        if (!writable) {
          // 小米 HyperOS / Android 16 上即便授予「所有文件访问」，dart:io 仍可能被
          // 系统拒绝（Operation not permitted）。不再弹「去开启」引导（其本身也常失败），
          // 直接由下方 SAF 兜底处理。
          debugPrint('[JingerNote] 绝对路径模式不可写（$err），将退回 SAF 模式');
        }
  }

  // SAF 兜底：只有在绝对路径不可用时，才退回 SAF——且要先实测可写。
  if (!pathWritable) {
    final ok = await isSafWritable(treeUri);
    if (!ok) {
      _toast(context, '该文件夹当前不可用，请换一个文件夹或重试');
      return null;
    }
  }
  return resolvePickResult(treeUri, path, pathWritable);
}

/// 纯逻辑：根据选择器返回的 treeUri/绝对路径，以及绝对路径是否真正可写，决定数据根。
/// 不依赖 UI / 权限库，便于单测。优先绝对路径（跨重启稳定），否则退回 SAF tree URI。
@visibleForTesting
String? resolvePickResult(String? treeUri, String? path, bool pathWritable) {
  if (treeUri == null || treeUri.isEmpty) return null;
  if (path != null && pathWritable) return path;
  return treeUri;
}

/// 检查是否已授予「所有文件访问」（MANAGE_EXTERNAL_STORAGE，Android 11+）。
/// 走原生 Environment.isExternalStorageManager()，比 permission_handler 更可靠。
Future<bool> _hasAllFilesAccess() async {
  try {
    return await _safChannel.invokeMethod<bool>('hasAllFilesAccess') ?? false;
  } catch (_) {
    return false;
  }
}

/// 引导授予「所有文件访问」：跳系统设置页定位到本应用，用户开启后返回点「我已开启」再复查。
/// 返回是否已真正获得授权。不依赖 permission_handler（小米上 request() 常打不开正确
/// 设置页，导致一直报「未获得权限」）。
Future<bool> _ensureAllFilesAccess(BuildContext context) async {
  if (await _hasAllFilesAccess()) return true;
  if (!context.mounted) return false;

  try {
    await _safChannel.invokeMethod('openAllFilesAccessSettings');
  } catch (_) {
    if (context.mounted) {
      _toast(context, '无法打开系统设置页，请手动到「设置→应用→JingerNote→所有文件访问」开启');
    }
    return false;
  }

  // 设置页已打开、App 进入后台；用户开启后返回本 App，点「我已开启」复查。
  if (!context.mounted) return false;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('开启「所有文件访问」'),
      content: const Text('请在系统设置页找到 JingerNote，打开「允许管理所有文件」开关，'
          '然后返回本应用并点击「我已开启」。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('我已开启'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  return _hasAllFilesAccess();
}

/// 选择「内部存储根目录下的 JingerNoteData」：
/// 即 /storage/emulated/0/JingerNoteData（用户文件管理器里唯一那块盘的根目录）。
/// 需「所有文件访问」权限；未授权则引导开启后复测。最终以「实测可写」为准返回路径，
/// 不可写则返回 null（并已提示），绝不返回一个写不进去的路径。
Future<String?> _pickInternalRootDir(BuildContext context) async {
  final p = path.join(await _externalStorageRoot(), 'JingerNoteData');
  var (ok, err) = await isDirectoryWritableDetailed(p);
  if (!ok) {
    if (!context.mounted) return null;
    final granted = await _ensureAllFilesAccess(context);
    if (!context.mounted) return null;
    if (!granted) {
      _toast(context, '未开启「所有文件访问」，无法写入内部存储根目录');
      return null;
    }
    (ok, err) = await isDirectoryWritableDetailed(p);
  }
  if (!ok) {
    if (!context.mounted) return null;
    _toast(context, '已开启「所有文件访问」，但本机型仍拒绝写入内部存储根目录：'
        '${err ?? "权限不足"}\n这是小米 HyperOS 的已知限制，建议改用「应用外部存储」。');
    return null;
  }
  return p;
}

/// 稳健获取「应用外部存储」目录：files 优先，cache 兜底。
/// 任意一步失败都返回 null，由调用方提供其它备选。
Future<Directory?> _safeExternalStorageDir() async {
  try {
    final d = await getExternalStorageDirectory();
    if (d != null) return d;
  } catch (_) {
    // 忽略，尝试兜底。
  }
  try {
    final list = await getExternalCacheDirectories();
    if (list != null && list.isNotEmpty) return list.first;
  } catch (_) {
    // 忽略。
  }
  return null;
}

/// 弹出输入框，让用户手动填写保存文件夹的绝对路径。
/// 作为系统选择器不可用时的保底方案，彻底绕开对原生插件的依赖。
/// [initial] 为预填值（如已反推出的外部存储根下的 JingerNote 目录）。
Future<String?> _promptManualPath(BuildContext context, [String? initial]) async {
  if (!context.mounted) return null;
  final ctrl = TextEditingController(text: initial ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('输入保存文件夹路径'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: '/storage/emulated/0/JingerNote',
          helperText: '例如内部存储根目录下的 JingerNote 文件夹',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  return result;
}

/// 让用户用系统选择器挑选内部存储的任意文件夹。
///
/// 走原生 ACTION_OPEN_DOCUMENT_TREE（见 MainActivity.kt），用公开 API
/// DocumentsContract 解析出真实可写路径——不依赖 file_picker 的反射式路径转换，
/// 因此在 Android 11+/Android 16 上可用，与「别的 App」行为一致。
/// 返回选中的绝对路径；取消 / 不可用 / 不可写时返回 null（已提示）。
Future<String?> _pickArbitraryAndroidDir(BuildContext context) async {
  // 是否使用「绝对路径直写」模式由各 [_pickDirectoryViaNative] 在选中后根据
  // 实测可写性决定（无需预先询问权限），这里仅转发，避免权限请求在部分机型上
  // 阻塞选择器弹出。
  return _pickDirectoryViaNative(context);
}

/// 保存目录选项（供底部弹窗展示）。
class _SaveDirOption {
  final String title;
  final String desc;
  final String path;
  const _SaveDirOption(
      {required this.title, required this.desc, required this.path});
}

/// 弹出底部弹窗，让用户选择保存位置。
///
/// Android 上**首选**「选择内部存储任意文件夹」——走系统选择器，可指定任意位置
/// （需「所有文件访问」权限）；无论该权限是否可用，都额外提供必定可写的
/// 「应用外部存储」「应用私有目录」作为备选，保证该功能在任意机型上都可用。
Future<String?> _chooseSaveDirectory(BuildContext context) async {
  // Android 专属：把「任意文件夹」作为首要动作项。
  if (Platform.isAndroid) {
    final candidates = <_SaveDirOption>[];

    // 应用专属外部存储：Android 11+ 无需任何危险权限，dart:io 直接可写，
    // 且可通过电脑 / USB 访问，是最稳的「可更改」位置。
    try {
      final ext = await _safeExternalStorageDir();
      if (ext != null) {
        candidates.add(_SaveDirOption(
          title: '应用外部存储（强烈推荐）',
          desc: '无需权限 · 重启不丢 · 电脑可访问',
          path: path.join(ext.path, 'JingerNote数据'),
        ));
      }
    } catch (_) {
      // 平台通道不可用，跳过。
    }
    // 极端兜底：当前位置（保证有得选，绝不空手返回）。
    if (candidates.isEmpty) {
      try {
        final current = await DiaryService.getRootDirectory();
        candidates.add(_SaveDirOption(
          title: '应用私有目录（当前位置）',
          desc: '仅本应用可访问，最安全',
          path: current,
        ));
      } catch (_) {
        // 跳过。
      }
    }

    // 反推外部存储根，给出可靠的「任意文件夹」手动默认路径（你已开「所有文件访问」即可直接写）。
    final defaultAny = path.join(await _externalStorageRoot(), 'JingerNote');

    if (!context.mounted) return null;
    return showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, setState) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Text('选择保存目录',
                    style: Theme.of(ctx).textTheme.titleMedium),
              ),
              ListTile(
                leading: const Icon(Icons.sd_card),
                title: const Text('内部存储根目录 JingerNoteData'),
                subtitle: const Text('/storage/emulated/0/JingerNoteData · 需开启所有文件访问'),
                onTap: () async {
                  final r = await _pickInternalRootDir(context);
                  if (r != null && context.mounted) {
                    Navigator.of(context).pop(r);
                  }
                },
              ),
              ...candidates.map(
                (c) => ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: Text(c.title),
                  subtitle: Text(c.desc, style: const TextStyle(fontSize: 12)),
                  onTap: () => Navigator.of(context).pop(c.path),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.folder_special),
                title: const Text('选择内部存储任意文件夹（高级）'),
                subtitle: const Text('系统选择器授权；小米等机型重启可能需重新选择'),
                onTap: () async {
                  final r = await _pickArbitraryAndroidDir(context);
                  if (r != null && context.mounted) {
                    Navigator.of(context).pop(r);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('手动输入路径'),
                subtitle: const Text('其他存储或自定义路径（已预填默认值）'),
                onTap: () async {
                  final p = await _promptManualPath(context, defaultAny);
                  if (p == null || p.isEmpty) return;
                  final (ok, err) = await isDirectoryWritableDetailed(p);
                  if (!ok) {
                    _toast(context, '该路径不可写：${err ?? "权限不足"}\n'
                        '请确认已开启「所有文件访问」，或更换路径。');
                    return;
                  }
                  if (context.mounted) Navigator.of(context).pop(p);
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  // 非 Android 平台：提供两个保证可写的官方目录供选择。
  final candidates = <_SaveDirOption>[];
  try {
    final ext = await getExternalStorageDirectory();
    if (ext != null) {
      candidates.add(_SaveDirOption(
        title: '外部存储（可在文件管理器访问）',
        desc: '位于 Android/data 下，文件管理器可见 · 推荐',
        path: path.join(ext.path, 'JingerNote数据'),
      ));
    }
  } catch (_) {
    // 平台通道不可用，跳过。
  }
  try {
    final current = await DiaryService.getRootDirectory();
    candidates.add(_SaveDirOption(
      title: '应用私有目录（当前位置）',
      desc: '仅本应用可访问，最安全',
      path: current,
    ));
  } catch (_) {
    // 跳过。
  }

  if (candidates.isEmpty) return null;
  if (!context.mounted) return null;

  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Text('选择保存目录',
                style: Theme.of(ctx).textTheme.titleMedium),
          ),
          ...candidates.map(
            (c) => ListTile(
              leading: const Icon(Icons.folder_open),
              title: Text(c.title),
              subtitle: Text(c.desc, style: const TextStyle(fontSize: 12)),
              onTap: () => Navigator.of(ctx).pop(c.path),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );
}

Future<void> pickAndSetRootDirectory(BuildContext context) async {
  if (kIsWeb) return;

  final chosen = await _chooseSaveDirectory(context);
  if (!context.mounted) return;
  if (chosen == null) {
    _toast(context, '未选择目录，数据仍保存在当前位置。');
    return;
  }

  try {
    await DiaryService.setRootDirectory(chosen);
    DiaryService.notifyDataChanged();
    if (context.mounted) {
      _toast(context, '保存目录已设置');
    }
  } catch (e) {
    if (context.mounted) {
      _toast(context, '设置失败: $e');
    }
  }
}

Future<void> pickAndImportDiary(BuildContext context) async {
  if (kIsWeb) {
    await DiaryService.importSingleDiaryWeb();
    DiaryService.notifyDataChanged();
    if (context.mounted) _toast(context, '导入成功');
    return;
  }

  dynamic raw;
  try {
    raw = await _safChannel
        .invokeMethod('pickDirectory')
        .timeout(const Duration(seconds: 30));
  } on PlatformException catch (e) {
    if (context.mounted) _toast(context, '无法打开目录选择器: ${e.message}');
    return;
  } catch (_) {
    return;
  }
  if (raw == null) return; // 取消

  // 兼容新版（Map: {treeUri, path}）与旧版（纯字符串）原生返回。
  String? uri;
  if (raw is Map) {
    uri = raw['treeUri'] as String?;
  } else if (raw is String) {
    uri = raw;
  }
  if (uri == null || uri.isEmpty) return; // 取消

  try {
    final segments = Uri.parse(uri).pathSegments;
    final lastSeg = segments.isNotEmpty ? segments.last : '导入的日记';
    await DiaryService.importDiaryFromRoot(uri, lastSeg);
    DiaryService.notifyDataChanged();
    if (context.mounted) _toast(context, '导入成功');
  } catch (e) {
    if (context.mounted) {
      _toast(context, '导入失败：所选文件夹不是有效的日记备份（缺少 content.md）');
    }
  }
}

Future<void> pickAndImportAll(BuildContext context) async {
  if (!kIsWeb) return;
  await DiaryService.importAllDiariesWeb();
  DiaryService.notifyDataChanged();
  if (context.mounted) {
    _toast(context, '导入所有日记成功');
  }
}

Future<void> exportAllDiariesAction(BuildContext context) async {
  if (!kIsWeb) return;
  await DiaryService.exportAllDiaries();
  if (context.mounted) {
    _toast(context, '导出所有日记成功');
  }
}
