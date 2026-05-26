import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';

// 条件导入：仅在Web平台导入web_export
import 'package:jingernote/utils/web_export.dart'
    if (dart.library.io) 'package:jingernote/utils/platform_stub.dart';
import 'package:jingernote/models/diary.dart';
import 'config_service.dart';

class DiaryService {
  static List<Diary> _webDiaries = [];
  static List<Diary> _desktopDiaries = [];
  static String? _rootDirectory;

  // 获取根目录路径
  static Future<String> getRootDirectory() async {
    if (_rootDirectory != null) {
      return _rootDirectory!;
    }

    if (kIsWeb) {
      throw UnimplementedError('Web平台不支持本地文件系统操作');
    }

    final prefs = await SharedPreferences.getInstance();
    final savedPath = prefs.getString('root_directory');

    if (savedPath != null && Directory(savedPath).existsSync()) {
      _rootDirectory = savedPath;
      return savedPath;
    }

    // 从配置文件读取或使用默认目录
    final configPath = await ConfigService.getDataDirectory();
    final defaultDir = Directory(configPath);
    if (!defaultDir.existsSync()) {
      defaultDir.createSync(recursive: true);
    }
    _rootDirectory = configPath;
    await prefs.setString('root_directory', _rootDirectory!);
    return _rootDirectory!;
  }

  // 设置根目录路径
  static Future<void> setRootDirectory(String newPath) async {
    if (kIsWeb) {
      throw UnimplementedError('Web平台不支持本地文件系统操作');
    }

    final prefs = await SharedPreferences.getInstance();
    final oldPath = await getRootDirectory();

    // 验证新路径是否存在
    final newDir = Directory(newPath);
    if (!newDir.existsSync()) {
      throw Exception('新路径不存在或无法访问');
    }

    // 移动日记文件夹
    final oldDiaryDir = Directory(path.join(oldPath, 'diaries'));
    final newDiaryDir = Directory(path.join(newPath, 'diaries'));
    if (oldDiaryDir.existsSync()) {
      if (newDiaryDir.existsSync()) {
        // 如果新目录已存在，删除它
        await newDiaryDir.delete(recursive: true);
      }
      await oldDiaryDir.rename(newDiaryDir.path);
    }

    // 移动 JSON 数据文件
    final oldJsonPath = path.join(oldPath, 'diaries.json');
    final newJsonPath = path.join(newPath, 'diaries.json');
    if (File(oldJsonPath).existsSync()) {
      await File(oldJsonPath).copy(newJsonPath);
      await File(oldJsonPath).delete();
    }

    // 更新根目录路径
    _rootDirectory = newPath;
    await prefs.setString('root_directory', newPath);

    // 重新加载数据
    _desktopDiaries = [];
    await getDiaries();
  }

  // 获取 JSON 文件路径
  static Future<String> getJsonFilePath() async {
    final rootDirectory = await getRootDirectory();
    return path.join(rootDirectory, 'diaries.json');
  }

  // 从 JSON 文件加载日记
  static Future<void> _loadFromJson() async {
    if (kIsWeb) return;

    try {
      final jsonPath = await getJsonFilePath();
      final jsonFile = File(jsonPath);

      if (jsonFile.existsSync()) {
        final jsonString = await jsonFile.readAsString();
        final List<dynamic> jsonData = jsonDecode(jsonString);
        _desktopDiaries = jsonData
            .map((data) => Diary.fromMap(Map<String, dynamic>.from(data)))
            .toList();
      }
    } catch (e) {
      print('从 JSON 文件加载日记失败: $e');
      _desktopDiaries = [];
    }
  }

  // 保存日记到 JSON 文件
  static Future<void> _saveToJson() async {
    if (kIsWeb) return;

    try {
      final jsonPath = await getJsonFilePath();
      final jsonFile = File(jsonPath);

      final jsonData = _desktopDiaries.map((diary) => diary.toMap()).toList();
      final jsonString = jsonEncode(jsonData);
      await jsonFile.writeAsString(jsonString);
    } catch (e) {
      print('保存日记到 JSON 文件失败: $e');
    }
  }

  static Future<List<Diary>> getDiaries() async {
    if (kIsWeb) {
      return _webDiaries;
    }

    if (_desktopDiaries.isEmpty) {
      await _loadFromJson();
    }
    return _desktopDiaries;
  }

  static Future<void> addDiary(Diary diary) async {
    if (kIsWeb) {
      _webDiaries.add(diary);
      return;
    }

    _desktopDiaries.add(diary);
    await _saveToJson();
  }

  static Future<void> updateDiary(Diary diary) async {
    if (kIsWeb) {
      final index = _webDiaries.indexWhere((d) => d.id == diary.id);
      if (index != -1) {
        _webDiaries[index] = diary;
      }
      return;
    }

    final index = _desktopDiaries.indexWhere((d) => d.id == diary.id);
    if (index != -1) {
      _desktopDiaries[index] = diary;
      await _saveToJson();
    }
  }

