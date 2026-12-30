import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:path/path.dart' as p;

import 'helpers/mock_path_provider.dart';

/// setRootDirectory（切换数据保存目录）的回归测试。
///
/// 背景：曾出现「设置新的保存目录后，原有日记被清空」的严重数据丢失 bug，
/// 根因是从一个空的配置目录做迁移，真实数据被留在旧位置且目标被覆盖。
/// 下面每个用例都对应一条「绝不能再退化」的约束。
void main() {
  late Directory origCwd;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory oldRoot;
  late Directory newRoot;

  /// 往目录里写一份 diaries.json
  void writeDiaries(Directory dir, List<Diary> diaries) {
    File(p.join(dir.path, 'diaries.json'))
        .writeAsStringSync(jsonEncode(diaries.map((d) => d.toMap()).toList()));
  }

  List<Map<String, dynamic>> readDiaries(Directory dir) {
    final f = File(p.join(dir.path, 'diaries.json'));
    if (!f.existsSync()) return [];
    final parsed = jsonDecode(f.readAsStringSync());
    if (parsed is! List) return [];
    return parsed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Diary sample(int id, {String title = '标题'}) => Diary(
        id: id,
        uuid: Diary.generateUuid(),
        title: title,
        content: '内容-$id',
        date: '2026-08-02',
        category: '默认',
      );

  setUp(() {
    origCwd = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_mig_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_mig_home_');
    oldRoot = Directory.systemTemp.createTempSync('jn_mig_old_');
    newRoot = Directory.systemTemp.createTempSync('jn_mig_new_');
    // cwd 指向临时目录，避免 ConfigService 读到项目根的 config.json
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    // 直接指定旧根目录，跳过 config 查找，让用例聚焦在迁移行为上
    DiaryService.resetForTest(rootDirectory: oldRoot.path);
  });

  tearDown(() {
    Directory.current = origCwd;
    DiaryService.resetForTest();
    for (final d in [oldRoot, newRoot, tempHome, tempDocs]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test('迁移后日记完整搬到新目录，且内容一字不差', () async {
    writeDiaries(oldRoot, [sample(1, title: 'JingerNote诞生'), sample(2)]);

    await DiaryService.setRootDirectory(newRoot.path);

    final moved = readDiaries(newRoot);
    expect(moved.length, 2, reason: '两条日记都应迁移过去');
    expect(moved.map((d) => d['title']), contains('JingerNote诞生'));
    // 新格式：正文存于 diaries/<folder>/content.md（切换目录后同样要一字不差）
    final folder1 = moved.firstWhere((d) => d['id'] == 1)['folder'] as String;
    final md = File(p.join(newRoot.path, 'diaries', folder1, 'content.md'));
    expect(md.existsSync(), isTrue, reason: 'content.md 应随目录切换迁入新根');
    expect(md.readAsStringSync(), '内容-1');
  });

  test('迁移后源目录的数据文件被清理（是移动不是复制）', () async {
    writeDiaries(oldRoot, [sample(1)]);

    await DiaryService.setRootDirectory(newRoot.path);

    expect(File(p.join(oldRoot.path, 'diaries.json')).existsSync(), isFalse);
  });

  test('images/ 子目录及其文件一并迁移', () async {
    writeDiaries(oldRoot, [sample(1)]);
    final imagesDir = Directory(p.join(oldRoot.path, 'images'))
      ..createSync(recursive: true);
    File(p.join(imagesDir.path, 'a.png')).writeAsBytesSync([1, 2, 3]);
    // 嵌套子目录也要递归复制
    final nested = Directory(p.join(imagesDir.path, 'sub'))..createSync();
    File(p.join(nested.path, 'b.png')).writeAsBytesSync([4, 5]);

    await DiaryService.setRootDirectory(newRoot.path);

    expect(File(p.join(newRoot.path, 'images', 'a.png')).existsSync(), isTrue);
    expect(
      File(p.join(newRoot.path, 'images', 'a.png')).readAsBytesSync(),
      [1, 2, 3],
    );
    expect(
      File(p.join(newRoot.path, 'images', 'sub', 'b.png')).existsSync(),
      isTrue,
    );
    expect(Directory(p.join(oldRoot.path, 'images')).existsSync(), isFalse);
  });

  test('回归：源目录为空时，绝不清空目标目录里已有的日记', () async {
    // 这正是当初丢数据的场景：旧目录（配置目录）是空的
    writeDiaries(newRoot, [sample(99, title: '目标已有的珍贵日记')]);

    await DiaryService.setRootDirectory(newRoot.path);

    final kept = readDiaries(newRoot);
    expect(kept.length, 1, reason: '目标数据必须原封不动');
    expect(kept.first['title'], '目标已有的珍贵日记');
  });

  test('两边都有数据时按 id 合并，双方都不丢', () async {
    writeDiaries(oldRoot, [sample(1, title: '旧A'), sample(2, title: '旧B')]);
    writeDiaries(newRoot, [sample(2, title: '新B'), sample(3, title: '新C')]);

    await DiaryService.setRootDirectory(newRoot.path);

    final merged = readDiaries(newRoot);
    final ids = merged.map((d) => d['id']).toSet();
    expect(ids, {1, 2, 3}, reason: '三条 id 都要在，不能互相覆盖');
    expect(merged.length, 3, reason: '同 id 只保留一份，不重复');
    expect(
      merged.firstWhere((d) => d['id'] == 2)['title'],
      '旧B',
      reason: 'id 冲突时以源目录（用户当前正在用的数据）为准',
    );
  });

  test('新旧目录相同（含尾部分隔符差异）时直接返回，数据不动', () async {
    writeDiaries(oldRoot, [sample(1, title: '不该被动')]);
    final sameWithSep = '${oldRoot.path}${p.separator}';

    await DiaryService.setRootDirectory(sameWithSep);

    final kept = readDiaries(oldRoot);
    expect(kept.length, 1);
    expect(kept.first['title'], '不该被动');
  });

  test('迁移后旧数据目录被彻底清理：数据、陈旧 config 都删除', () async {
    writeDiaries(oldRoot, [sample(1)]);
    File(p.join(oldRoot.path, 'config.json')).writeAsStringSync('{"a":1}');

    await DiaryService.setRootDirectory(newRoot.path);

    // 旧目录不应再有日记数据
    expect(File(p.join(oldRoot.path, 'diaries.json')).existsSync(), isFalse);
    // 旧数据目录里的陈旧 config.json 也一并清掉
    expect(File(p.join(oldRoot.path, 'config.json')).existsSync(), isFalse);
    // 真正生效的配置（data_directory）已指向新目录
    final realConfig = File(p.join(tempDocs.path, 'config.json'));
    expect(realConfig.existsSync(), isTrue);
    final cfg = jsonDecode(realConfig.readAsStringSync());
    expect(cfg['data_directory'], newRoot.path);
  });

  test('旧目录只含应用数据时，迁移后旧目录本身被删除', () async {
    writeDiaries(oldRoot, [sample(1)]);

    await DiaryService.setRootDirectory(newRoot.path);

    expect(oldRoot.existsSync(), isFalse,
        reason: '数据已全部迁走且旧目录已空，应被移除，不留残留');
  });

  test('旧目录里的其它文件也随数据一起迁走，旧目录随后清空并删除', () async {
    writeDiaries(oldRoot, [sample(1)]);
    File(p.join(oldRoot.path, 'notes.txt')).writeAsStringSync('hello');

    await DiaryService.setRootDirectory(newRoot.path);

    // 日记数据已迁走
    expect(File(p.join(oldRoot.path, 'diaries.json')).existsSync(), isFalse);
    // 旧目录里的其它文件也一并迁到了新目录（迁移是「移动」语义）
    final moved = File(p.join(newRoot.path, 'notes.txt'));
    expect(moved.existsSync(), isTrue);
    expect(moved.readAsStringSync(), 'hello');
    // 旧目录已无任何内容，应被删除，不留残留
    expect(oldRoot.existsSync(), isFalse);
  });

  test('新目录不存在时自动创建并完成迁移', () async {
    writeDiaries(oldRoot, [sample(1, title: '自动建目录')]);
    final notExist = Directory(p.join(newRoot.path, 'nested', 'deep'));
    expect(notExist.existsSync(), isFalse);

    await DiaryService.setRootDirectory(notExist.path);

    expect(notExist.existsSync(), isTrue);
    expect(readDiaries(notExist).first['title'], '自动建目录');
  });

  test('端到端：迁移完成后 getDiaries 立即读到新目录的数据', () async {
    writeDiaries(oldRoot, [sample(1, title: '端到端'), sample(2)]);

    await DiaryService.setRootDirectory(newRoot.path);
    final list = await DiaryService.getDiaries();

    expect(list.length, 2);
    expect(list.any((d) => d.title == '端到端'), isTrue);
    expect(DiaryService.cachedRootDirectory, newRoot.path);
  });

  test('迁移后新增日记写入的是新目录', () async {
    writeDiaries(oldRoot, [sample(1)]);

    await DiaryService.setRootDirectory(newRoot.path);
    await DiaryService.addDiary(sample(7, title: '迁移后新增'));

    final inNew = readDiaries(newRoot);
    expect(inNew.map((d) => d['id']), containsAll([1, 7]));
  });

  test('源目录里的任意其他文件也会被搬走（不遗漏用户文件）', () async {
    File(p.join(oldRoot.path, 'notes.txt')).writeAsStringSync('hello');

    await DiaryService.setRootDirectory(newRoot.path);

    final dest = File(p.join(newRoot.path, 'notes.txt'));
    expect(dest.existsSync(), isTrue);
    expect(dest.readAsStringSync(), 'hello');
  });

  test('回归：旧根为文件系统根 "/" 时不崩溃、不迁移，直接切换到新根', () async {
    // 复现真机 bug：安卓上 _resolveWritableDir 兜底偶发退化为 '/'，
    // 切换目录时若对 '/' 列目录会抛
    // PathAccessException: Directory listing failed. Path='/' (errno=13)。
    // 修复后旧根为 '/' 应跳过迁移，直接把数据根切到新目录，且绝不崩溃。
    DiaryService.resetForTest(rootDirectory: '/');

    await DiaryService.setRootDirectory(newRoot.path);

    expect(DiaryService.cachedRootDirectory, newRoot.path,
        reason: '旧根为 "/" 时应直接切换到新根');
  });

  test('回归：旧根为文件系统根 "/" 时不会误删系统根下的内容', () async {
    // 护栏必须确保既不列 '/' 也不删 '/'，避免把系统根目录当「旧数据目录」清空。
    DiaryService.resetForTest(rootDirectory: '/');

    // 不应抛异常，也不应尝试删除文件系统根。
    await DiaryService.setRootDirectory(newRoot.path);

    expect(DiaryService.cachedRootDirectory, newRoot.path);
  });

  test('回归：目标目录含残缺 diaries.json 时切换不崩溃，并以源数据覆盖恢复', () async {
    // 复现真机 bug：之前失败的写入在「JingerNoteData」文件夹留下了残缺的
    // diaries.json，切到该目录时 _mergeJsonAcross 解析它抛 FormatException
    // （Invalid character at character 77），导致「设置失败」。
    // 修复后：目标文件损坏应被忽略，用源目录（用户真正的日记）覆盖恢复，绝不崩溃。
    writeDiaries(oldRoot, [sample(1, title: '要被救回的日记')]);
    File(p.join(newRoot.path, 'diaries.json'))
        .writeAsStringSync('{ 这不是合法 JSON，是被旧版失败写入损坏的文件 ]][[');

    // 不应抛异常（之前在此处抛 FormatException）。
    await DiaryService.setRootDirectory(newRoot.path);

    // 目标目录的损坏文件已被源数据覆盖恢复，旧日记完好保留。
    final recovered = readDiaries(newRoot);
    expect(recovered.length, 1, reason: '损坏文件应被源数据覆盖，旧日记不可丢');
    expect(recovered.first['title'], '要被救回的日记');
  });
}
