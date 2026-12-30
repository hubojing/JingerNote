import 'dart:math';

class Diary {
  final int id;
  final String uuid;
  final String title;
  final String content;

  /// 创建日期（yyyy-MM-dd），即「发布时间」。
  final String date;

  /// 最后更新时间（ISO 8601，含时分秒），即「更新时间」。
  /// 旧数据迁移时缺省回退为 [date]。
  final String updatedAt;

  /// 标签列表。
  final List<String> tags;

  final String category;

  /// 该篇日记在数据根 `diaries/` 下的文件夹名（纯 uuid，稳定不随标题变化）。
  /// 桌面端每篇日记 = 一个文件夹（content.md + images/）；Web 端无文件系统，
  /// 此字段为 null。
  final String? folder;

  /// 列表与弹窗中的显示标题：空标题（自动保存允许不填标题）时给出可读占位。
  String get displayTitle =>
      title.trim().isEmpty ? '无标题日记' : title.trim();

  Diary({
    required this.id,
    required this.uuid,
    required this.title,
    required this.content,
    required this.date,
    this.updatedAt = '',
    List<String>? tags,
    this.category = '默认',
    this.folder,
  }) : // 必须拷贝成可变列表：默认值/解析结果可能是 const []（不可变），
        // 编辑页直接 add/remove 会抛 UnsupportedError。
        tags = tags == null ? <String>[] : List<String>.of(tags);

  /// 完整序列化（含正文，用于 Web 导出/导入交换格式）。
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'uuid': uuid,
      'title': title,
      'content': content,
      'date': date,
      'updatedAt': updatedAt,
      'tags': tags,
      'category': category,
      'folder': folder,
    };
  }

  /// 元数据序列化（不含正文，用于桌面端 diaries.json 索引）。
  /// 正文保存在 `diaries/<folder>/content.md`。
  Map<String, dynamic> toMetaMap() {
    return {
      'id': id,
      'uuid': uuid,
      'title': title,
      'date': date,
      'updatedAt': updatedAt,
      'tags': tags,
      'category': category,
      'folder': folder,
    };
  }

  Diary copyWith({
    int? id,
    String? uuid,
    String? title,
    String? content,
    String? date,
    String? updatedAt,
    List<String>? tags,
    String? category,
    String? folder,
  }) {
    return Diary(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      title: title ?? this.title,
      content: content ?? this.content,
      date: date ?? this.date,
      updatedAt: updatedAt ?? this.updatedAt,
      tags: tags ?? this.tags,
      category: category ?? this.category,
      folder: folder ?? this.folder,
    );
  }

  factory Diary.fromMap(Map<String, dynamic> map) {
    final dynamic idVal = map['id'];
    int parsedId;
    if (idVal is int) {
      parsedId = idVal;
    } else if (idVal is String) {
      parsedId = int.tryParse(idVal) ?? DateTime.now().millisecondsSinceEpoch;
    } else {
      parsedId = DateTime.now().millisecondsSinceEpoch;
    }

    final date = (map['date'] as String?) ??
        DateTime.now().toString().split(' ')[0];
    return Diary(
      id: parsedId,
      uuid: (map['uuid'] as String?) ?? generateUuid(),
      title: (map['title'] as String?) ?? '未命名',
      content: (map['content'] as String?) ?? '',
      date: date,
      updatedAt: (map['updatedAt'] as String?) ?? date,
      tags: _parseTags(map['tags']),
      category: (map['category'] as String?) ?? '默认',
      folder: map['folder'] as String?,
    );
  }

  /// 解析标签：兼容缺失/非 List 的旧数据，永远返回**可变**列表。
  static List<String> _parseTags(dynamic raw) {
    if (raw is List) {
      return raw
          .whereType<String>()
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
    }
    return <String>[];
  }

  /// 生成 16 位十六进制 uuid（文件夹名即用此，稳定不随标题变化）。
  static String generateUuid() {
    final random = Random();
    final sb = StringBuffer();
    for (int i = 0; i < 16; i++) {
      sb.write(random.nextInt(16).toRadixString(16));
    }
    return sb.toString();
  }
}

class Category {
  final String name;

  Category(this.name);

  @override
  String toString() => name;
}
