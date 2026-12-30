import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:image_picker/image_picker.dart';

import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/theme/app_theme.dart';
import 'package:jingernote/utils/clipboard_image.dart';
import 'package:jingernote/utils/editor_helpers.dart';
import 'package:jingernote/utils/markdown_view.dart';

// 条件导入：仅在Web平台导入web_image_picker
import 'package:jingernote/utils/web_image_picker.dart'
    if (dart.library.io) 'package:jingernote/utils/platform_stub.dart';

/// 自动保存状态：顶栏只显示轻量文字，不打断写作。
enum _SaveStatus { idle, pending, saving, saved, error }

class EditPage extends StatefulWidget {
  final Diary? diary;
  final List<String>? categories;

  /// 新建日记时默认进入的文件夹（类别）；为 null 时用「默认」。
  final String? initialCategory;

  /// 仅供测试注入剪贴板读取器，默认读系统剪贴板。
  final Future<ClipboardPastePayload> Function()? clipboardReaderOverride;

  const EditPage({
    super.key,
    this.diary,
    this.categories,
    this.initialCategory,
    this.clipboardReaderOverride,
  });

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> with WidgetsBindingObserver {
  /// 停止输入后触发自动保存的防抖间隔。
  static const Duration autosaveDelay = Duration(milliseconds: 700);

  late TextEditingController _titleController;
  late TextEditingController _contentController;
  final ImagePicker _picker = ImagePicker();
  int _viewMode = 0; // 0: 编辑, 1: 预览
  String _selectedCategory = '默认';

  /// 新建日记的 uuid（进入页面即生成，保证编辑期间粘贴的图片能落到
  /// 一个稳定的文件夹，自动保存/离开都有确定归属）。
  late final String _diaryUuid;

  /// 当前日记文件夹名：编辑已有日记时为存储的 folder；新建时为编辑期间
  /// 首次插入图片时创建的 uuid。
  String? _diaryFolder;

  /// 已落盘的日记：新建首次自动保存后填入，后续自动保存走 updateDiary，
  /// 避免反复新增产生重复记录。
  Diary? _activeDiary;

  _SaveStatus _saveStatus = _SaveStatus.idle;
  Timer? _autosaveTimer;
  bool _pendingSave = false;
  bool _saving = false;

  /// 标签列表与标签输入状态。
  late List<String> _tags;
  bool _editingTag = false;
  final TextEditingController _tagController = TextEditingController();

  /// 斜杠菜单开关（防止输入时重复弹出）与选区格式条开关。
  bool _slashMenuOpen = false;
  bool _showFormatBar = false;
  final ScrollController _contentScroll = ScrollController();

  List<String> get _categoryOptions =>
      widget.categories ?? ['默认', '工作', '生活', '学习', '其他'];

  /// 确保新建日记的文件夹已确定（首次插入图片时创建）；返回当前文件夹名。
  String? _ensureFolder() {
    if (widget.diary != null) return widget.diary!.folder;
    _diaryFolder ??= _diaryUuid;
    return _diaryFolder;
  }

  /// 新建日记且完全空白时，清理编辑期间创建的临时文件夹（可能含粘贴的图片）。
  Future<void> _cleanupUnsavedFolder() async {
    if (widget.diary != null || _activeDiary != null || _diaryFolder == null) {
      return;
    }
    try {
      await DiaryService.deleteDiaryFolderIfExists(_diaryFolder!);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _titleController = TextEditingController(text: widget.diary?.title ?? '');
    _contentController =
        TextEditingController(text: widget.diary?.content ?? '');
    _selectedCategory = widget.diary?.category ??
        widget.initialCategory ??
        '默认';
    if (!_categoryOptions.contains(_selectedCategory)) {
      _selectedCategory = _categoryOptions.first;
    }
    // 必须拷贝一份可变列表：Diary.tags 可能来自不可变列表（旧数据/常量），
    // 直接 add/remove 会抛 UnsupportedError。
    _tags = List<String>.from(widget.diary?.tags ?? const <String>[]);
    _diaryUuid = widget.diary?.uuid ?? Diary.generateUuid();
    _diaryFolder = widget.diary?.folder;
    _activeDiary = widget.diary;

    // 标题/正文任一变化都要触发自动保存；正文额外检查斜杠与选区格式条。
    _titleController.addListener(_onTitleChanged);
    _contentController.addListener(_onContentChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _commitSave();
    }
    super.didChangeAppLifecycleState(state);
  }

  void _onTitleChanged() {
    _scheduleSave();
    if (mounted) setState(() {});
  }

  void _onContentChanged() {
    _scheduleSave();
    if (!mounted) return;
    final caret = _contentController.selection.baseOffset;
    if (!_slashMenuOpen &&
        caret >= 0 &&
        isSlashTrigger(_contentController.text, caret)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_slashMenuOpen) _openInsertSheet();
      });
    }
    final sel = _contentController.selection;
    final showBar = _viewMode == 0 && sel.isValid && sel.start != sel.end;
    if (showBar != _showFormatBar) {
      setState(() => _showFormatBar = showBar);
    }
  }

  // ── 自动保存 ──────────────────────────────────────────────────────

  void _scheduleSave() {
    _pendingSave = true;
    if (!_saving && _saveStatus != _SaveStatus.pending && mounted) {
      setState(() => _saveStatus = _SaveStatus.pending);
    }
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(autosaveDelay, _commitSave);
  }

  Future<void> _commitSave() async {
    _autosaveTimer?.cancel();
    if (!_pendingSave || _saving) return;
    _pendingSave = false;
    _saving = true;
    if (mounted) setState(() => _saveStatus = _SaveStatus.saving);
    try {
      await _writeNow();
      if (mounted) setState(() => _saveStatus = _SaveStatus.saved);
    } catch (e) {
      debugPrint('自动保存失败: $e');
      if (mounted) setState(() => _saveStatus = _SaveStatus.error);
    } finally {
      _saving = false;
      if (mounted && _pendingSave) _scheduleSave();
    }
  }

  /// 真正的落盘逻辑，不调用 setState，因此也可在 dispose 中安全触发。
  Future<void> _writeNow() async {
    final title = _titleController.text;
    final content = _contentController.text;
    if (_activeDiary == null &&
        !hasEditorContent(
          title: title,
          content: content,
          category: _selectedCategory,
          tags: _tags,
        )) {
      await _cleanupUnsavedFolder();
      return;
    }

    final now = DateTime.now();
    final date = now.toString().split(' ')[0];
    final folder = _ensureFolder();
    final current = _activeDiary;
    if (current == null) {
      final diary = Diary(
        id: now.millisecondsSinceEpoch,
        uuid: _diaryUuid,
        title: title,
        content: content,
        date: date,
        category: _selectedCategory,
        tags: List<String>.of(_tags),
        folder: folder,
      );
      await DiaryService.addDiary(diary);
      _activeDiary = diary;
    } else {
      final updated = current.copyWith(
        title: title,
        content: content,
        category: _selectedCategory,
        tags: List<String>.of(_tags),
      );
      await DiaryService.updateDiary(updated);
      _activeDiary = updated;
    }
  }

  // ── 图片与插入 ────────────────────────────────────────────────────

  Future<void> _pickImage() async {
    if (kIsWeb) {
      final base64Data = await pickImageWeb();
      if (base64Data != null) {
        _insertAtCursor('![Image]($base64Data)\n');
      }
      return;
    }
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      // 复制进当前日记文件夹的 images/，插入相对引用（保证换目录/迁移后仍可访问）。
      try {
        final bytes = await image.readAsBytes();
        final ext = image.name.contains('.')
            ? image.name.split('.').last.toLowerCase()
            : 'png';
        final folder = _ensureFolder();
        final markdown =
            await saveImageBytesToDataDir(bytes, ext, folder: folder);
        if (markdown != null) _insertAtCursor('$markdown\n');
      } catch (e) {
        debugPrint('添加图片失败: $e');
      }
    }
  }

  Future<ClipboardPastePayload> _readClipboard() =>
      widget.clipboardReaderOverride != null
          ? widget.clipboardReaderOverride!()
          : readSystemClipboardPaste();

  /// 从剪贴板粘贴图片：复制到当前日记文件夹并插入 Markdown 图片标记。
  Future<void> _pasteImage() async {
    final payload = await _readClipboard();
    if (!mounted) return;
    if (!payload.hasImage) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('剪贴板里没有图片')),
      );
      return;
    }
    final markdown = await saveImageBytesToDataDir(
      payload.imageBytes!,
      payload.imageExt!,
      folder: _ensureFolder(),
    );
    if (markdown != null && mounted) _insertAtCursor('$markdown\n');
  }

  /// Ctrl/Cmd+V 智能粘贴：剪贴板有图片则落盘并插入图片，
  /// 否则按普通文本插入光标/替换选区。
  /// 接管文本分支是必要的：CallbackShortcuts 匹配后会消费按键，
  /// 若不自己补上纯文本粘贴，文本复制粘贴就会失效。
  Future<void> _handlePasteShortcut(TextEditingController target) async {
    if (_viewMode != 0) return;
    final payload = await _readClipboard();
    if (!mounted) return;

    if (payload.hasImage) {
      final markdown = await saveImageBytesToDataDir(
        payload.imageBytes!,
        payload.imageExt!,
        folder: _ensureFolder(),
      );
      if (markdown != null && mounted) _insertAtCursor('$markdown\n');
      return;
    }
    if (!payload.hasText) return;

    final sel = target.selection;
    final result = insertPlainText(
      target.text,
      sel.isValid ? sel.start : -1,
      sel.isValid ? sel.end : -1,
      payload.text!,
    );
    target.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.caret),
    );
  }

  /// 给标题/正文包一层 Ctrl/Cmd+V 快捷键；标签输入框不在其中，
  /// 保持系统默认粘贴行为。
  Widget _withPasteShortcuts(Widget child, TextEditingController target) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () =>
            _handlePasteShortcut(target),
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () =>
            _handlePasteShortcut(target),
      },
      child: child,
    );
  }

  /// 在光标位置插入文本；若没有选区/焦点，则追加到末尾。
  void _insertAtCursor(String text) {
    final controller = _contentController;
    final position = controller.selection.baseOffset;
    final current = controller.text;
    late final String newText;
    late final int caret;
    if (position < 0 || position > current.length) {
      newText = '$current$text';
      caret = current.length + text.length;
    } else {
      newText = current.replaceRange(position, position, text);
      caret = position + text.length;
    }
    controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  /// 有触发的 `/` 时替换它和查询词；经 `＋` 按钮进入且没有 `/` 时，
  /// 直接在光标处（无焦点则末尾）插入片段。
  void _applySnippet(String snippet) {
    final text = _contentController.text;
    final caret = _contentController.selection.baseOffset.clamp(0, text.length);
    if (findSlashStart(text, caret) >= 0) {
      final result = applySlashInsert(text, caret, snippet);
      if (result.text != text) {
        _contentController.value = TextEditingValue(
          text: result.text,
          selection: TextSelection.collapsed(offset: result.caret),
        );
      }
      return;
    }
    if (snippet.isNotEmpty) _insertAtCursor(snippet);
  }

  /// 打开 `/` 与 `＋` 快速插入菜单。
  void _openInsertSheet() {
    if (_viewMode != 0 || _slashMenuOpen) return;
    _slashMenuOpen = true;
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => const _InsertSheet(),
    ).then((label) {
      if (!mounted) return;
      _slashMenuOpen = false;
      if (label == null) return;
      if (label == '图片') {
        _applySnippet('');
        _pickImage();
        return;
      }
      if (label == '表格') {
        _applySnippet('');
        _insertTable();
        return;
      }
      final option = kInsertOptions.firstWhere((o) => o.label == label);
      _applySnippet(option.snippet);
    });
  }

  /// 选中文字时，用 Markdown 标记包裹选区。
  void _applyInlineWrap(String marker) {
    final text = _contentController.text;
    final sel = _contentController.selection;
    if (!sel.isValid || sel.start == sel.end) return;
    final result = applyInlineWrap(text, sel.start, sel.end, marker);
    _contentController.value = TextEditingValue(
      text: result.text,
      selection:
          TextSelection(baseOffset: result.start, extentOffset: result.end),
    );
    setState(() => _showFormatBar = false);
  }

  Future<void> _insertTable() async {
    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) => const _TableDialog(),
    );

    if (result != null) {
      final rows = result['rows']!;
      final cols = result['cols']!;
      final tableMarkdown = _generateTableMarkdown(rows, cols);
      _insertAtCursor('\n$tableMarkdown\n');
    }
  }

  String _generateTableMarkdown(int rows, int cols) {
    final buffer = StringBuffer();

    buffer.write('|');
    for (int i = 1; i <= cols; i++) {
      buffer.write(' 列$i |');
    }
    buffer.writeln();

    buffer.write('|');
    for (int i = 0; i < cols; i++) {
      buffer.write(' --- |');
    }
    buffer.writeln();

    for (int r = 0; r < rows - 1; r++) {
      buffer.write('|');
      for (int c = 0; c < cols; c++) {
        buffer.write('  |');
      }
      buffer.writeln();
    }

    return buffer.toString();
  }

  /// 添加标签（去空白、去重）；已存在则忽略。
  void _addTag(String raw) {
    final t = raw.trim();
    setState(() {
      if (t.isNotEmpty && !_tags.contains(t)) {
        _tags.add(t);
        _scheduleSave();
      }
      _editingTag = false;
      _tagController.clear();
    });
  }

  /// 选择类别（纯元数据，不移动磁盘文件）。
  Future<void> _pickCategory() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text('选择文件夹',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final c in _categoryOptions)
              ListTile(
                leading: Icon(c == _selectedCategory
                    ? LucideIcons.check
                    : LucideIcons.folder,
                    color: c == _selectedCategory
                        ? Theme.of(context).colorScheme.primary
                        : null),
                title: Text(c),
                selected: c == _selectedCategory,
                onTap: () => Navigator.pop(context, c),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null && picked != _selectedCategory && mounted) {
      setState(() {
        _selectedCategory = picked;
        _scheduleSave();
      });
    }
  }

  /// 元数据行：类别 chip + 标签 chips + 「标签」入口。
  Widget _buildMetaRow(ColorScheme scheme) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ActionChip(
          avatar: Icon(LucideIcons.folder, size: 14,
              color: scheme.onSecondaryContainer),
          label: Text(_selectedCategory),
          visualDensity: VisualDensity.compact,
          backgroundColor: scheme.secondaryContainer,
          side: BorderSide.none,
          onPressed: _pickCategory,
        ),
        for (final t in _tags)
          InputChip(
            label: Text(t),
            visualDensity: VisualDensity.compact,
            side: BorderSide(color: scheme.outlineVariant),
            onDeleted: () => setState(() {
              _tags.remove(t);
              _scheduleSave();
            }),
            deleteIcon:
                Icon(LucideIcons.x, size: 14, color: scheme.onSurfaceVariant),
          ),
        if (_editingTag)
          SizedBox(
            width: 130,
            child: TextField(
              controller: _tagController,
              autofocus: true,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                hintText: '回车添加',
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onSubmitted: _addTag,
            ),
          )
        else
          ActionChip(
            avatar: const Icon(LucideIcons.plus, size: 14),
            label: Text(_tags.isEmpty ? '标签' : '添加标签'),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _editingTag = true),
          ),
      ],
    );
  }

  /// 无框输入框装饰：纸张式写作，不出现表单 label 与填充底色。
  InputDecoration _borderlessDecoration(String hint, ColorScheme scheme) {
    return InputDecoration(
      hintText: hint,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      isDense: true,
      contentPadding: EdgeInsets.zero,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant.withOpacity(0.55)),
    );
  }

  /// 选中文字时的 M3 inverseSurface 悬浮格式条。
  Widget _buildFormatBar(ColorScheme scheme) {
    return Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: scheme.inverseSurface,
        elevation: 3,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _formatButton(scheme, LucideIcons.bold, '加粗', '**'),
              _formatButton(scheme, LucideIcons.italic, '斜体', '*'),
              _formatButton(scheme, LucideIcons.strikethrough, '删除线', '~~'),
              _formatButton(scheme, LucideIcons.code, '行内代码', '`'),
            ],
          ),
        ),
      ),
    );
  }

  IconButton _formatButton(
      ColorScheme scheme, IconData icon, String tooltip, String marker) {
    return IconButton(
      icon: Icon(icon, size: 18),
      color: scheme.onInverseSurface,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      onPressed: () => _applyInlineWrap(marker),
    );
  }

  Widget _buildEditorBody(ColorScheme scheme, TextTheme textTheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _withPasteShortcuts(
          TextField(
            controller: _titleController,
            decoration: _borderlessDecoration('请输入标题', scheme),
            style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w400),
            textInputAction: TextInputAction.next,
          ),
          _titleController,
        ),
        const SizedBox(height: 12),
        _buildMetaRow(scheme),
        const SizedBox(height: 16),
        Expanded(
          child: Stack(
            children: [
              _withPasteShortcuts(
                TextField(
                  controller: _contentController,
                  scrollController: _contentScroll,
                  decoration: _borderlessDecoration(
                      '请输入正文… 输入 / 快速插入', scheme),
                  maxLines: null,
                  expands: true,
                  style: textTheme.bodyLarge?.copyWith(height: 1.8),
                  textAlignVertical: TextAlignVertical.top,
                ),
                _contentController,
              ),
              if (_showFormatBar)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _buildFormatBar(scheme),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewBody({
    required bool isEmpty,
    required String data,
    String? imageBase,
    String? title,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasTitle = title != null && title.trim().isNotEmpty;
    final empty = isEmpty && !hasTitle;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: empty
            ? Center(
                child: Text(
                  '预览为空，请先输入内容',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasTitle) ...[
                      Text(
                        title.trim(),
                        style: textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w400, height: 1.35),
                      ),
                      const SizedBox(height: 20),
                    ],
                    if (!isEmpty)
                      buildAppMarkdown(context, data, imageBase: imageBase),
                  ],
                ),
              ),
      ),
    );
  }

  /// 桌面宽屏的左侧目录（按 Markdown 标题自动生成）。
  Widget _buildOutline(ColorScheme scheme, TextTheme textTheme) {
    final items = parseMarkdownOutline(_contentController.text);
    return SizedBox(
      width: 180,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: scheme.outlineVariant)),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 20, 8, 20),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 10),
              child: Text('目录',
                  style: textTheme.labelLarge
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ),
            for (final item in items)
              Padding(
                padding: EdgeInsets.only(left: (item.level - 1) * 10.0),
                child: ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall),
                  onTap: () {
                    final max = _contentScroll.position.maxScrollExtent;
                    final total = _contentController.text.length;
                    if (max > 0 && total > 0) {
                      _contentScroll.jumpTo(
                        (item.offset / total).clamp(0.0, 1.0) * max,
                      );
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 底部轻量工具条：图标 + 字数；预览模式隐藏。
  Widget _buildBottomBar(ColorScheme scheme, TextTheme textTheme) {
    final count = _contentController.text.replaceAll(RegExp(r'\s'), '').length;
    return Material(
      color: scheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(LucideIcons.plus, size: 20),
                  tooltip: '插入内容块',
                  onPressed: _openInsertSheet,
                ),
                IconButton(
                  icon: const Icon(LucideIcons.list, size: 20),
                  tooltip: '段落样式',
                  onPressed: _openInsertSheet,
                ),
                IconButton(
                  icon: const Icon(LucideIcons.image, size: 20),
                  tooltip: '图片',
                  onPressed: _pickImage,
                ),
                IconButton(
                  icon: const Icon(LucideIcons.clipboardPaste, size: 20),
                  tooltip: '粘贴图片',
                  onPressed: _pasteImage,
                ),
                IconButton(
                  icon: const Icon(LucideIcons.table, size: 20),
                  tooltip: '表格',
                  onPressed: _insertTable,
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('$count 字',
                      style: textTheme.labelSmall
                          ?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaveStatus(ColorScheme scheme) {
    String text;
    IconData icon;
    if (_saveStatus == _SaveStatus.pending || _saveStatus == _SaveStatus.saving) {
      text = '保存中…';
      icon = LucideIcons.cloud;
    } else if (_saveStatus == _SaveStatus.error) {
      text = '保存失败';
      icon = LucideIcons.cloud;
    } else {
      text = '已保存';
      icon = LucideIcons.check;
    }
    final color = _saveStatus == _SaveStatus.error
        ? scheme.error
        : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _titleController.removeListener(_onTitleChanged);
    _contentController.removeListener(_onContentChanged);
    _autosaveTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    // 离开时仍有未落盘修改：立即写入，不因卸载而丢掉最后几个字。
    if (_pendingSave && !_saving) {
      unawaited(_writeNow());
    }
    _titleController.dispose();
    _contentController.dispose();
    _tagController.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final showOutline = MediaQuery.of(context).size.width >= 900 &&
        _viewMode == 0 &&
        parseMarkdownOutline(_contentController.text).isNotEmpty;

    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 4,
          actions: [
            _buildSaveStatus(scheme),
            IconButton(
              icon: Icon(_viewMode == 0 ? LucideIcons.eye : LucideIcons.pencil),
              tooltip: _viewMode == 0 ? '预览' : '编辑',
              onPressed: () => setState(() {
                _viewMode = _viewMode == 0 ? 1 : 0;
                _showFormatBar = false;
              }),
            ),
          ],
        ),
        body: _viewMode == 1
            ? _buildPreviewBody(
                isEmpty: _contentController.text.isEmpty,
                data: _contentController.text,
                imageBase: _diaryFolder,
                title: _titleController.text,
              )
            : Row(
                children: [
                  if (showOutline) _buildOutline(scheme, textTheme),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 20),
                          child: _buildEditorBody(scheme, textTheme),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
        bottomNavigationBar:
            _viewMode == 0 ? _buildBottomBar(scheme, textTheme) : null,
      ),
    );
  }
}

/// `/` 与 `＋` 快速插入菜单，支持输入关键词过滤。
class _InsertSheet extends StatefulWidget {
  const _InsertSheet();

  @override
  State<_InsertSheet> createState() => _InsertSheetState();
}

class _InsertSheetState extends State<_InsertSheet> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final options = filterInsertOptions(_query.text);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _query,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '/ 快速插入，输入名称或缩写',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                filled: true,
                fillColor: AppTheme.surfaceLow(scheme),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            // 明确高度上限，窄屏/软键盘弹出时选项列表在菜单内滚动，不会顶出屏幕。
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in options)
                      ListTile(
                        dense: true,
                        leading: SizedBox(
                          width: 34,
                          child: Center(
                            child: Text(option.icon,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: scheme.onSurfaceVariant)),
                          ),
                        ),
                        title: Text(option.label),
                        subtitle: Text(option.hint,
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                        onTap: () => Navigator.pop(context, option.label),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// M3 28dp 表格对话框：SegmentedButton 选行列 + tonal 色网格预览。
class _TableDialog extends StatefulWidget {
  const _TableDialog();

  @override
  State<_TableDialog> createState() => _TableDialogState();
}

class _TableDialogState extends State<_TableDialog> {
  int _rows = 3;
  int _cols = 3;
  static const _choices = [2, 3, 4, 5, 6];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('插入表格'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('行数',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            segments: [
              for (final n in _choices)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_rows},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _rows = s.first),
          ),
          const SizedBox(height: 14),
          Text('列数',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            segments: [
              for (final n in _choices)
                ButtonSegment(value: n, label: Text('$n')),
            ],
            selected: {_cols},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _cols = s.first),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceLow(scheme),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _buildPreviewTable(scheme),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, {'rows': _rows, 'cols': _cols}),
          child: const Text('插入'),
        ),
      ],
    );
  }

  Widget _buildPreviewTable(ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Table(
          border: TableBorder.all(color: scheme.outlineVariant),
          defaultColumnWidth: const FixedColumnWidth(32),
          children: List.generate(
            _rows.clamp(1, 5),
            (r) => TableRow(
              children: List.generate(
                _cols.clamp(1, 5),
                (c) => Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    height: 16,
                    color: r == 0 ? scheme.secondaryContainer : null,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('$_rows 行 × $_cols 列',
            style:
                TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
      ],
    );
  }
}
