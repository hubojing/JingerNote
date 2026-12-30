import 'package:jingernote/models/diary.dart';

/// 判断一条日记是否匹配搜索关键词。
///
/// 匹配范围：标题 / 类别 / 日期(原始 YYYY-MM-DD) / 正文。
/// 正文会先去除常见 Markdown 标记（`# * _ ~ >` 等）再匹配，体验更友好。
/// 关键词会先 [String.trim] 并转小写，匹配本身大小写不敏感。
bool diaryMatchesQuery(Diary diary, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (diary.title.toLowerCase().contains(q)) return true;
  if (diary.category.toLowerCase().contains(q)) return true;
  if (diary.date.toLowerCase().contains(q)) return true;
  final plain = diary.content.replaceAll(RegExp(r'[*`_~>#\-]'), ' ').toLowerCase();
  return plain.contains(q);
}

/// 按更新时间倒序（最新更新的在最上面）。
/// 旧数据缺 updatedAt 时回退用创建日期比较，保证排序稳定。
int compareByUpdatedAtDesc(Diary a, Diary b) {
  final at = a.updatedAt.isEmpty ? a.date : a.updatedAt;
  final bt = b.updatedAt.isEmpty ? b.date : b.updatedAt;
  return bt.compareTo(at);
}

/// 判断一条日记是否带有指定标签。
bool diaryHasTag(Diary diary, String tag) {
  final t = tag.trim();
  if (t.isEmpty) return true;
  return diary.tags.contains(t);
}
