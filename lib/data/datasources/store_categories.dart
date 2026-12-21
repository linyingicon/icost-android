part of 'store.dart';

extension StoreCategories on Store {
  /// ---- P4：分类 / 账本 / 标签 / 模板 ----
  Category? addCategory(
      {required String name, String? parentId, String? type, String? color}) {
    final nm = name.trim();
    if (nm.isEmpty) return null;
    final parent = parentId == null ? null : state.categoryById[parentId];
    // 默认图标按分类名称自动生成语义贴切的线性图标；映射不到时回退通用图标。
    final defaultIcon = autoCategoryIconFor(nm);
    final raw = <String, dynamic>{
      'id': 'c_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': nm,
      'icon': parent?.icon ??
          (defaultIcon.isEmpty ? categoryLinearIconFor('其他') : defaultIcon),
      'type': type ?? parent?.type ?? 'expense',
      'color': color ?? parent?.color ?? '#7C8DB5',
      'parentId': parentId,
    };
    final list = state.raw['categories'] as List? ??
        (state.raw['categories'] = <dynamic>[]);
    list.add(raw);
    return Category(raw);
  }

  /// 编辑分类：名称 / 图标 / 颜色（对齐 Web openCategoryEditor 的保存）
  bool updateCategory(String id, {String? name, String? icon, String? color}) {
    final c = state.categoryById[id];
    if (c == null) return false;
    if (name != null && name.trim().isNotEmpty) c.raw['name'] = name.trim();
    if (icon != null && icon.isNotEmpty) c.raw['icon'] = icon;
    if (color != null) c.raw['color'] = color;
    return true;
  }

  bool renameCategory(String id, String name) {
    markRecordsChanged();
    final c = state.categoryById[id];
    if (c == null) return false;
    final nm = name.trim();
    if (nm.isEmpty) return false;
    c.raw['name'] = nm;
    markRecordsChanged();
    return true;
  }

  /// 升级为一级分类：清空 parentId（对齐 Web openCatMore promote）
  bool promoteCategory(String id) {
    final c = state.categoryById[id];
    if (c == null || c.parentId == null || c.parentId!.isEmpty) return false;
    c.raw['parentId'] = null;
    return true;
  }

  /// 降级为二级分类：挂到指定一级分类下。
  /// 若自身已有二级分类，则这些子类一并挂到同一目标下，避免出现三层结构（对齐 Web demote）。
  bool demoteCategory(String id, String parentId) {
    if (id == parentId) return false;
    // 严格按 id 校验目标存在（category() 找不到会兜底返回首个，不能用于存在性判断）
    final list = state.raw['categories'] as List?;
    if (list == null) return false;
    Category? c;
    Category? parent;
    for (final e in list) {
      if (e is! Map<String, dynamic>) continue;
      final cid = '${e['id']}';
      if (cid == id) c = Category(e);
      if (cid == parentId) parent = Category(e);
    }
    if (c == null || parent == null) return false;
    if (c.parentId != null &&
        c.parentId!.isNotEmpty &&
        parent.parentId != null &&
        parent.parentId!.isNotEmpty) return false;
    c.raw['parentId'] = parentId;
    for (final k in state.categories) {
      if (k.parentId == id) k.raw['parentId'] = parentId;
    }
    return true;
  }

  /// 同级同类内上下移动一个分类（dir = -1 上移 / +1 下移，对齐 Web moveCat）
  bool moveCategory(String id, int dir) {
    final c = state.categoryById[id];
    if (c == null) return false;
    final list = state.raw['categories'] as List?;
    if (list == null) return false;
    final sibs = state.categories
        .where(
            (x) => x.type == c.type && (x.parentId ?? '') == (c.parentId ?? ''))
        .toList();
    final i = sibs.indexWhere((x) => x.id == id);
    final j = i + dir;
    if (i < 0 || j < 0 || j >= sibs.length) return false;
    final from = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    final toId = sibs[j].id;
    final to = list.indexWhere((e) => e is Map && '${e['id']}' == toId);
    if (from < 0 || to < 0) return false;
    final item = list.removeAt(from);
    list.insert(to, item);
    return true;
  }

