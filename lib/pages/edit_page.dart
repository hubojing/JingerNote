import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'dart:convert';

// 条件导入：仅在Web平台导入web_image_picker
import 'package:jingernote/utils/web_image_picker.dart'
    if (dart.library.io) 'package:jingernote/utils/platform_stub.dart';

class EditPage extends StatefulWidget {
  final Diary? diary;
  final List<String>? categories;

  const EditPage({super.key, this.diary, this.categories});

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late TextEditingController _titleController;
  late TextEditingController _contentController;
  final ImagePicker _picker = ImagePicker();
  int _viewMode = 0; // 0: 编辑, 1: 预览, 2: 分栏
  String _selectedCategory = '默认';
  bool _isSmallScreen = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.diary?.title ?? '');
    _contentController =
        TextEditingController(text: widget.diary?.content ?? '');
    _selectedCategory = widget.diary?.category ?? '默认';
    _contentController.addListener(() {
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.of(context).size.width;
    _isSmallScreen = width < 600;
    if (_isSmallScreen && _viewMode == 2) {
      _viewMode = 0;
    }
  }

  Future<void> _pickImage() async {
    if (kIsWeb) {
      final base64Data = await pickImageWeb();
      if (base64Data != null) {
        setState(() {
          _contentController.text += '![Image]($base64Data)\n';
        });
      }
    } else {
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      if (image != null) {
        setState(() {
          _contentController.text += '![Image](${image.path})\n';
        });
      }
    }
  }

  Future<void> _insertTable() async {
    final result = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) => _TableDialog(),
    );

    if (result != null) {
      final rows = result['rows']!;
      final cols = result['cols']!;
      final tableMarkdown = _generateTableMarkdown(rows, cols);
      setState(() {
        _contentController.text += '\n$tableMarkdown\n';
      });
    }
  }

  String _generateTableMarkdown(int rows, int cols) {
    final buffer = StringBuffer();

    // 表头
    buffer.write('|');
    for (int i = 1; i <= cols; i++) {
      buffer.write(' 列$i |');
    }
    buffer.writeln();

    // 分隔线
    buffer.write('|');
    for (int i = 0; i < cols; i++) {
      buffer.write(' --- |');
    }
    buffer.writeln();

    // 数据行
    for (int r = 0; r < rows - 1; r++) {
      buffer.write('|');
      for (int c = 0; c < cols; c++) {
        buffer.write('  |');
      }
      buffer.writeln();
    }

    return buffer.toString();
  }

  void _saveDiary() async {
    final title = _titleController.text;
    final content = _contentController.text;

    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入标题')),
      );
      return;
    }

    if (widget.diary != null) {
      await DiaryService.updateDiary(
        Diary(
          id: widget.diary!.id,
          uuid: widget.diary!.uuid,
          title: title,
          content: content,
          date: widget.diary!.date,
          category: _selectedCategory,
        ),
      );
    } else {
      await DiaryService.addDiary(
        Diary(
          id: DateTime.now().millisecondsSinceEpoch,
          uuid: Diary.generateUuid(),
          title: title,
          content: content,
          date: DateTime.now().toString().split(' ')[0],
          category: _selectedCategory,
        ),
      );
    }

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    _isSmallScreen = width < 600;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.diary != null ? '编辑日记' : '新建日记'),
        actions: [
          if (!_isSmallScreen) ...[
            IconButton(
              onPressed: () {
                setState(() {
                  _viewMode = _viewMode == 2 ? 0 : 2;
                });
              },
              icon: Icon(_viewMode == 2 ? Icons.view_column : Icons.view_week),
              tooltip: _viewMode == 2 ? '单栏' : '分栏',
            ),
            IconButton(
              onPressed: () {
                setState(() {
                  _viewMode = _viewMode == 1 ? 0 : 1;
                });
              },
              icon: Icon(_viewMode == 1 ? Icons.edit : Icons.visibility),
              tooltip: _viewMode == 1 ? '编辑' : '预览',
            ),
          ],
          IconButton(
            onPressed: _saveDiary,
            icon: const Icon(Icons.save),
            tooltip: '保存',
          ),
        ],
      ),
      body: _isSmallScreen ? _buildMobileLayout() : _buildDesktopLayout(),
    );
  }

  Widget _buildMobileLayout() {
    return Column(
      children: [
        Container(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            onTap: (index) {
              setState(() {
                _viewMode = index;
              });
            },
            tabs: const [
              Tab(icon: Icon(Icons.edit), text: '编辑'),
              Tab(icon: Icon(Icons.visibility), text: '预览'),
            ],
            indicatorColor: Theme.of(context).colorScheme.primary,
            labelColor: Theme.of(context).colorScheme.primary,
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              children: [
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: '标题',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: '类别',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButton<String>(
                    value: _selectedCategory,
                    onChanged: (value) {
                      setState(() {
                        _selectedCategory = value!;
                      });
                    },
                    items: (widget.categories ?? ['默认', '工作', '生活', '学习', '其他'])
                        .map((category) {
                      return DropdownMenuItem<String>(
                        value: category,
                        child: Text(category),
                      );
                    }).toList(),
                    isExpanded: true,
                    underline: const SizedBox(),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _viewMode == 0
                      ? TextField(
                          controller: _contentController,
                          decoration: const InputDecoration(
                            labelText: '内容 (支持Markdown)',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                        )
                      : Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.all(12),
                          width: double.infinity,
                          child: SingleChildScrollView(
                            child: MarkdownBody(
                              data: _contentController.text,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                if (_viewMode == 0)
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _pickImage,
                          icon: const Icon(Icons.image),
                          label: const Text('图片'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _insertTable,
                          icon: const Icon(Icons.table_chart),
                          label: const Text('表格'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: '标题',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: '类别',
              border: OutlineInputBorder(),
            ),
            child: DropdownButton<String>(
              value: _selectedCategory,
              onChanged: (value) {
                setState(() {
                  _selectedCategory = value!;
                });
              },
              items: (widget.categories ?? ['默认', '工作', '生活', '学习', '其他'])
                  .map((category) {
                return DropdownMenuItem<String>(
                  value: category,
                  child: Text(category),
                );
              }).toList(),
              isExpanded: true,
              underline: const SizedBox(),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _viewMode == 2
                ? Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _contentController,
                          decoration: const InputDecoration(
                            labelText: '内容 (支持Markdown)',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                          ),
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.all(16),
                          child: SingleChildScrollView(
                            child: MarkdownBody(
                              data: _contentController.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : _viewMode == 1
                    ? Container(
                        decoration: BoxDecoration(
                          border: Border.all(),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        width: double.infinity,
                        child: SingleChildScrollView(
                          child: MarkdownBody(
                            data: _contentController.text,
                          ),
                        ),
                      )
                    : TextField(
                        controller: _contentController,
                        decoration: const InputDecoration(
                          labelText: '内容 (支持Markdown)',
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                      ),
          ),
          const SizedBox(height: 16),
          if (_viewMode != 1)
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _pickImage,
                  icon: const Icon(Icons.image),
                  label: const Text('添加图片'),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: _insertTable,
                  icon: const Icon(Icons.table_chart),
                  label: const Text('插入表格'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TableDialog extends StatefulWidget {
  @override
  State<_TableDialog> createState() => _TableDialogState();
}

class _TableDialogState extends State<_TableDialog> {
  int _rows = 3;
  int _cols = 3;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('插入表格'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text('行数：'),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: _rows,
                items: List.generate(10, (i) => i + 1)
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                    .toList(),
                onChanged: (v) => setState(() => _rows = v!),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('列数：'),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: _cols,
                items: List.generate(10, (i) => i + 1)
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                    .toList(),
                onChanged: (v) => setState(() => _cols = v!),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text('预览：${_rows}行 × ${_cols}列'),
                const SizedBox(height: 8),
                _buildPreviewTable(),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context, {'rows': _rows, 'cols': _cols});
          },
          child: const Text('插入'),
        ),
      ],
    );
  }

  Widget _buildPreviewTable() {
    return Table(
      border: TableBorder.all(color: Colors.grey.shade400),
      defaultColumnWidth: const FixedColumnWidth(40),
      children: List.generate(
        _rows.clamp(1, 5),
        (r) => TableRow(
          children: List.generate(
            _cols.clamp(1, 5),
            (c) => Padding(
              padding: const EdgeInsets.all(4),
              child: Container(
                height: 20,
                color: r == 0 ? Colors.grey.shade200 : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
