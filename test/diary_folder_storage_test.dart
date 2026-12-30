import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:path/path.dart' as p;

import 'helpers/mock_path_provider.dart';

/// 「每篇日记一个文件夹（纯 uuid 命名）」存储结构的回归测试。
///
/// 新格式（v3）：
/// ```
/// <root>/
///   diaries.json              # 纯元数据索引（无 content、有 folder/updatedAt/tags）
///   categories.json           # 持久化的文件夹（类别）列表
///   diaries/<16位uuid>/       # 每篇一个文件夹，以 uuid 命名（标题可改，uuid 稳定）
///     content.md              # Markdown 正文
///     images/                 # 该篇的图片
/// ```
/// 旧格式迁移：
/// - v1（diaries.json 内嵌正文 + 根 images/ 共享图库）→ 正文落盘、图片拷入文件夹；
/// - v2（文件夹名 <标题>_<uuid>）→ 文件夹安全重命名为纯 uuid；
/// - 缺 updatedAt → 补全为创建日期。
void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory rootDir;

  setUp(() async {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_fd_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_fd_home_');
    rootDir = Directory.systemTemp.createTempSync('jn_fd_root_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    DiaryService.resetForTest(rootDirectory: rootDir.path);
  });

  tearDown(() {
    Directory.current = origDir;
    DiaryService.resetForTest();
    for (final d in [rootDir, tempHome, tempDocs]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  Diary sample(int id, {String title = '标题', String content = '内容', String category = '默认'}) =>
      Diary(
        id: id,
        uuid: Diary.generateUuid(),
        title: title,
        content: content,
        date: '2026-08-21',
        category: category,
      );

  List<Map<String, dynamic>> readMeta() {
    final f = File(p.join(rootDir.path, 'diaries.json'));
    if (!f.existsSync()) return [];
    final parsed = jsonDecode(f.readAsStringSync());
    if (parsed is! List) return [];
    return parsed.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  test('addDiary：正文写入 diaries/<uuid>/content.md（文件夹名=纯uuid）', () async {
    final d = sample(1, title: '第一篇', content: '你好，世界');
    await DiaryService.addDiary(d);

    final md = File(p.join(rootDir.path, 'diaries', d.uuid, 'content.md'));
    expect(md.existsSync(), isTrue, reason: '正文必须落盘为 content.md');
    expect(md.readAsStringSync(), '你好，世界');
    expect(
      Directory(p.join(rootDir.path, 'diaries', '第一篇_${d.uuid}'))
          .existsSync(),
      isFalse,
      reason: '文件夹名不得包含标题',
    );
  });

  test('diaries.json 只存元数据：无 content、folder=uuid、含 updatedAt 与 tags', () async {
    await DiaryService.addDiary(sample(2, title: '元数据', content: '正文不在此'));

    final meta = readMeta();
    expect(meta.length, 1);
    expect(meta.first['content'], isNull,
        reason: '新格式 diaries.json 不再内嵌正文');
    expect(meta.first['folder'], meta.first['uuid'],
        reason: 'folder 必须等于 uuid');
    expect(meta.first['updatedAt'], isNotNull,
        reason: '新增时必须记录更新时间');
  });

  test('getDiaries 从 content.md 恢复正文', () async {
    await DiaryService.addDiary(sample(3, title: '恢复', content: '来自文件的内容'));

    DiaryService.resetForTest(rootDirectory: rootDir.path);
    final list = await DiaryService.getDiaries();

    expect(list.length, 1);
    expect(list.first.content, '来自文件的内容');
  });

  test('updateDiary：不重命名文件夹，刷新 updatedAt 且保留创建日期', () async {
    final d = sample(4, title: '旧标题', content: '内容');
    await DiaryService.addDiary(d);
    final firstMeta = readMeta().single;
    final createdAt = firstMeta['date'];

    // 往文件夹放一张图
    final imgDir = Directory(p.join(rootDir.path, 'diaries', d.uuid, 'images'));
    imgDir.createSync(recursive: true);
    File(p.join(imgDir.path, 'pic.png')).writeAsBytesSync([1, 2, 3]);

    await DiaryService.updateDiary(
      Diary(
        id: d.id,
        uuid: d.uuid,
        title: '新标题',
        content: '新内容',
        date: '2099-01-01', // 故意传错日期，验证服务层保留原创建日期
        category: '工作',
        folder: d.uuid,
        tags: ['a'],
      ),
    );

    // 文件夹仍叫 uuid，图片/正文完好
    expect(Directory(p.join(rootDir.path, 'diaries', d.uuid)).existsSync(),
        isTrue, reason: '标题变更不得改文件夹名');
    expect(
      File(p.join(rootDir.path, 'diaries', d.uuid, 'content.md'))
          .readAsStringSync(),
      '新内容',
    );
    expect(
      File(p.join(rootDir.path, 'diaries', d.uuid, 'images', 'pic.png'))
          .readAsBytesSync(),
      [1, 2, 3],
      reason: '更新不能丢图片',
    );

    final meta = readMeta().single;
    expect(meta['folder'], d.uuid);
    expect(meta['date'], createdAt,
        reason: '创建日期（发布时间）不得随编辑漂移');
    expect(meta['updatedAt'] != firstMeta['updatedAt'], isTrue,
        reason: '编辑后更新时间应刷新');
    expect(meta['tags'], ['a']);
    expect(meta['category'], '工作');
  });

  test('updateDiary：仅改标签/类别不刷新 updatedAt', () async {
    final d = sample(8, title: '标题', content: '内容', category: '默认');
    await DiaryService.addDiary(d);
    final firstMeta = readMeta().single;
    final oldUpdated = firstMeta['updatedAt'];

    await DiaryService.updateDiary(
      Diary(
        id: d.id,
        uuid: d.uuid,
        title: '标题', // 标题不变
        content: '内容', // 正文不变
        date: firstMeta['date'],
        category: '工作', // 仅改类别
        folder: d.uuid,
        tags: ['新标签'], // 仅改标签
      ),
    );

    final meta = readMeta().single;
    expect(meta['updatedAt'], oldUpdated,
        reason: '只改标签/类别不应刷新更新时间');
    expect(meta['category'], '工作', reason: '类别已更新');
    expect(meta['tags'], ['新标签'], reason: '标签已更新');
  });

  test('updateDiary：改标题或正文才刷新 updatedAt', () async {
    final d = sample(9, title: '标题', content: '内容', category: '默认');
    await DiaryService.addDiary(d);
    final firstMeta = readMeta().single;

    await DiaryService.updateDiary(
      d.copyWith(title: '新标题', content: '新内容'),
    );

    final meta = readMeta().single;
    expect(meta['updatedAt'] != firstMeta['updatedAt'], isTrue,
        reason: '改了标题/正文应刷新更新时间');
  });

  test('deleteDiary 删除文件夹与元数据', () async {
    final d = sample(5, title: '待删除');
    await DiaryService.addDiary(d);

    await DiaryService.deleteDiary(d.id);

    expect(
      Directory(p.join(rootDir.path, 'diaries', d.uuid)).existsSync(),
      isFalse,
    );
    expect(readMeta().isEmpty, isTrue);
  });

  test('clearAllDiaries 清空元数据并删除所有文件夹', () async {
    await DiaryService.addDiary(sample(6, title: 'A'));
    await DiaryService.addDiary(sample(7, title: 'B'));

    await DiaryService.clearAllDiaries();

    expect(readMeta().isEmpty, isTrue);
    expect(Directory(p.join(rootDir.path, 'diaries')).existsSync(), isFalse);
  });

  group('类别（文件夹）持久化', () {
    test('addCategory 写入 categories.json，getCategories 含默认', () async {
      await DiaryService.addCategory('工作');
      await DiaryService.addCategory('生活');
      await DiaryService.addCategory('工作'); // 去重

      final cats = await DiaryService.getCategories();
      expect(cats, containsAll(['默认', '工作', '生活']));
      expect(cats.where((c) => c == '工作').length, 1, reason: '不重复');

      final f = File(p.join(rootDir.path, 'categories.json'));
      expect(f.existsSync(), isTrue, reason: '空文件夹也要持久化，重启不消失');
    });

    test('重启后（重置缓存）持久化的文件夹仍在', () async {
      await DiaryService.addCategory('随笔');

      DiaryService.resetForTest(rootDirectory: rootDir.path);
      final cats = await DiaryService.getCategories();

      expect(cats, contains('随笔'), reason: '文件夹列表要跨重启持久');
    });
  });

  group('删除类别文件夹（数据转移至默认，不丢数据）', () {
    test('删除非空类别：日记改挂默认，类别从列表移除', () async {
      await DiaryService.addCategory('工作');
      await DiaryService.addDiary(sample(1, title: 'A', category: '工作'));
      await DiaryService.addDiary(sample(2, title: 'B', category: '工作'));
      await DiaryService.addDiary(sample(3, title: 'C', category: '默认'));

      await DiaryService.deleteCategory('工作');

      // 该类别不再存在于列表。
      final cats = await DiaryService.getCategories();
      expect(cats, isNot(contains('工作')));
      // 原「工作」下的两篇日记现挂在「默认」。
      final all = await DiaryService.getDiaries();
      final workDiaries =
          all.where((d) => d.category == '工作').toList();
      expect(workDiaries, isEmpty, reason: '已无日记属于被删类别');
      expect(all.where((d) => d.category == '默认').length, 3,
          reason: 'A/B 转移到默认，连同原 C 共 3 篇');
    });

    test('删除类别不丢正文与图片（磁盘文件夹不变）', () async {
      await DiaryService.addCategory('旅行');
      final d = sample(4, title: '游记', content: '正文内容', category: '旅行');
      await DiaryService.addDiary(d);
      // 往磁盘文件夹放一张图，模拟用户粘贴的图片。
      final imgDir =
          Directory(p.join(rootDir.path, 'diaries', d.uuid, 'images'));
      imgDir.createSync(recursive: true);
      File(p.join(imgDir.path, 'pic.png')).writeAsBytesSync([7, 7, 7]);

      await DiaryService.deleteCategory('旅行');

      // 重新加载（模拟重启），验证数据零丢失。
      DiaryService.resetForTest(rootDirectory: rootDir.path);
      final list = await DiaryService.getDiaries();
      expect(list.length, 1);
      expect(list.first.content, '正文内容');
      expect(list.first.category, '默认', reason: '类别改为默认');
      expect(
        File(p.join(rootDir.path, 'diaries', d.uuid, 'images', 'pic.png'))
            .readAsBytesSync(),
        [7, 7, 7],
        reason: '磁盘图片绝不能因删类别而丢失',
      );
    });

    test('「默认」类别不可删除（无副作用）', () async {
      await DiaryService.addDiary(sample(5, title: 'D'));

      await DiaryService.deleteCategory('默认');

      final cats = await DiaryService.getCategories();
      expect(cats, contains('默认'));
      final all = await DiaryService.getDiaries();
      expect(all.length, 1, reason: '日记不受影响');
      expect(all.first.category, '默认');
    });

    test('删除只有类别、无日记使用的类别：仅从列表移除', () async {
      await DiaryService.addCategory('空文件夹');

      await DiaryService.deleteCategory('空文件夹');

      final cats = await DiaryService.getCategories();
      expect(cats, isNot(contains('空文件夹')));
    });
  });

  group('旧版数据迁移（v1 → v3 / v2 → v3，绝不丢数据）', () {
    /// 构造旧版 v1 数据：diaries.json 内嵌正文 + 根 images/ 共享图库。
    void writeLegacyV1(List<Diary> diaries) {
      File(p.join(rootDir.path, 'diaries.json'))
          .writeAsStringSync(jsonEncode(diaries.map((d) => d.toMap()).toList()));
      final imgDir = Directory(p.join(rootDir.path, 'images'))
        ..createSync(recursive: true);
      File(p.join(imgDir.path, 'a.png')).writeAsBytesSync([9, 9]);
    }

    test('v1：正文迁入 content.md、图片拷进文件夹、diaries.json 瘦身', () async {
      final d = Diary(
        id: 100,
        uuid: Diary.generateUuid(),
        title: '旧日记',
        content: '开头 ![Image](images/a.png) 结尾',
        date: '2026-01-01',
        category: '默认',
      );
      writeLegacyV1([d]);

      final list = await DiaryService.getDiaries();

      expect(list.length, 1);
      expect(list.first.content, contains('![Image](images/a.png)'));

      final md =
          File(p.join(rootDir.path, 'diaries', d.uuid, 'content.md'));
      expect(md.existsSync(), isTrue, reason: 'content.md 应以 uuid 文件夹落盘');
      expect(md.readAsStringSync(), contains('images/a.png'));

      final img = File(
          p.join(rootDir.path, 'diaries', d.uuid, 'images', 'a.png'));
      expect(img.existsSync(), isTrue);
      expect(img.readAsBytesSync(), [9, 9]);

      final meta = readMeta();
      expect(meta.single['content'], isNull);
      expect(meta.single['folder'], d.uuid);
      expect(meta.single['updatedAt'], isNotNull, reason: '迁移补全更新时间');
    });

    test('v2：旧文件夹 <标题>_<uuid> 安全重命名为纯 uuid，且幂等', () async {
      final d = sample(200, title: '旧标题', content: '正文');
      // 构造 v2 布局：metadata(folder=标题_uuid) + diaries/标题_uuid/content.md
      final oldFolder = '旧标题_${d.uuid}';
      Directory(p.join(rootDir.path, 'diaries', oldFolder))
          .createSync(recursive: true);
      File(p.join(rootDir.path, 'diaries', oldFolder, 'content.md'))
          .writeAsStringSync('正文');
      Directory(p.join(rootDir.path, 'diaries', oldFolder, 'images'))
          .createSync(recursive: true);
      File(p.join(rootDir.path, 'diaries', oldFolder, 'images', 'b.png'))
          .writeAsBytesSync([7]);
      File(p.join(rootDir.path, 'diaries.json')).writeAsStringSync(
        jsonEncode([
          {
            'id': d.id,
            'uuid': d.uuid,
            'title': d.title,
            'date': d.date,
            'category': d.category,
            'folder': oldFolder,
          }
        ]),
      );

      final list = await DiaryService.getDiaries();

      expect(list.length, 1);
      expect(list.first.content, '正文');
      // 文件夹已重命名为 uuid，旧文件夹移除，图片保留
      expect(
        Directory(p.join(rootDir.path, 'diaries', oldFolder)).existsSync(),
        isFalse,
        reason: '旧标题_uuid 文件夹应被移走',
      );
      expect(
        File(p.join(rootDir.path, 'diaries', d.uuid, 'content.md'))
            .readAsStringSync(),
        '正文',
      );
      expect(
        File(p.join(rootDir.path, 'diaries', d.uuid, 'images', 'b.png'))
            .readAsBytesSync(),
        [7],
      );
      expect(readMeta().single['folder'], d.uuid);
      expect(readMeta().single['updatedAt'], d.date,
          reason: '迁移补全 updatedAt=创建日期');

      // 幂等：再加载一次不重复、不报错
      DiaryService.resetForTest(rootDirectory: rootDir.path);
      final again = await DiaryService.getDiaries();
      expect(again.length, 1);
    });

    test('迁移幂等：重复加载不产生重复条目', () async {
      final d = sample(201, title: '幂等', content: '正文');
      writeLegacyV1([d]);

      await DiaryService.getDiaries();
      DiaryService.resetForTest(rootDirectory: rootDir.path);
      final again = await DiaryService.getDiaries();

      expect(again.length, 1, reason: '迁移后再次加载不应翻倍');
      expect(readMeta().length, 1);
    });

    test('引用不存在的图片时迁移不中断，正文原样保留', () async {
      final d = Diary(
        id: 300,
        uuid: Diary.generateUuid(),
        title: '缺图',
        content: '![Image](images/nope.png) 正文',
        date: '2026-01-01',
        category: '默认',
      );
      File(p.join(rootDir.path, 'diaries.json'))
          .writeAsStringSync(jsonEncode([d.toMap()]));

      final list = await DiaryService.getDiaries();

      expect(list.length, 1);
      expect(list.first.content, contains('images/nope.png'),
          reason: '找不到的图片引用原样保留，不因单张图失败丢正文');
      expect(
        File(p.join(rootDir.path, 'diaries', d.uuid, 'content.md'))
            .existsSync(),
        isTrue,
      );
    });
  });
}
