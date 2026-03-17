import 'dart:io';
import 'dart:html' as html;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:jingernote/models/diary.dart';

class DiaryService {
  static Database? _database;
  static List<Diary> _webDiaries = [];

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
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final dbPath = path.join(documentsDirectory.path, 'jinger_note.db');

    return await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) {
        return db.execute(
          'CREATE TABLE diaries(id INTEGER PRIMARY KEY, title TEXT, content TEXT, date TEXT)',
        );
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
    
    // 创建日记文件夹
    final diaryFolder = Directory(path.join(exportPath, '${diary.id}_${diary.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}'));
    await diaryFolder.create(recursive: true);

    // 创建images子文件夹
    final imagesFolder = Directory(path.join(diaryFolder.path, 'images'));
    await imagesFolder.create(recursive: true);

    // 提取并保存图片
    final RegExp imgRegex = RegExp(r'!\[.*?\]\((.*?)\)');
    final matches = imgRegex.allMatches(diary.content);
    String updatedContent = diary.content;

    for (var match in matches) {
      final imgPath = match.group(1);
      if (imgPath != null && File(imgPath).existsSync()) {
        final imgName = path.basename(imgPath);
        final destImgPath = path.join(imagesFolder.path, imgName);
        await File(imgPath).copy(destImgPath);
        // 更新内容中的图片路径
        updatedContent = updatedContent.replaceAll(imgPath, 'images/$imgName');
      }
    }

    // 保存文本文件
    final textFile = File(path.join(diaryFolder.path, 'content.md'));
    await textFile.writeAsString(updatedContent);
  }

  static Future<Diary> importDiary(String importPath) async {
    if (kIsWeb) {
      // Web平台暂时不支持导入功能，实际项目中可以使用FilePicker
      throw UnimplementedError('Web平台暂不支持导入功能');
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
      title: title,
      content: updatedContent,
      date: DateTime.now().toString().split(' ')[0],
    );

    // 保存到数据库
    await addDiary(diary);

    return diary;
  }
}
