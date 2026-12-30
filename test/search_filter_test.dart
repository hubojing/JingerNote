import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/utils/search_filter.dart';

void main() {
  final diary = Diary(
    id: 1,
    uuid: 'u1',
    title: '海边旅行',
    content: '# 标题\nToday is **happy**, went to the seaside.',
    date: '2026-07-30',
    category: '生活',
  );

  test('匹配标题', () {
    expect(diaryMatchesQuery(diary, '海边'), isTrue);
  });

  test('匹配正文(去 Markdown 标记)', () {
    expect(diaryMatchesQuery(diary, 'happy'), isTrue);
    expect(diaryMatchesQuery(diary, '标题'), isTrue);
  });

  test('匹配类别', () {
    expect(diaryMatchesQuery(diary, '生活'), isTrue);
  });

  test('匹配日期', () {
    expect(diaryMatchesQuery(diary, '2026'), isTrue);
  });

  test('大小写不敏感', () {
    expect(diaryMatchesQuery(diary, 'HAPPY'), isTrue);
  });

  test('无匹配返回 false', () {
    expect(diaryMatchesQuery(diary, '工作'), isFalse);
  });

  test('空查询视为匹配全部', () {
    expect(diaryMatchesQuery(diary, '   '), isTrue);
    expect(diaryMatchesQuery(diary, ''), isTrue);
  });

  group('按更新时间倒序排序', () {
    Diary withUpdated(int id, String updatedAt) => Diary(
          id: id,
          uuid: 'u$id',
          title: 't$id',
          content: 'c',
          date: '2026-01-01',
          updatedAt: updatedAt,
          category: '默认',
        );

    test('最新更新的排最前面', () {
      final list = [
        withUpdated(1, '2026-08-01T10:00:00.000'),
        withUpdated(2, '2026-08-22T00:11:00.000'),
        withUpdated(3, '2026-08-10T08:00:00.000'),
      ]..sort(compareByUpdatedAtDesc);

      expect(list.map((d) => d.id).toList(), [2, 3, 1]);
    });

    test('缺 updatedAt 时回退用创建日期比较，不崩溃', () {
      final old = Diary(
        id: 1,
        uuid: 'u1',
        title: 't',
        content: 'c',
        date: '2026-01-01',
        category: '默认',
      );
      final fresh = withUpdated(2, '2026-08-22T00:00:00.000');

      expect(compareByUpdatedAtDesc(fresh, old), lessThan(0),
          reason: '有更新时间的应排在旧数据前面');
      expect(compareByUpdatedAtDesc(old, fresh), greaterThan(0));
      expect(compareByUpdatedAtDesc(old, old), 0);
    });
  });

  group('按标签过滤', () {
    final tagged = Diary(
      id: 2,
      uuid: 'u2',
      title: 't',
      content: 'c',
      date: '2026-01-01',
      category: '默认',
      tags: ['工作', '重要'],
    );

    test('命中标签返回 true', () {
      expect(diaryHasTag(tagged, '工作'), isTrue);
      expect(diaryHasTag(tagged, '重要'), isTrue);
    });

    test('未命中的标签返回 false', () {
      expect(diaryHasTag(tagged, '生活'), isFalse);
    });

    test('空标签视为匹配全部', () {
      expect(diaryHasTag(tagged, '  '), isTrue);
      expect(diaryHasTag(tagged, ''), isTrue);
    });
  });
}
