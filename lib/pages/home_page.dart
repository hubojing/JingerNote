import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:io';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late List<Diary> _diaries;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDiaries();
  }

  void _loadDiaries() async {
    _diaries = await DiaryService.getDiaries();
    setState(() {
      _isLoading = false;
    });
  }

  void _addDiary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const EditPage()),
    ).then((_) => _loadDiaries());
  }

  void _editDiary(Diary diary) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => EditPage(diary: diary)),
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
        const SnackBar(content: Text('Web平台暂不支持导入功能')),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('JingerNote'),
        actions: [
          IconButton(
            onPressed: _importDiary,
            icon: const Icon(Icons.import_export),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _diaries.length,
              itemBuilder: (context, index) {
                final diary = _diaries[index];
                return ListTile(
                  title: Text(diary.title),
                  subtitle: Text(diary.content.substring(0, diary.content.length > 50 ? 50 : diary.content.length)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(diary.date),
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
      floatingActionButton: FloatingActionButton(
        onPressed: _addDiary,
        child: const Icon(Icons.add),
      ),
    );
  }
}
