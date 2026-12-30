import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';

void main() {
  group('Diary 模型', () {
    test('toMap / fromMap 往返一致', () {
      final diary = Diary(
        id: 1,
        uuid: 'abc123',
        title: '我的日记',
        content: '# 标题\n内容',
        date: '2026-07-30',
        updatedAt: '2026-08-21T10:30:00.000',
        tags: ['生活', '随笔'],
        category: '生活',
        folder: 'abc123',
      );

      final map = diary.toMap();
      final restored = Diary.fromMap(map);

      expect(restored.id, 1);
      expect(restored.uuid, 'abc123');
      expect(restored.title, '我的日记');
      expect(restored.content, '# 标题\n内容');
      expect(restored.date, '2026-07-30');
      expect(restored.updatedAt, '2026-08-21T10:30:00.000');
      expect(restored.tags, ['生活', '随笔']);
      expect(restored.category, '生活');
      expect(restored.folder, 'abc123');
    });

    test('toMetaMap 不含正文，但含更新时间与标签', () {
      final diary = Diary(
        id: 1,
        uuid: 'abc123',
        title: 't',
        content: '正文',
        date: '2026-07-30',
        updatedAt: '2026-08-21T10:30:00.000',
        tags: ['a'],
        category: '默认',
        folder: 'abc123',
      );

      final meta = diary.toMetaMap();
      expect(meta.containsKey('content'), isFalse,
          reason: '元数据索引不内嵌正文');
      expect(meta['updatedAt'], '2026-08-21T10:30:00.000');
      expect(meta['tags'], ['a']);
      expect(meta['folder'], 'abc123');
    });

    test('fromMap 缺失字段使用默认值', () {
      final diary = Diary.fromMap({'id': 7});

      expect(diary.uuid, isNotEmpty);
      expect(diary.title, '未命名');
      expect(diary.content, '');
      expect(diary.category, '默认');
      expect(diary.date, isNotEmpty);
      expect(diary.updatedAt, diary.date,
          reason: '缺 updatedAt 时回退为创建日期');
      expect(diary.tags, isEmpty);
    });

    test('fromMap 支持字符串 id', () {
      final diary = Diary.fromMap({'id': '42', 'title': 'x'});
      expect(diary.id, 42);
    });

    test('generateUuid 格式为 16 位十六进制', () {
      final uuid = Diary.generateUuid();
      expect(uuid, matches(RegExp(r'^[0-9a-f]{16}$')));
    });
  });
}
