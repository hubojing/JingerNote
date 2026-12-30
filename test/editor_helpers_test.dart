import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/editor_helpers.dart';

void main() {
  group('filterInsertOptions', () {
    test('空查询返回全部插入项', () {
      expect(filterInsertOptions('').length, kInsertOptions.length);
      expect(filterInsertOptions('  ').length, kInsertOptions.length);
    });

    test('按名称、缩写与语法提示过滤，忽略大小写', () {
      expect(filterInsertOptions('H2').single.label, '二级标题');
      expect(filterInsertOptions('todo').single.label, '待办清单');
      expect(filterInsertOptions('引用').single.label, '引用');
      expect(filterInsertOptions('>').single.label, '引用');
      expect(filterInsertOptions('不存在的块'), isEmpty);
    });
  });

  group('斜杠触发与插入', () {
    test('只有行首或空白后的斜杠才触发', () {
      expect(isSlashTrigger('/', 1), isTrue);
      expect(isSlashTrigger('正文\n/', 5), isTrue);
      expect(isSlashTrigger('正文 /', 5), isTrue);
      expect(isSlashTrigger('https://a.com', 8), isFalse);
      expect(isSlashTrigger('2026/12/29', 5), isFalse);
      expect(isSlashTrigger('正文', 2), isFalse);
    });

    test('applySlashInsert 替换斜杠与查询词并定位光标', () {
      const text = '今天\n/h2'; // 长度 6
      expect(text.length, 6);
      final r = applySlashInsert(text, 6, '## ');
      expect(r.text, '今天\n## ');
      expect(r.caret, 6);
      expect(r.text.substring(0, r.caret), '今天\n## ');
    });

    test('非触发位置不改动文本', () {
      final r = applySlashInsert('http://x', 6, '## ');
      expect(r.text, 'http://x');
      expect(r.caret, 6);
    });
  });

  group('applyInlineWrap', () {
    test('包裹选区并更新选区范围', () {
      final r = applyInlineWrap('今天天气好', 2, 4, '**');
      expect(r.text, '今天**天气**好');
      expect(r.text.substring(r.start, r.end), '天气');
    });

    test('重复包裹同一标记可取消', () {
      final wrapped = applyInlineWrap('今天天气好', 2, 4, '**');
      final unwrapped = applyInlineWrap(wrapped.text, wrapped.start, wrapped.end, '**');
      expect(unwrapped.text, '今天天气好');
      expect(unwrapped.start, 2);
      expect(unwrapped.end, 4);
    });

    test('空选区不改动文本', () {
      final r = applyInlineWrap('今天', 1, 1, '**');
      expect(r.text, '今天');
    });
  });

  group('parseMarkdownOutline', () {
    test('提取 1–3 级标题及其字符偏移', () {
      const md = '# 大标题\n正文\n## 小节\n- 列表\n### 细项';
      final items = parseMarkdownOutline(md);
      expect(items.length, 3);
      expect(items[0], const OutlineItem(1, '大标题', 0));
      expect(items[1].level, 2);
      expect(items[1].title, '小节');
      expect(md.substring(items[1].offset).startsWith('## 小节'), isTrue);
      expect(items[2].title, '细项');
    });

    test('忽略代码块内的井号行', () {
      const md = '```dart\n# 不是标题\n```\n## 真标题';
      final items = parseMarkdownOutline(md);
      expect(items.length, 1);
      expect(items.single.title, '真标题');
    });
  });

  group('hasEditorContent', () {
    test('完全空白的新建不值得落盘', () {
      expect(
        hasEditorContent(title: '   ', content: '\n', category: '默认', tags: const []),
        isFalse,
      );
    });

    test('标题、正文、类别或标签任一非空即落盘', () {
      expect(
        hasEditorContent(title: '有标题', content: '', category: '默认', tags: const []),
        isTrue,
      );
      expect(
        hasEditorContent(title: '', content: '有正文', category: '默认', tags: const []),
        isTrue,
      );
      expect(
        hasEditorContent(title: '', content: '', category: '生活', tags: const []),
        isTrue,
      );
      expect(
        hasEditorContent(title: '', content: '', category: '默认', tags: ['随笔']),
        isTrue,
      );
    });
  });

  group('insertPlainText（Ctrl/Cmd+V 纯文本分支）', () {
    test('光标处插入并定位光标到粘贴文本末尾', () {
      final r = insertPlainText('今天很好', 2, 2, '天气');
      expect(r.text, '今天天气很好');
      expect(r.caret, 4);
    });

    test('有选区时替换选区', () {
      final r = insertPlainText('今天很好', 2, 4, '真不错');
      expect(r.text, '今天真不错');
      expect(r.caret, 5);
    });

    test('无有效选区时追加到末尾', () {
      final r = insertPlainText('今天', -1, -1, '晴');
      expect(r.text, '今天晴');
      expect(r.caret, 3);
    });

    test('空文本不改动原文', () {
      final r = insertPlainText('今天', 2, 2, '');
      expect(r.text, '今天');
      expect(r.caret, 2);
    });
  });
}