  /// 拖拽排序：把分类移到同级同类内的指定位置（对齐 ReorderableListView.onReorder）。
  /// [newIndex] 是该分类在「同级同类」列表中的最终下标（UI 层已按 Flutter 约定修正过）。
  bool reorderCategoryTo(String id, int newIndex) {
    final c = state.categoryById[id];
    if (c == null) return false;
    final list = state.raw['categories'] as List?;
    if (list == null) return false;
    final sibs = state.categories
        .where(
            (x) => x.type == c.type && (x.parentId ?? '') == (c.parentId ?? ''))
        .toList();
    final fromSib = sibs.indexWhere((x) => x.id == id);
    if (fromSib < 0 || newIndex < 0 || newIndex >= sibs.length) return false;
    if (fromSib == newIndex) return true;
    final from = list.indexWhere((e) => e is Map && '${e['id']}' == id);
    if (from < 0) return false;
    // 先取出被拖项，再基于「移除后的同级列表」定位目标，避免下标偏移
    final moved = list.removeAt(from);
    final remain = sibs.where((x) => x.id != id).toList();
    final targetId =
        newIndex >= remain.length ? remain.last.id : remain[newIndex].id;
    final to = list.indexWhere((e) => e is Map && '${e['id']}' == targetId);
    if (to < 0) {
      // 异常兜底：放回原位
      list.insert(from, moved);
      return false;
    }
    // 拖到末尾放在目标之后，否则插到目标之前
    list.insert(newIndex >= remain.length ? to + 1 : to, moved);
    return true;
  }

  /// 迁移数据：把源分类（含其二级）下的账单改挂到目标分类（对齐 Web migrate）
  int migrateCategory(String fromId, String toId) {
    markRecordsChanged();
    if (fromId == toId) return 0;
    // 严格校验目标真实存在（不依赖 category() 的兜底）
    final inList = (state.raw['categories'] as List?)
        ?.any((e) => e is Map<String, dynamic> && '${e['id']}' == toId);
    if (inList != true) return 0;
    final ids = <String>{fromId};
    for (final c in state.categories) {
      if (c.parentId == fromId) ids.add(c.id);
    }
    var n = 0;
    for (final r in records) {
      if (ids.contains(r.catId)) {
        r.raw['catId'] = toId;
        n++;
      }
    }
    markRecordsChanged();
    return n;
  }

  /// 批量改色：目标分类及其二级分类统一颜色（对齐 Web openColorBatch）
  void setCategoryColor(String id, String color, {bool includeKids = true}) {
    // 严格按 id 校验：category() 找不到会兜底返回第一个分类，
    // 用它做存在性判断会把第一个分类改成目标颜色。
    if (state.categoryById[id] == null) return;
    for (final c in state.categories) {
      if (c.id == id || (includeKids && c.parentId == id))
        c.raw['color'] = color;
    }
  }

