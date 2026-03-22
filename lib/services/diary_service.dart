import 'dart:io';
import 'dart:html' as html;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jingernote/models/diary.dart';

class DiaryService {
  static Database? _database;
  static List<Diary> _webDiaries = [];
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

    // 默认使用文档目录
    final documentsDirectory = await getApplicationDocumentsDirectory();
    _rootDirectory = documentsDirectory.path;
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

    // 移动数据库文件
    final oldDbPath = path.join(oldPath, 'jinger_note.db');
    final newDbPath = path.join(newPath, 'jinger_note.db');
    if (File(oldDbPath).existsSync()) {
      await File(oldDbPath).copy(newDbPath);
      await File(oldDbPath).delete();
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

    // 更新根目录路径
    _rootDirectory = newPath;
    await prefs.setString('root_directory', newPath);

    // 重新初始化数据库
    _database = null;
    await database;
  }

  static Future<Database> get database async {
    if (kIsWeb) {
      // Web平台使用内存存储，实际项目中可以使用IndexedDB
      throw UnimplementedError('Web平台不支持SQLite');
    }
    
    if (_database != null) return _database!;

    _database = await _initDatabase();
    return _database!;
  }

  static Future<Database> _initDatabase() async {
    final rootDirectory = await getRootDirectory();
    final dbPath = path.join(rootDirectory, 'jinger_note.db');

    return await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, version) {
        return db.execute(
          'CREATE TABLE diaries(id INTEGER PRIMARY KEY, uuid TEXT, title TEXT, content TEXT, date TEXT, category TEXT)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) {
        if (oldVersion == 1) {
          db.execute('ALTER TABLE diaries ADD COLUMN uuid TEXT');
        }
      },
    );
  }

  static Future<List<Diary>> getDiaries() async {
    if (kIsWeb) {
      return _webDiaries;
    }
    
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('diaries', orderBy: 'date DESC');

    return List.generate(maps.length, (i) {
      return Diary.fromMap(maps[i]);
    });
  }

  static Future<void> addDiary(Diary diary) async {
    if (kIsWeb) {
      _webDiaries.add(diary);
      return;
    }
    
    final db = await database;
    await db.insert('diaries', diary.toMap());
  }

  static Future<void> updateDiary(Diary diary) async {
    if (kIsWeb) {
      final index = _webDiaries.indexWhere((d) => d.id == diary.id);
      if (index != -1) {
        _webDiaries[index] = diary;
      }
      return;
    }
    
    final db = await database;
    await db.update(
      'diaries',
      diary.toMap(),
      where: 'id = ?',
      whereArgs: [diary.id],
    );
  }

  static Future<void> deleteDiary(int id) async {
    if (kIsWeb) {
      _webDiaries.removeWhere((d) => d.id == id);
      return;
    }
    
    final db = await database;
    await db.delete(
      'diaries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static Future<void> exportDiary(Diary diary, String exportPath) async {
    if (kIsWeb) {
      // Web平台使用浏览器下载功能
      final content = diary.content;
      final bytes = utf8.encode(content);
      final blob = html.Blob([bytes], 'text/markdown');
      final url = html.Url.createObjectUrlFromBlob(blob);
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md')
        ..click();
      html.Url.revokeObjectUrl(url);
      return;
    }
    
    // 创建日记文件夹，以"文章名称_uuid"命名
    final folderName = '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}_${diary.uuid}';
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
    final textFileName = '${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.md';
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
    final bytes = utf8.encode(jsonString);
    final blob = html.Blob([bytes], 'application/json');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', 'jingernote_backup.json')
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  // Web平台：导入单个Markdown日记
  static Future<void> importSingleDiaryWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }
    
    final input = html.FileUploadInputElement()
      ..accept = '.md,text/markdown';
    input.click();
    
    input.onChange.listen((event) async {
      final file = input.files?.first;
      if (file != null) {
        final reader = html.FileReader();
        reader.readAsText(file);
        reader.onLoadEnd.listen((event) async {
          final content = reader.result as String;
          final fileName = file.name.replaceAll('.md', '');
          
          final diary = Diary(
            id: DateTime.now().millisecondsSinceEpoch,
            uuid: Diary.generateUuid(),
            title: fileName,
            content: content,
            date: DateTime.now().toString().split(' ')[0],
            category: '默认',
          );
          
          await addDiary(diary);
        });
      }
    });
  }

  // Web平台：导入所有日记（JSON备份）
  static Future<void> importAllDiariesWeb() async {
    if (!kIsWeb) {
      throw UnimplementedError('此功能仅在Web平台可用');
    }
    
    final input = html.FileUploadInputElement()
      ..accept = '.json,application/json';
    input.click();
    
    input.onChange.listen((event) async {
      final file = input.files?.first;
      if (file != null) {
        final reader = html.FileReader();
        reader.readAsText(file);
        reader.onLoadEnd.listen((event) async {
          try {
            final jsonString = reader.result as String;
            final List<dynamic> jsonData = jsonDecode(jsonString);
            
            for (var data in jsonData) {
              final diary = Diary.fromMap(Map<String, dynamic>.from(data));
              await addDiary(diary);
            }
          } catch (e) {
            print('导入失败: $e');
          }
        });
      }
    });
  }

  static Future<Diary> importDiary(String importPath) async {
    if (kIsWeb) {
      // Web平台使用新的导入方法
      throw UnimplementedError('Web平台请使用importSingleDiaryWeb或importAllDiariesWeb');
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

    // 保存到数据库
    await addDiary(diary);

    return diary;
  }
}
