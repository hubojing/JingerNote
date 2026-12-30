import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:jingernote/pages/edit_page.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/search_filter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:jingernote/theme/app_theme.dart';

/// 首页快捷筛选区最多显示的分类数；超出的收进「全部文件夹」弹层。
const int quickCategoryLimit = 4;

/// 取快捷展示的分类：数量少时全部铺开，多了只留前几个（含「全部」）。
/// 抽成顶层纯函数便于单测，不依赖 widget / 文件 IO。
List<String> quickCategories(List<String> categories) => categories.length <= quickCategoryLimit
    ? List<String>.from(categories)
    : categories.sublist(0, quickCategoryLimit);

/// 按日记创建日期（yyyy-MM-dd）聚合，供日历视图标记有记录的日期。
Map<String, List<Diary>> groupDiariesByDate(List<Diary> diaries) {
  final map = <String, List<Diary>>{};
  for (final d in diaries) {
    final key = d.date.length >= 10
        ? d.date.substring(0, 10)
        : d.date;
    map.putIfAbsent(key, () => []).add(d);
  }
  return map;
}

/// 生成某月日历格子（周一为第一列），null 表示留白。
List<DateTime?> calendarCells(int year, int month) {
  final lead = (DateTime(year, month, 1).weekday + 6) % 7;
  final days = DateTime(year, month + 1, 0).day;
  return [
    ...List<DateTime?>.filled(lead, null),
    for (var d = 1; d <= days; d++) DateTime(year, month, d),
  ];
}

