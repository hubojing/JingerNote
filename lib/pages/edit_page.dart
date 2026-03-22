import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'dart:io';
import 'dart:html' as html;
import 'dart:convert';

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
  bool _isPreviewMode = false;
  bool _isSplitView = true;
  String _selectedCategory = '默认';

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.diary?.title ?? '');
    _contentController = TextEditingController(text: widget.diary?.content ?? '');
    _selectedCategory = widget.diary?.category ?? '默认';
    // 添加监听器，实时更新预览
    _contentController.addListener(() {
      setState(() {});
    });
  }

  Future<void> _pickImage() async {
    if (kIsWeb) {
      // Web平台使用FileReader来读取图片
      final input = html.FileUploadInputElement()
        ..accept = 'image/*';
      input.click();
      
      input.onChange.listen((event) {
        final file = input.files?.first;
        if (file != null) {
          final reader = html.FileReader();
          reader.readAsDataUrl(file);
          reader.onLoadEnd.listen((event) {
            final base64Data = reader.result as String;
            setState(() {
              _contentController.text += '![Image]($base64Data)\n';
            });
          });
        }
      });
    } else {
      // 移动平台和桌面平台使用image_picker
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      if (image != null) {
        // 处理图片，添加到内容中
        setState(() {
          _contentController.text += '![Image](${image.path})\n';
        });
      }
    }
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
      // 更新现有日记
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
      // 创建新日记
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
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.diary != null ? '编辑日记' : '新建日记'),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                _isSplitView = !_isSplitView;
              });
            },
            icon: Icon(_isSplitView ? Icons.view_column : Icons.view_week),
          ),
          IconButton(
            onPressed: () {
              setState(() {
                _isPreviewMode = !_isPreviewMode;
              });
            },
            icon: Icon(_isPreviewMode ? Icons.edit : Icons.visibility),
          ),
          IconButton(
            onPressed: _saveDiary,
            icon: const Icon(Icons.save),
          ),
        ],
      ),
      body: Padding(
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
            // 类别选择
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
                items: (widget.categories ?? ['默认', '工作', '生活', '学习', '其他']).map((category) {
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
              child: _isSplitView
                  ? Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _contentController,
                            decoration: const InputDecoration(
                              labelText: '内容 (支持Markdown)',
                              border: OutlineInputBorder(),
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
                            child: MarkdownBody(
                              data: _contentController.text,
                            ),
                          ),
                        ),
                      ],
                    )
                  : _isPreviewMode
                      ? Container(
                          decoration: BoxDecoration(
                            border: Border.all(),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.all(16),
                          child: MarkdownBody(
                            data: _contentController.text,
                          ),
                        )
                      : TextField(
                          controller: _contentController,
                          decoration: const InputDecoration(
                            labelText: '内容 (支持Markdown)',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                        ),
            ),
            const SizedBox(height: 16),
            if (!_isPreviewMode || _isSplitView)
              Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _pickImage,
                    icon: const Icon(Icons.image),
                    label: const Text('添加图片'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
