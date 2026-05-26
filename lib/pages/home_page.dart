import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/pages/sync_page.dart';
import 'package:jingernote/pages/web_sync_page.dart'
    if (dart.library.io) 'package:jingernote/pages/sync_page_stub.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:file_picker/file_picker.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late List<Diary> _diaries;
  late List<String> _categories;
  String _selectedCategory = '全部';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDiaries();
  }

  void _loadDiaries() async {
    _diaries = await DiaryService.getDiaries();
    _categories = _getCategories();
    setState(() {
      _isLoading = false;
    });
  }

  List<String> _getCategories() {
    Set<String> categorySet = {'全部', '默认'};
    for (var diary in _diaries) {
      categorySet.add(diary.category);
    }
    return categorySet.toList();
  }

  List<Diary> _getFilteredDiaries() {
    List<Diary> filteredDiaries;
    if (_selectedCategory == '全部') {
      filteredDiaries = _diaries;
    } else {
      filteredDiaries = _diaries.where((diary) => diary.category == _selectedCategory).toList();
    }
    filteredDiaries.sort((a, b) => b.date.compareTo(a.date));
    return filteredDiaries;
  }

  void _addDiary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => EditPage(categories: _categories)),
    ).then((_) => _loadDiaries());
  }

  void _editDiary(Diary diary) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => EditPage(diary: diary, categories: _categories)),
    ).then((_) => _loadDiaries());
  }

  Future<void> _exportDiary(Diary diary) async {
    if (kIsWeb) {
      await DiaryService.exportDiary(diary, '');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导出成功')),
      );
      return;
    }
    
    final result = await FilePicker.platform.getDirectoryPath();
    if (result != null) {
      await DiaryService.exportDiary(diary, result);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导出成功')),
      );
    }
  }

  Future<void> _importDiary() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Web平台请使用导入菜单')),
      );
      return;
    }
    
    final result = await FilePicker.platform.getDirectoryPath();
    if (result != null) {
      await DiaryService.importDiary(result);
      _loadDiaries();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入成功')),
      );
    }
  }

  Future<void> _exportAllDiaries() async {
    if (kIsWeb) {
      await DiaryService.exportAllDiaries();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导出所有日记成功')),
      );
    }
  }

  Future<void> _importSingleDiary() async {
    if (kIsWeb) {
      await DiaryService.importSingleDiaryWeb();
      _loadDiaries();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入日记成功')),
      );
    }
  }

  Future<void> _importAllDiaries() async {
    if (kIsWeb) {
      await DiaryService.importAllDiariesWeb();
      _loadDiaries();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入所有日记成功')),
      );
    }
  }

  Future<void> _addCategory() async {
    String? newCategory = await showDialog<String>(
      context: context,
      builder: (context) {
        TextEditingController controller = TextEditingController();
        return AlertDialog(
          title: const Text('新建类别'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: '请输入类别名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );

    if (newCategory != null && newCategory.isNotEmpty) {
      _categories.add(newCategory);
      setState(() {});
    }
  }

  Future<void> _changeCategory(Diary diary) async {
    String? newCategory = await showDialog<String>(
      context: context,
      builder: (context) {
        return SimpleDialog(
          title: const Text('选择类别'),
          children: _categories.map((category) {
            return SimpleDialogOption(
              onPressed: () => Navigator.pop(context, category),
              child: Text(category),
            );
          }).toList(),
        );
      },
    );

    if (newCategory != null && newCategory != diary.category) {
      // 更新日记类别
      final updatedDiary = Diary(
        id: diary.id,
        uuid: diary.uuid,
        title: diary.title,
        content: diary.content,
        date: diary.date,
        category: newCategory,
      );
      await DiaryService.updateDiary(updatedDiary);
      _loadDiaries();
    }
  }

  Future<void> _setRootDirectory() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('此功能仅在Windows、Android和iOS平台可用')),
      );
      return;
    }

    final result = await FilePicker.platform.getDirectoryPath();
    if (result != null) {
      try {
        await DiaryService.setRootDirectory(result);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('保存目录设置成功')),
        );
        // 重新加载日记
        _loadDiaries();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('设置保存目录失败: $e')),
        );
      }
    }
  }

  void _openSyncPage() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SyncPage()),
    );
  }

  void _openWebSyncPage() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const WebSyncPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('JingerNote'),
        actions: [
          if (kIsWeb)
            IconButton(
              icon: const Icon(Icons.sync),
              tooltip: '数据同步',
              onPressed: _openWebSyncPage,
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'export_single') {
                // 这个在ListTile中处理
              } else if (value == 'export_all') {
                _exportAllDiaries();
              } else if (value == 'import_single') {
                _importSingleDiary();
              } else if (value == 'import_all') {
                _importAllDiaries();
              } else if (value == 'add_category') {
                _addCategory();
              } else if (value == 'set_root_directory') {
                _setRootDirectory();
              } else if (value == 'sync') {
                _openSyncPage();
              } else if (value == 'web_sync') {
                _openWebSyncPage();
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              if (kIsWeb)
                const PopupMenuItem<String>(
                  value: 'export_all',
                  child: ListTile(
                    leading: Icon(Icons.archive),
                    title: Text('导出所有日记'),
                  ),
                ),
              if (kIsWeb)
                const PopupMenuItem<String>(
                  value: 'import_single',
                  child: ListTile(
                    leading: Icon(Icons.upload_file),
                    title: Text('导入单个日记(.md)'),
                  ),
                ),
              if (kIsWeb)
                const PopupMenuItem<String>(
                  value: 'import_all',
                  child: ListTile(
                    leading: Icon(Icons.folder_zip),
                    title: Text('导入所有日记(.json)'),
                  ),
                ),
              const PopupMenuItem<String>(
                value: 'add_category',
                child: ListTile(
                  leading: Icon(Icons.create_new_folder),
                  title: Text('新建类别'),
                ),
              ),
              const PopupMenuItem<String>(
                value: 'set_root_directory',
                child: ListTile(
                  leading: Icon(Icons.folder),
                  title: Text('设置保存目录'),
                ),
              ),
              const PopupMenuItem<String>(
                value: 'sync',
                child: ListTile(
                  leading: Icon(Icons.sync),
                  title: Text('同步到电脑'),
                ),
              ),
              if (kIsWeb)
                const PopupMenuItem<String>(
                  value: 'web_sync',
                  child: ListTile(
                    leading: Icon(Icons.sync),
                    title: Text('数据同步'),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // 类别筛选器
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: DropdownButton<String>(
                    value: _selectedCategory,
                    onChanged: (value) {
                      setState(() {
                        _selectedCategory = value!;
                      });
                    },
                    items: _categories.map((category) {
                      return DropdownMenuItem<String>(
                        value: category,
                        child: Text(category),
                      );
                    }).toList(),
                  ),
                ),
                // 日记列表
                Expanded(
                  child: ListView.builder(
                    itemCount: _getFilteredDiaries().length,
                    itemBuilder: (context, index) {
                      final diary = _getFilteredDiaries()[index];
                      return ListTile(
                        title: Text(diary.title),
                        subtitle: Text('类别: ${diary.category} | ${diary.date}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () => _changeCategory(diary),
                              icon: const Icon(Icons.label),
                            ),
                            IconButton(
                              onPressed: () => _exportDiary(diary),
                              icon: const Icon(Icons.download),
                            ),
                          ],
                        ),
                        onTap: () => _editDiary(diary),
                      );
                    },
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addDiary,
        child: const Icon(Icons.add),
      ),
    );
  }
}
