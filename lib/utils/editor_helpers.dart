/// 飞书式 Markdown 编辑器的纯逻辑，与 Flutter 控件解耦以便单元测试。
///
/// 所有插入/格式化操作都产出 Markdown 语法文本，底层存储仍是 `content.md`，
/// 不改变存储 v2 结构，也不影响全文搜索与同步。

/// `/` 与 `＋` 快速插入菜单中的一项。
class InsertOption {
  final String label;
  final String hint;
  final String keyword;
  final String snippet;

  /// 为空时表示该选项不由纯文本插入完成（例如表格需打开行列对话框）。
  final String icon;

  const InsertOption({
    required this.label,
    required this.hint,
    required this.keyword,
    required this.snippet,
    this.icon = '',
  });
}

const List<InsertOption> kInsertOptions = [
  InsertOption(
      label: '二级标题', hint: '## 标题', keyword: 'h2', snippet: '## ', icon: 'H2'),
  InsertOption(
      label: '一级标题', hint: '# 标题', keyword: 'h1', snippet: '# ', icon: 'H1'),
  InsertOption(
      label: '无序列表', hint: '- 列表项', keyword: 'list', snippet: '- ', icon: '≡'),
  InsertOption(
      label: '待办清单',
      hint: '- [ ] 待办',
      keyword: 'todo',
      snippet: '- [ ] ',
      icon: '☑'),
  InsertOption(
      label: '引用', hint: '> 引用内容', keyword: 'quote', snippet: '> ', icon: '❝'),
  InsertOption(
      label: '分割线', hint: '---', keyword: 'hr', snippet: '---\n', icon: '―'),
  InsertOption(
      label: '图片',
      hint: '从相册选图或直接粘贴',
      keyword: 'image',
      snippet: '![图片](images/',
      icon: '▧'),
  InsertOption(
      label: '表格', hint: '指定行列后插入', keyword: 'table', snippet: '', icon: '⊞'),
];

/// 按 `/` 后的输入过滤插入项；空查询返回全部。
List<InsertOption> filterInsertOptions(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return List<InsertOption>.of(kInsertOptions);
  return kInsertOptions
      .where((o) =>
          o.label.toLowerCase().contains(q) ||
          o.keyword.toLowerCase().contains(q) ||
          o.hint.toLowerCase().contains(q))
      .toList(growable: false);
}

bool _isBoundary(int codeUnit) =>
    codeUnit == 0 ||
    codeUnit == 10 || // \n
    codeUnit == 13 || // \r
    codeUnit == 32 || // space
    codeUnit == 9; // tab

/// 判断光标前是否刚输入了可触发菜单的 `/`：
/// 必须在行首或空白之后，避免 URL / 日期里的斜杠误触发。
bool isSlashTrigger(String text, int caret) {
  final end = caret.clamp(0, text.length);
  if (end == 0 || text.codeUnitAt(end - 1) != 47 /* / */) return false;
  return end == 1 || _isBoundary(text.codeUnitAt(end - 2));
}

/// 找到光标前最近一个位于行首或空白之后的 `/`（允许后面已输入查询词如 `/h2`）；
/// 没有则返回 -1。
int findSlashStart(String text, int caret) {
  final end = caret.clamp(0, text.length);
  for (var i = end - 1; i >= 0; i--) {
    final code = text.codeUnitAt(i);
    if (code == 47 /* / */ && (i == 0 || _isBoundary(text.codeUnitAt(i - 1)))) {
      return i;
    }
    if (i < end - 1 && _isBoundary(code)) break;
  }
  return -1;
}

/// 用 [snippet] 替换 `/查询词`，返回新文本与新光标位置。
({String text, int caret}) applySlashInsert(
    String text, int caret, String snippet) {
  final end = caret.clamp(0, text.length);
  final slash = findSlashStart(text, end);
  if (slash < 0) return (text: text, caret: end);
  final next = text.replaceRange(slash, end, snippet);
  return (text: next, caret: slash + snippet.length);
}

/// 用 [marker] 包裹选区（加粗 `**`、斜体 `*` 等），返回新文本与新选区。
({String text, int start, int end}) applyInlineWrap(
    String text, int start, int end, String marker) {
  final s = start.clamp(0, text.length);
  final e = end.clamp(s, text.length);
  if (s == e) return (text: text, start: s, end: e);
  // 已包裹则取消包裹，重复点同一格式不会叠加。
  if (s >= marker.length &&
      e + marker.length <= text.length &&
      text.substring(s - marker.length, s) == marker &&
      text.substring(e, e + marker.length) == marker) {
    return (
      text: text.replaceRange(e, e + marker.length, '').replaceRange(
          s - marker.length, s, ''),
      start: s - marker.length,
      end: e - marker.length,
    );
  }
  final next =
      text.replaceRange(e, e, marker).replaceRange(s, s, marker);
  return (text: next, start: s + marker.length, end: e + marker.length);
}

/// Markdown 标题解析出的目录项。
class OutlineItem {
  final int level;
  final String title;
  final int offset;

  const OutlineItem(this.level, this.title, this.offset);

  @override
  bool operator ==(Object other) =>
      other is OutlineItem &&
      other.level == level &&
      other.title == title &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(level, title, offset);
}

final RegExp _headingPattern = RegExp(r'^(#{1,3})\s+(.+?)\s*$');

/// 从 Markdown 正文提取 1–3 级标题生成目录，忽略代码块内的 `#` 行。
List<OutlineItem> parseMarkdownOutline(String content) {
  final items = <OutlineItem>[];
  var inFence = false;
  var offset = 0;
  for (final line in content.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      offset += line.length + 1;
      continue;
    }
    if (!inFence) {
      final match = _headingPattern.firstMatch(line);
      if (match != null) {
        items.add(OutlineItem(
          match.group(1)!.length,
          match.group(2)!.trim(),
          offset,
        ));
      }
    }
    offset += line.length + 1;
  }
  return items;
}

/// 把粘贴的纯文本插入光标处或替换选区，返回新文本与新光标位置。
/// [start]/[end] 为无效选区时追加到末尾。
({String text, int caret}) insertPlainText(
  String current,
  int start,
  int end,
  String pasted,
) {
  if (pasted.isEmpty) return (text: current, caret: start.clamp(0, current.length));
  final s = start < 0 ? current.length : start.clamp(0, current.length);
  final e = start < 0 ? current.length : end.clamp(s, current.length);
  final next = current.replaceRange(s, e, pasted);
  return (text: next, caret: s + pasted.length);
}

/// 新建日记是否已有值得自动落盘的内容。
/// 完全空白的新建不产生空记录，也不清理数据。
bool hasEditorContent({
  required String title,
  required String content,
  required String category,
  required List<String> tags,
}) {
  return title.trim().isNotEmpty ||
      content.trim().isNotEmpty ||
      category != '默认' ||
      tags.isNotEmpty;
}
