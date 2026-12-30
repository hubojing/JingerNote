import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/pages/home_page.dart' show NewCategoryDialog;
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/search_filter.dart';

/// 把日记类别改动落盘（默认移动实现，可注入替换以便测试）。
Future<void> moveDiariesOnDisk(List<Diary> items, String target) async {
  for (final d in items) {
    await DiaryService.updateDiary(d.copyWith(category: target));
  }
  DiaryService.notifyDataChanged();
}

/// 汇总每个分类下的日记篇数（纯函数，便于单测）。
Map<String, int> categoryCounts(List<Diary> diaries) {
  final counts = <String, int>{'默认': 0};
  for (final d in diaries) {
    final c = d.category.trim().isEmpty ? '默认' : d.category.trim();
    counts[c] = (counts[c] ?? 0) + 1;
  }
  return counts;
}

/// 合并持久化分类与日记实际用到的分类：默认在前，其余按名称排序（纯函数）。
List<String> effectiveCategories(
  List<String> persisted,
  List<Diary> diaries,
) {
  final set = <String>{
    '默认',
    ...persisted.map((s) => s.trim()).where((s) => s.isNotEmpty),
  };
  for (final d in diaries) {
    final c = d.category.trim();
    if (c.isNotEmpty) set.add(c);
  }
  final rest = set.toList()..remove('默认');
  rest.sort();
  return ['默认', ...rest];
}

/// 把 [uuids] 对应的日记移动到 [target]，返回新列表、不修改入参（纯函数）。
List<Diary> moveDiariesToCategory(
  List<Diary> diaries,
  Iterable<String> uuids,
  String target,
) {
  final set = uuids.toSet();
  return diaries
      .map((d) => set.contains(d.uuid) ? d.copyWith(category: target) : d)
      .toList();
}

/// 分类页：全部分类总览，点进分类可批量移动日记整理。
/// 支持注入数据以避免 widget 测试触碰真实磁盘 IO。
class CategoriesPage extends StatefulWidget {
  final List<Diary>? diariesOverride;
  final List<String>? categoriesOverride;

  const CategoriesPage({
    super.key,
    this.diariesOverride,
    this.categoriesOverride,
  });

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  List<Diary> _diaries = [];
  List<String> _categories = const ['默认'];
  bool _loading = true;

  bool get _isInjected =>
      widget.diariesOverride != null && widget.categoriesOverride != null;

  @override
  void initState() {
    super.initState();
    if (!_isInjected) DiaryService.dataVersion.addListener(_onDataChanged);
    _load();
  }

  @override
  void dispose() {
    if (!_isInjected) DiaryService.dataVersion.removeListener(_onDataChanged);
    super.dispose();
  }

  void _onDataChanged() => _load();

  Future<void> _load() async {
    if (_isInjected) {
      final diaries = widget.diariesOverride!;
      setState(() {
        _diaries = diaries;
        _categories = effectiveCategories(widget.categoriesOverride!, diaries);
        _loading = false;
      });
      return;
    }
    try {
      final diaries = await DiaryService.getDiaries();
      final categories = await DiaryService.getCategories();
      if (mounted) {
        setState(() {
          _diaries = diaries;
          _categories = effectiveCategories(categories, diaries);
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('加载分类失败: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addCategory() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => NewCategoryDialog(existing: _categories),
    );
    if (name == null || name.trim().isEmpty) return;
    if (!_isInjected) {
      await DiaryService.addCategory(name.trim());
      DiaryService.notifyDataChanged();
    }
    await _load();
  }

  Future<void> _deleteCategory(String name, int count) async {
    if (name == '默认') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除文件夹「$name」？'),
        content: Text(
          count > 0
              ? '该文件夹下的 $count 篇日记会转移到「默认」，不会被删除；文件夹本身删除后不可恢复。'
              : '该文件夹为空，删除后不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!_isInjected) {
      await DiaryService.deleteCategory(name);
      DiaryService.notifyDataChanged();
    }
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除文件夹「$name」')),
      );
    }
  }

  void _openOrganize(String category) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryOrganizePage(
          category: category,
          diaries: _diaries,
          categories: _categories,
          onMove: _isInjected
              ? (items, target) async {
                  // 注入模式下仅更新本地状态，不触碰磁盘。
                  setState(() {
                    _diaries = moveDiariesToCategory(
                      _diaries,
                      items.map((d) => d.uuid),
                      target,
                    );
                  });
                }
              : moveDiariesOnDisk,
        ),
      ),
    ).then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final counts = categoryCounts(_diaries);