  static Future<void> deleteDiary(int id) async {
    if (kIsWeb) {
      _webDiaries.removeWhere((d) => d.id == id);
      return;
    }

    _desktopDiaries.removeWhere((d) => d.id == id);
    await _saveToJson();
  }

  static Future<void> exportDiary(Diary diary, String exportPath) async {
    if (kIsWeb) {
      // Web平台使用浏览器下载功能
      final content = diary.content;
      final fileName =
          '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md';
      await exportDiaryWeb(content, fileName);
      return;
    }

    // 创建日记文件夹，以"文章名称_uuid"命名
    final folderName =
        '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}_${diary.uuid}';
    final diaryFolder = Directory(path.join(exportPath, folderName));
    await diaryFolder.create(recursive: true);

    // 提取并保存图片
    final RegExp imgRegex = RegExp(r'!\[.*?\]\((.*?)\)');
    final matches = imgRegex.allMatches(diary.content);
    String updatedContent = diary.content;
    int imgIndex = 1;

    for (var match in matches) {
      final imgPath = match.group(1);
      if (imgPath != null && File(imgPath).existsSync()) {
        // 生成图片名称：uuid_1.jpg
        final imgExt = path.extension(imgPath);
        final imgName = '${diary.uuid}_$imgIndex$imgExt';
        final destImgPath = path.join(diaryFolder.path, imgName);
        await File(imgPath).copy(destImgPath);
        // 更新内容中的图片路径
        updatedContent = updatedContent.replaceAll(imgPath, imgName);
        imgIndex++;
      }
    }

    // 保存文本文件，以"文章名称.md"命名
    final textFileName =
        '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md';
    final textFile = File(path.join(diaryFolder.path, textFileName));
    await textFile.writeAsString(updatedContent);
  }

  // Web平台：导出所有日记为压缩包
  static Future<void> exportAllDiaries() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final diaries = await getDiaries();

    // 由于Web平台的限制，我们先导出为JSON，然后在后续版本中实现ZIP压缩功能
    final jsonData = diaries.map((d) => d.toMap()).toList();
    final jsonString = jsonEncode(jsonData);
    await exportAllDiariesWeb(jsonString);
  }

  // Web平台：导入单个Markdown日记
  static Future<void> importSingleDiaryWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final content = await importSingleDiaryWebImpl();
    if (content != null) {
      final diary = Diary(
        id: DateTime.now().millisecondsSinceEpoch,
        uuid: Diary.generateUuid(),
        title: '导入的日记',
        content: content,
        date: DateTime.now().toString().split(' ')[0],
        category: '默认',
      );

      await addDiary(diary);
    }
  }

  // Web平台：导入所有日记（JSON备份）
  static Future<void> importAllDiariesWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }

    final jsonString = await importAllDiariesWebImpl();
    if (jsonString != null) {
      try {
        final List<dynamic> jsonData = jsonDecode(jsonString);

        for (var data in jsonData) {
          final diary = Diary.fromMap(Map<String, dynamic>.from(data));
          await addDiary(diary);
        }
      } catch (e) {
        print('导入失败: $e');
      }
    }
  }

  static Future<Diary> importDiary(String importPath) async {
    if (kIsWeb) {
      // Web平台使用新的导入方法
      throw UnimplementedError(
          'Web平台请使用importSingleDiaryWeb或importAllDiariesWeb');
    }

    // 读取文本文件
    final textFile = File(path.join(importPath, 'content.md'));
    final content = await textFile.readAsString();

    // 提取标题（从文件夹名或内容中）
    final folderName = path.basename(importPath);
    final title = folderName.split('_').skip(1).join('_');

    // 处理图片路径
    String updatedContent = content;
    final RegExp imgRegex = RegExp(r'!\[.*?\]\((images/.*?)\)');
    final matches = imgRegex.allMatches(content);

    for (var match in matches) {
      final imgRelativePath = match.group(1);
      if (imgRelativePath != null) {
        final imgPath = path.join(importPath, imgRelativePath);
        if (File(imgPath).existsSync()) {
          // 可以根据需要复制图片到应用的图片目录
          // 这里暂时使用原始路径
          updatedContent = updatedContent.replaceAll(imgRelativePath, imgPath);
        }
      }
    }

    // 创建新日记
    final diary = Diary(
      id: DateTime.now().millisecondsSinceEpoch,
      uuid: Diary.generateUuid(),
      title: title,
      content: updatedContent,
      date: DateTime.now().toString().split(' ')[0],
      category: '默认',
    );

    // 保存到JSON文件
    await addDiary(diary);

    return diary;
  }

  // 清空所有日记
  static Future<void> clearAllDiaries() async {
    if (kIsWeb) {
      _webDiaries.clear();
      return;
    }

    _desktopDiaries.clear();
    await _saveToJson();
  }
}