/// 日期对象的 yyyy-MM-dd 字符串，作为日历聚合 key。
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Diary> _diaries = [];
  List<String> _categories = [];
  String _selectedCategory = '全部';
  String? _selectedTag;
  bool _isLoading = true;
  String _searchQuery = '';
  bool _isSearching = false;
  // 列表 ↔ 日历是同一批日记的两种看法，切换收进顶栏图标，不单占一行。
  bool _showCalendar = false;
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String? _selectedDate;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    DiaryService.dataVersion.addListener(_onDataChanged);
    _loadDiaries();
  }

  @override
  void dispose() {
    DiaryService.dataVersion.removeListener(_onDataChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onDataChanged() => _loadDiaries();

  Future<void> _loadDiaries() async {
    try {
      _diaries = await DiaryService.getDiaries();
      _diaries.sort(compareByUpdatedAtDesc);
    } catch (e) {
      debugPrint('加载日记失败: $e');
      _diaries = [];
    }
    if (mounted) setState(() => _isLoading = false);
    // 类别（文件夹）异步补载，不阻塞首屏（其读取涉及额外文件 IO）。
    await _loadCategories();
  }

  Future<void> _loadCategories() async {
    List<String> cats;
    try {
      cats = await _getCategories(_diaries);
    } catch (e) {
      debugPrint('加载文件夹失败: $e');
      cats = ['全部', '默认'];
    }
    if (!mounted) return;
    setState(() {
      _categories = cats;
      if (!_categories.contains(_selectedCategory)) _selectedCategory = '全部';
    });
  }

  /// 文件夹（类别）列表：持久化类别 ∪ 已加载日记用到的类别，前置「全部」。
  Future<List<String>> _getCategories(List<Diary> diaries) async {
    final cats = await DiaryService.getCategories();
    final set = <String>{...cats};
    for (final d in diaries) {
      if (d.category.trim().isNotEmpty) set.add(d.category.trim());
    }
    return ['全部', ...set];
  }

  List<Diary> _getFilteredDiaries() {
    var list = _selectedCategory == '全部'
        ? _diaries
        : _diaries.where((d) => d.category == _selectedCategory).toList();
    final q = _searchQuery.trim();
    if (q.isNotEmpty) {
      list = list.where((d) => diaryMatchesQuery(d, q)).toList();
    }
    if (_selectedTag != null) {
      list = list.where((d) => diaryHasTag(d, _selectedTag!)).toList();
    }
    list.sort(compareByUpdatedAtDesc);
    return list;
  }

  void _addDiary() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => EditPage(
          categories: _categories.where((c) => c != '全部').toList(),
          initialCategory: _selectedCategory != '全部' ? _selectedCategory : null,
        ),
      ),
    ).then((_) => _loadDiaries());
  }

  void _editDiary(Diary diary) {
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (context) => EditPage(
                diary: diary,
                categories: _categories.where((c) => c != '全部').toList(),
              )),
    ).then((_) => _loadDiaries());
  }

  Future<void> _exportDiary(Diary diary) async {
    if (kIsWeb) {
      await DiaryService.exportDiary(diary, '');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('导出成功')),
        );
      }
      return;
    }

    final result = await FilePicker.platform.getDirectoryPath();
    if (result != null) {
      await DiaryService.exportDiary(diary, result);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('导出成功')),
        );
      }
    }
  }

  Future<void> _addCategory() async {
    final String? newCategory = await showDialog<String>(
      context: context,
      builder: (context) => NewCategoryDialog(
        existing: _categories.where((c) => c != '全部').toList(),
      ),
    );

    if (newCategory != null && newCategory.trim().isNotEmpty) {
      await DiaryService.addCategory(newCategory.trim());
      _loadDiaries();
    }
  }

  static const String _createSignal = '__jingernote_create__';
  static const String _deletePrefix = '__jingernote_delete__';

  /// 打开完整分类弹层：选中即筛选，新建 / 删除也从这里进入。
  /// 用返回值把「新建 / 删除」意图带出弹层，等弹层关闭后再弹下一个对话框，
  /// 避免连续的 Navigator 操作互相打架。
  Future<void> _showCategorySheet() async {
    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => CategorySheet(
        categories: _categories,
        selected: _selectedCategory,
        onSelected: (category) => Navigator.pop(context, category),
        onCreate: () => Navigator.pop(context, _createSignal),
        onDelete: (category) =>
            Navigator.pop(context, '$_deletePrefix$category'),
      ),
    );
    if (result == null || !mounted) return;
    if (result == _createSignal) {
      await _addCategory();
      return;
    }
    if (result.startsWith(_deletePrefix)) {
      await _deleteCategory(result.substring(_deletePrefix.length));
      return;
    }
    setState(() => _selectedCategory = result);
  }

  /// 删除某个类别文件夹：该文件夹下的日记转移到「默认」，数据不丢。
  /// 长按类别 chip 触发，二次确认后执行。
  Future<void> _deleteCategory(String name) async {
    if (name == '全部' || name == '默认') return;
    final count = _diaries.where((d) => d.category == name).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除文件夹「$name」？'),
        content: Text(
          count > 0
              ? '该文件夹下的 $count 篇日记会转移到「默认」文件夹，不会被删除；'
                  '文件夹本身删除后不可恢复。'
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
    if (confirmed == true) {
      await DiaryService.deleteCategory(name);
      if (_selectedCategory == name) _selectedCategory = '全部';
      _loadDiaries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除文件夹「$name」')),
        );
      }
    }
  }

  /// 把日记移动到其它文件夹（修改类别）。
  Future<void> _changeCategory(Diary diary) async {
    String? newCategory = await showDialog<String>(
      context: context,
      builder: (context) {
        return SimpleDialog(
          title: const Text('移动到文件夹'),
          children: _categories
              .where((c) => c != '全部' && c != diary.category)
              .map((category) {
            return SimpleDialogOption(
              onPressed: () => Navigator.pop(context, category),
              child: Row(
                children: [
                  Icon(LucideIcons.folder,
                      size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Text(category),
                ],
              ),
            );
          }).toList(),
        );
      },
    );

    if (newCategory != null && newCategory != diary.category) {
      final updatedDiary = Diary(
        id: diary.id,
        uuid: diary.uuid,
        title: diary.title,
        content: diary.content,
        date: diary.date,
        updatedAt: diary.updatedAt,
        tags: diary.tags,
        category: newCategory,
      );
      await DiaryService.updateDiary(updatedDiary);
      _loadDiaries();
    }
  }

  /// 按标签筛选：弹出标签列表选择。
  Future<void> _pickTagFilter() async {
    final allTags = <String>{};
    for (final d in _diaries) {
      allTags.addAll(d.tags);
    }
    if (allTags.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有标签')),
      );
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('按标签筛选'),
        children: [
          for (final t in allTags)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, t),
              child: Row(
                children: [
                  Icon(LucideIcons.tag, size: 16, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text(t),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked != null) {
      setState(() => _selectedTag = picked);
    }
  }

  Future<void> _confirmDelete(Diary diary) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除日记'),
        content: Text('确定要删除「${diary.displayTitle}」吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) _deleteDiary(diary);
  }

  Future<void> _deleteDiary(Diary diary) async {
    await DiaryService.deleteDiary(diary.id);
    if (!mounted) return;
    // 通知刷新（列表/类别/标签统一重载），并保持当前筛选有效。
    DiaryService.notifyDataChanged();
    if (!_categories.contains(_selectedCategory)) _selectedCategory = '全部';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已删除「${diary.displayTitle}」'),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            await DiaryService.addDiary(diary);
            _loadDiaries();
          },
        ),
      ),
    );
  }

  /// 创建日期 yyyy-MM-dd → MM-dd（紧凑展示）。
  String _formatDateShort(String date) {
    final parts = date.split('-');
    if (parts.length == 3) return '${parts[1]}-${parts[2]}';
    return date;
  }

  /// 更新时间 ISO → MM-dd HH:mm（紧凑展示）。
  String _formatUpdated(String iso) {
    final s = iso.replaceFirst('T', ' ').trim();
    if (s.length >= 16) return s.substring(5, 16);
    return s.isEmpty ? '—' : s;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filtered = _getFilteredDiaries();

    return Scaffold(
      appBar: AppBar(
        title: _isSearching
            ? _buildSearchField()
            : const Text('JingerNote'),
        actions: [
          if (_isSearching)
            IconButton(
              icon: const Icon(LucideIcons.x),
              tooltip: '清除搜索',
              onPressed: () {
                setState(() {
                  _searchQuery = '';
                  _searchController.clear();
                  _isSearching = false;
                });
              },
            )
          else ...[
            IconButton(
              icon: Icon(_showCalendar
                  ? LucideIcons.list
                  : LucideIcons.calendarDays),
              tooltip: _showCalendar ? '列表视图' : '日历视图',
              onPressed: () => setState(() => _showCalendar = !_showCalendar),
            ),
            IconButton(
              icon: Icon(
                LucideIcons.tag,
                color: _selectedTag != null
                    ? scheme.primary
                    : null,
              ),
              tooltip: '按标签筛选',
              onPressed: _pickTagFilter,
            ),
            IconButton(
              icon: const Icon(LucideIcons.search),
              tooltip: '搜索',
              onPressed: () => setState(() => _isSearching = true),
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildFilterBar(scheme),
                const SizedBox(height: 4),
                Expanded(
                  child: _showCalendar && !_isSearching
                      ? _buildCalendarView(scheme, filtered)
                      : filtered.isEmpty
                          ? _buildEmptyState(scheme)
                          : LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            // 通栏列表：窄屏满宽；宽屏居中约束最大宽度，避免行过长。
                            if (width < 720) {
                              return RefreshIndicator(
                                onRefresh: _loadDiaries,
                                edgeOffset: 8,
                                child: ListView.separated(
                                  padding: const EdgeInsets.only(bottom: 24),
                                  itemCount: filtered.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 0,
                                  ),
                                  itemBuilder: (context, index) =>
                                      _buildDiaryCard(filtered[index], scheme),
                                ),
                              );
                            }
                            return _buildDiaryList(scheme, filtered);
                          },
                        ),
                ),
              ],
            ),
      // M3：普通 FAB 就是屏幕唯一主操作；铅笔图标语义明确，无需 extended。
      // 颜色/形状走主题默认的 primaryContainer tonal FAB + 16dp 圆角。
      floatingActionButton: FloatingActionButton(
        onPressed: _addDiary,
        tooltip: '写日记',
        child: const Icon(LucideIcons.pencil),
      ),
    );
  }

  /// 宽屏通栏列表：居中约束最大宽度，保持一致的行与分隔线语言。
  Widget _buildDiaryList(ColorScheme scheme, List<Diary> diaries) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: RefreshIndicator(
          onRefresh: _loadDiaries,
          edgeOffset: 8,
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: diaries.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, indent: 16, endIndent: 0),
            itemBuilder: (context, index) =>
                _buildDiaryCard(diaries[index], scheme),
          ),
        ),
      ),
    );
  }

  /// 日历视图：月历标记有日记的日期，点选某天查看当天日记。
  Widget _buildCalendarView(ColorScheme scheme, List<Diary> diaries) {
    final byDate = groupDiariesByDate(diaries);
    final todayKey = dateKey(DateTime.now());
    final sortedKeys = byDate.keys.toList()..sort();
    final selected = _selectedDate != null && byDate.containsKey(_selectedDate)
        ? _selectedDate!
        : (byDate.containsKey(todayKey)
            ? todayKey
            : (sortedKeys.isNotEmpty ? sortedKeys.last : todayKey));
    final cells = calendarCells(_calendarMonth.year, _calendarMonth.month);
    final dayDiaries = byDate[selected] ?? [];
    final selectedDate = DateTime.tryParse(selected);

    return Column(
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(LucideIcons.chevronLeft),
              tooltip: '上个月',
              onPressed: () => setState(() {
                _calendarMonth = DateTime(
                    _calendarMonth.year, _calendarMonth.month - 1);
              }),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '${_calendarMonth.year}年${_calendarMonth.month}月',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(LucideIcons.chevronRight),
              tooltip: '下个月',
              onPressed: () => setState(() {
                _calendarMonth = DateTime(
                    _calendarMonth.year, _calendarMonth.month + 1);
              }),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final w in ['一', '二', '三', '四', '五', '六', '日'])
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          gridDelegate:
              const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 48,
          ),
          itemCount: cells.length,
          itemBuilder: (context, index) {
            final date = cells[index];
            if (date == null) return const SizedBox.shrink();
            return _buildCalendarDay(
              date,
              byDate.containsKey(dateKey(date)),
              dateKey(date) == selected,
              dateKey(date) == todayKey,
              scheme,
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Text(
            selectedDate == null
                ? '当天日记 · ${dayDiaries.length} 篇'
                : '${selectedDate.month}月${selectedDate.day}日 · ${dayDiaries.length} 篇日记',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ),
        Expanded(
          child: dayDiaries.isEmpty
              ? _buildEmptyState(scheme)
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: dayDiaries.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, indent: 16, endIndent: 0),
                  itemBuilder: (context, index) =>
                      _buildDiaryCard(dayDiaries[index], scheme),
                ),
        ),
      ],
    );
  }

  Widget _buildCalendarDay(DateTime date, bool hasDiary, bool isSelected,
      bool isToday, ColorScheme scheme) {
    return InkWell(
      onTap: () => setState(() => _selectedDate = dateKey(date)),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isSelected ? scheme.secondaryContainer : null,
          borderRadius: BorderRadius.circular(12),
          border: isToday && !isSelected
              ? Border.all(color: scheme.primary, width: 1)
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${date.day}',
              style: TextStyle(
                fontSize: 12,
                color: isSelected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurface,
              ),
            ),
            if (hasDiary)
              Container(
                width: 4,
                height: 4,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(
                  color: isSelected
                      ? scheme.onSecondaryContainer
                      : scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchController,
      autofocus: true,
      decoration: InputDecoration(
        hintText: '搜索标题、内容、类别或日期…',
        border: InputBorder.none,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      style: TextStyle(color: scheme.onSurface),
      onChanged: (value) => setState(() => _searchQuery = value.trim()),
    );
  }

  /// 分类文字 Tab：无底色、无圆角、无描边，选中靠主色字 + 底部 20dp 短横条。
  Widget _buildCategoryChip(String category, ColorScheme scheme) {
    final selected = category == _selectedCategory;
    final tab = InkWell(
      onTap: () => setState(() => _selectedCategory = category),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              category,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(
            width: 20,
            height: 2,
            child: selected ? ColoredBox(color: scheme.primary) : null,
          ),
        ],
      ),
    );
    // 「全部」「默认」不允许删除；其余类别长按弹出删除确认。
    if (category == '全部' || category == '默认') return tab;
    return GestureDetector(
      onLongPress: () => _deleteCategory(category),
      child: tab,
    );
  }

  Widget _buildFilterBar(ColorScheme scheme) {
    final quick = quickCategories(_categories);
    final children = <Widget>[
      for (final category in quick) _buildCategoryChip(category, scheme),
      if (_selectedTag != null)
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => setState(() => _selectedTag = null),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.tag, size: 14, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text('#$_selectedTag',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 2),
                  Icon(LucideIcons.x,
                      size: 14, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    separatorBuilder: (_, __) => const SizedBox(width: 20),
                    itemCount: children.length,
                    itemBuilder: (context, index) => children[index],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _buildAllFoldersButton(),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  /// 行尾固定的「全部文件夹」入口：纯图标按钮，不随文字 Tab 滚动。
  Widget _buildAllFoldersButton() {
    return IconButton(
      tooltip: '全部文件夹',
      onPressed: _showCategorySheet,
      icon: const Icon(LucideIcons.folder, size: 20),
      visualDensity: VisualDensity.compact,
    );
  }

  /// 日记卡片：只展示标题与日期等元信息，不渲染正文预览（保持列表紧凑）。
  Widget _buildDiaryCard(Diary diary, ColorScheme scheme) {
    return Dismissible(
      key: ValueKey(diary.uuid),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(color: scheme.errorContainer),
        child: Icon(LucideIcons.trash2, color: scheme.onErrorContainer),
      ),
      confirmDismiss: (_) async => true,
      onDismissed: (_) => _deleteDiary(diary),
      child: Card(
        child: InkWell(
          onTap: () => _editDiary(diary),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        diary.displayTitle,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontSize: 15, fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(LucideIcons.moreHorizontal,
                          size: 18, color: scheme.onSurfaceVariant),
                      padding: const EdgeInsets.all(2),
                      splashRadius: 18,
                      itemBuilder: (ctx) => [
                        const PopupMenuItem(
                          value: 'category',
                          child: Row(children: [
                            Icon(LucideIcons.folderOpen),
                            SizedBox(width: 12),
                            Text('移动到文件夹'),
                          ]),
                        ),
                        const PopupMenuItem(
                          value: 'export',
                          child: Row(children: [
                            Icon(LucideIcons.download),
                            SizedBox(width: 12),
                            Text('导出'),
                          ]),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(children: [
                            Icon(LucideIcons.trash2, color: scheme.error),
                            const SizedBox(width: 12),
                            Text('删除', style: TextStyle(color: scheme.error)),
                          ]),
                        ),
                      ],
                      onSelected: (value) {
                        if (value == 'category') {
                          _changeCategory(diary);
                        } else if (value == 'export') {
                          _exportDiary(diary);
                        } else if (value == 'delete') {
                          _confirmDelete(diary);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${_formatDateShort(diary.date)} · ${_formatUpdated(diary.updatedAt)} · ${diary.category}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme scheme) {
    final isFilter = _selectedCategory != '全部';
    final isSearch = _searchQuery.trim().isNotEmpty;
    final IconData icon = isSearch
        ? LucideIcons.searchX
        : (isFilter ? LucideIcons.filter : LucideIcons.bookOpen);
    final title = isSearch
        ? '没有找到相关日记'
        : (isFilter ? '该分类下还没有日记' : '还没有日记');
    final subtitle = isSearch
        ? '换个关键词，或清除搜索条件'
        : (isFilter ? '换个分类看看，或写下第一篇吧' : '点击下方按钮，记录你的第一篇日记');
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withOpacity(0.5),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(icon, size: 44, color: scheme.primary),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (isSearch)
              FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _searchQuery = '';
                    _searchController.clear();
                    _isSearching = false;
                  });
                },
                icon: const Icon(LucideIcons.x),
                label: const Text('清除搜索'),
              )
            else
              FilledButton.icon(
                onPressed: _addDiary,
                icon: const Icon(LucideIcons.pencil),
                label: const Text('写第一篇日记'),
              ),
          ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 现代 Material 3 风格的「新建类别」弹窗：圆角容器 + 图标头部 + 内联校验。
class NewCategoryDialog extends StatefulWidget {
  final List<String> existing;
  const NewCategoryDialog({super.key, required this.existing});

  @override
  State<NewCategoryDialog> createState() => NewCategoryDialogState();
}

class NewCategoryDialogState extends State<NewCategoryDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '文件夹名称不能为空');
      return;
    }
    if (widget.existing.contains(name)) {
      setState(() => _error = '该文件夹已存在');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = _controller.text.trim();

    // 背景色 / 28dp 圆角 / surfaceTint 均由主题统一提供（M3 Dialog token）。
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(LucideIcons.folderPlus,
                      color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '新建文件夹',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '创建文件夹，把日记分类整理',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 12,
              onChanged: (_) {
                // 必须无条件 setState：「创建」按钮的可用状态由当前输入驱动，
                // 只在有错误时刷新会让按钮一直是灰色点不动。
                setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
              // 输入框样式（filled + 4dp 顶部圆角 + 聚焦指示线）统一走主题。
              decoration: InputDecoration(
                hintText: '输入文件夹名称',
                prefixIcon: const Icon(LucideIcons.folderPlus, size: 18),
                errorText: _error,
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: name.isEmpty ? null : _submit,
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('创建'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 完整分类弹层：一次看全所有文件夹，选中即筛选；新建 / 删除也从这里进入。
/// 与 HomePage 解耦、纯回调驱动，便于 widget 单测。
class CategorySheet extends StatelessWidget {
  final List<String> categories;
  final String selected;
  final ValueChanged<String> onSelected;
  final VoidCallback onCreate;
  final ValueChanged<String> onDelete;

  const CategorySheet({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
    required this.onCreate,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final count = categories.length > 1 ? categories.length - 1 : 0;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LucideIcons.folderOpen, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Text('全部文件夹', style: textTheme.titleLarge),
                const Spacer(),
                Text('$count 个', style: textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 14),
            // 限制单格最大宽度，宽屏也不会把分类拉成巨型方块；
            // 高度封顶 + 可滚动，分类再多也不会把弹层撑出屏幕。
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: GridView.builder(
                shrinkWrap: true,
                gridDelegate:
                    const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 96,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.95,
                ),
                itemCount: categories.length,
                itemBuilder: (context, index) =>
                    _buildTile(context, categories[index], scheme),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: onCreate,
              icon: const Icon(LucideIcons.folderPlus, size: 18),
              label: const Text('新建文件夹'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(BuildContext context, String category, ColorScheme scheme) {
    final isSelected = category == selected;
    final deletable = category != '全部' && category != '默认';
    final color = isSelected
        ? scheme.secondaryContainer
        : AppTheme.cardSurface(scheme);
    final foreground =
        isSelected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;

    return InkWell(
      onTap: () => onSelected(category),
      onLongPress: deletable ? () => onDelete(category) : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
          border: isSelected
              ? null
              : Border.all(
                  color: scheme.outlineVariant.withOpacity(0.6),
                ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSelected ? LucideIcons.folderOpen : LucideIcons.folder,
              size: 20,
              color: foreground,
            ),
            const SizedBox(height: 6),
            Text(
              category,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}