    return Scaffold(
      appBar: AppBar(
        title: const Text('分类'),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.folderPlus),
            tooltip: '新建文件夹',
            onPressed: _addCategory,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Text(
                    '全部分类 · ${_categories.length} 个',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
                for (final category in _categories) ...[
                  if (category != _categories.first)
                    const Divider(height: 1, indent: 52),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: Icon(
                        category == '默认'
                            ? LucideIcons.folder
                            : LucideIcons.folderOpen,
                        size: 20,
                        color: scheme.primary,
                      ),
                      title: Text(category),
                      subtitle: Text('${counts[category] ?? 0} 篇日记'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (category != '默认')
                            IconButton(
                              icon: const Icon(LucideIcons.trash2, size: 18),
                              tooltip: '删除文件夹',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 40, minHeight: 40),
                              onPressed: () => _deleteCategory(
                                category,
                                counts[category] ?? 0,
                              ),
                            ),
                          Icon(
                            LucideIcons.chevronRight,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      onTap: () => _openOrganize(category),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '点进分类可打开日记查看，或勾选批量移动；分类是纯元数据，不会改动磁盘文件。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// 分类内整理页：多选日记并移动到其它分类，也支持单篇快速移动。
class CategoryOrganizePage extends StatefulWidget {
  final String category;
  final List<Diary>? diaries;
  final List<String>? categories;
  final Future<void> Function(List<Diary> items, String target)? onMove;
  /// 点击日记行时的打开回调；默认进入编辑页查看/编辑，可注入以便单测。
  final ValueChanged<Diary>? onOpenDiary;

  const CategoryOrganizePage({
    super.key,
    required this.category,
    this.diaries,
    this.categories,
    this.onMove,
    this.onOpenDiary,
  });

  @override
  State<CategoryOrganizePage> createState() => _CategoryOrganizePageState();
}

class _CategoryOrganizePageState extends State<CategoryOrganizePage> {
  List<Diary> _diaries = [];
  List<String> _categories = const ['默认'];
  final Set<String> _selected = <String>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.diaries != null && widget.categories != null) {
      setState(() {
        _diaries = widget.diaries!;
        _categories = widget.categories!;
        _loading = false;
      });
      return;
    }
    try {
      final diaries = await DiaryService.getDiaries();
      final categories = await DiaryService.getCategories();
      if (mounted) {
        setState(() {
          _diaries = diaries;
          _categories = effectiveCategories(categories, diaries);
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('加载分类日记失败: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Diary> get _items => _diaries
      .where((d) => (d.category.trim().isEmpty ? '默认' : d.category.trim()) ==
          widget.category)
      .toList()
    ..sort(compareByUpdatedAtDesc);

  List<String> get _targets =>
      _categories.where((c) => c != widget.category).toList();

  void _toggle(String uuid) {
    setState(() {
      if (_selected.contains(uuid)) {
        _selected.remove(uuid);
      } else {
        _selected.add(uuid);
      }
    });
  }

  Future<void> _move(List<Diary> items) async {
    final targets = _targets;
    if (targets.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂无其它文件夹可移动')),
        );
      }
      return;
    }
    final target = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('移动到文件夹'),
        children: [
          for (final c in targets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, c),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.folder,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(c)),
                ],
              ),
            ),
        ],
      ),
    );
    if (target == null || items.isEmpty) return;
    final onMove = widget.onMove ?? moveDiariesOnDisk;
    await onMove(items, target);
    if (!mounted) return;
    setState(() {
      _diaries = moveDiariesToCategory(
        _diaries,
        items.map((d) => d.uuid),
        target,
      );
      _selected.removeAll(items.map((d) => d.uuid));
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已移动 ${items.length} 篇到「$target」')),
    );
  }

  /// 点开日记查看/编辑；批量选择态下点击行改为切换勾选，避免误触。
  void _openDiary(Diary diary) {
    final handler = widget.onOpenDiary;
    if (handler != null) {
      handler(diary);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EditPage(diary: diary)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(_selected.isEmpty ? widget.category : '已选 ${_selected.length} 篇'),
        actions: [
          if (_selected.isNotEmpty) ...[
            IconButton(
              icon: const Icon(LucideIcons.x),
              tooltip: '取消选择',
              onPressed: () => setState(_selected.clear),
            ),
            TextButton(
              onPressed: () => _move(items.where((d) => _selected.contains(d.uuid)).toList()),
              child: const Text('移动到'),
            ),
          ] else if (items.isNotEmpty)
            IconButton(
              icon: const Icon(LucideIcons.listChecks),
              tooltip: '全选',
              onPressed: () => setState(
                  () => _selected.addAll(items.map((d) => d.uuid))),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.folderOpen,
                        size: 40,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant
                            .withOpacity(0.6),
                      ),
                      const SizedBox(height: 12),
                      const Text('这个文件夹还没有日记'),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, indent: 46),
                  itemBuilder: (context, index) {
                    final d = items[index];
                    final checked = _selected.contains(d.uuid);
                    final scheme = Theme.of(context).colorScheme;
                    return Card(
                      child: InkWell(
                        onTap: () =>
                            _selected.isEmpty ? _openDiary(d) : _toggle(d.uuid),
                        onLongPress: () => _toggle(d.uuid),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 36,
                                height: 40,
                                child: Center(
                                  child: Checkbox(
                                    value: checked,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    visualDensity: VisualDensity.compact,
                                    onChanged: (_) => _toggle(d.uuid),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Expanded(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      d.displayTitle,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(fontWeight: FontWeight.w500),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      d.date,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                              color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                    LucideIcons.folderInput, size: 18),
                                tooltip: '移动到',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 40, minHeight: 40),
                                onPressed: () => _move([d]),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