  /// 删除分类：子类一起删，账单改挂到同类兜底分类（对齐 deleteCategory）
  bool deleteCategory(String id) {
    markRecordsChanged();
    final cat = state.categoryById[id];
    if (cat == null || cat.type == 'transfer') return false;
    final ids = <String>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final c in state.categories) {
        final pid = c.parentId;
        if (pid != null && ids.contains(pid) && !ids.contains(c.id)) {
          ids.add(c.id);
          grew = true;
        }
      }
    }
    final rest = state.categories
        .where((c) => c.type == cat.type && !ids.contains(c.id))
        .toList();
    if (rest.isEmpty) return false;
    final fallback = rest.firstWhere(
      (c) => c.id == (cat.type == 'expense' ? 'other' : 'other_i'),
      orElse: () => rest.first,
    );
    for (final r in records) {
      if (ids.contains(r.catId)) r.raw['catId'] = fallback.id;
    }
    for (final t in state.templates) {
      if (ids.contains('${t['catId']}')) t['catId'] = fallback.id;
    }
    // 分类预算按 catId 存在顶层 map：分类删了预算条目不删会变成死数据，
    // 将来建回同 id 分类还会「复活」一笔没人设过的预算。
    final catBudget = state.raw['categoryBudget'];
    if (catBudget is Map) {
      for (final id in ids) {
        catBudget.remove(id);
      }
    }
    (state.raw['categories'] as List)
        .removeWhere((e) => e is Map && ids.contains('${e['id']}'));
    markRecordsChanged();
    return true;
  }

  /// 根据账单名称/备注自动匹配分类 id（仅同类型分类）。
  /// 优先精确名称、其次名称包含、最后按常见消费关键词映射；
  /// 匹配不到返回 null（保持当前默认分类）。
  String? autoCategoryIdFor(String type, String note) {
    final q = note.trim().toLowerCase();
    if (q.isEmpty) return null;
    final cats = state.categories.where((c) => c.type == type).toList();
    if (cats.isEmpty) return null;
    // 1) 精确同名
    for (final c in cats) {
      if (c.name.trim().toLowerCase() == q) return c.id;
    }
    // 2) 名称被备注包含：取最长名称，避免「午餐」被「餐」等短词抢走
    String? best;
    var bestLen = 0;
    for (final c in cats) {
      final n = c.name.trim().toLowerCase();
      if (n.length < 2) continue;
      if (q.contains(n) && n.length > bestLen) {
        best = c.id;
        bestLen = n.length;
      }
    }
    if (best != null) return best;
    // 3) 常见关键词 → 目标分类名 / id（找不到目标时回退到分组根分类）
    const rules = <List<String>>[
      ['早餐', '早餐'],
      ['午餐', '午餐'],
      ['午饭', '午餐'],
      ['晚餐', '晚餐'],
      ['晚饭', '晚餐'],
      ['夜宵', '夜宵'],
      ['咖啡', '咖啡'],
      ['星巴克', '咖啡'],
      ['瑞幸', '咖啡'],
      ['奶茶', '奶茶'],
      ['外卖', '外卖'],
      ['餐', '餐饮'],
      ['饭', '餐饮'],
      ['火锅', '餐饮'],
      ['烧烤', '餐饮'],
      ['零食', '零食'],
      ['水果', '水果零食'],
      ['打车', '打车'],
      ['滴滴', '打车'],
      ['出租', '打车'],
      ['网约车', '打车'],
      ['地铁', '地铁'],
      ['公交', '公交'],
      ['加油', '加油'],
      ['停车', '停车'],
      ['高铁', '交通'],
      ['火车', '交通'],
      ['机票', '旅行'],
      ['飞机', '旅行'],
      ['旅行', '旅行'],
      ['酒店', '旅行'],
      ['超市', '超市'],
      ['衣服', '服饰'],
      ['服饰', '服饰'],
      ['鞋', '服饰'],
      ['数码', '数码'],
      ['手机', '数码'],
      ['电脑', '数码'],
      ['日用', '日用'],
      ['购物', '购物'],
      ['淘宝', '购物'],
      ['京东', '购物'],
      ['拼多多', '购物'],
      ['房租', '房租'],
      ['租金', '房租'],
      ['水费', '水费'],
      ['电费', '电费'],
      ['燃气', '燃气'],
      ['物业', '物业费'],
      ['居家', '居家'],
      ['家具', '居家'],
      ['家电', '居家'],
      ['话费', '话费'],
      ['宽带', '宽带'],
      ['流量', '流量'],
      ['通讯', '通讯'],
      ['医院', '医疗'],
      ['医疗', '医疗'],
      ['挂号', '挂号'],
      ['药', '药品'],
      ['体检', '体检'],
      ['学费', '学费'],
      ['教育', '教育'],
      ['书', '书籍'],
      ['课程', '培训'],
      ['培训', '培训'],
      ['电影', '电影'],
      ['游戏', '游戏'],
      ['KTV', 'KTV'],
      ['演唱会', '演唱会'],
      ['会员', '会员订阅'],
      ['娱乐', '娱乐'],
      ['宠物', '宠物'],
      ['猫', '宠物'],
      ['狗', '宠物'],
      ['运动', '运动'],
      ['健身', '健身'],
      ['美容', '美容'],
      ['美发', '美发'],
      ['护肤', '护肤'],
      ['烟', '烟酒'],
      ['酒', '烟酒'],
      ['办公', '办公'],
      ['打印', '办公'],
      ['母婴', '母婴'],
      ['奶粉', '母婴'],
      ['维修', '居家维修'],
      ['捐款', '公益捐赠'],
      ['公益', '公益捐赠'],
      ['工资', '工资'],
      ['薪资', '工资'],
      ['兼职', '兼职收入'],
      ['副业', '兼职收入'],
      ['稿费', '兼职收入'],
      ['理财', '理财收益'],
      ['基金', '理财收益'],
      ['股票', '理财收益'],
      ['利息', '理财收益'],
      ['分红', '理财收益'],
      ['红包', '红包礼金'],
      ['礼金', '红包礼金'],
      ['报销', '报销款'],
      ['退款', '退款'],
      ['退货', '退款'],
      ['租金收入', '租金收入'],
    ];
    for (final rule in rules) {
      if (!q.contains(rule[0].toLowerCase())) continue;
      final target = rule[1];
      // 精确 id / 名称
      for (final c in cats) {
        if (c.id == target || c.name == target) return c.id;
      }
      // 名称包含目标（如「交通出行」）
      for (final c in cats) {
        if (c.name.contains(target)) return c.id;
      }
    }
    return null;
  }
}
