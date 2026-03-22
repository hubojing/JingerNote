import 'dart:math';

class Diary {
  final int id;
  final String uuid;
  final String title;
  final String content;
  final String date;
  final String category;

  Diary({
    required this.id,
    required this.uuid,
    required this.title,
    required this.content,
    required this.date,
    this.category = '默认',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'uuid': uuid,
      'title': title,
      'content': content,
      'date': date,
      'category': category,
    };
  }

  factory Diary.fromMap(Map<String, dynamic> map) {
    return Diary(
      id: map['id'],
      uuid: map['uuid'] ?? generateUuid(),
      title: map['title'],
      content: map['content'],
      date: map['date'],
      category: map['category'] ?? '默认',
    );
  }

  static String generateUuid() {
    final random = Random();
    return '${random.nextInt(1000000000)}${random.nextInt(1000000000)}';
  }
}

class Category {
  final String name;

  Category(this.name);

  @override
  String toString() => name;
}
