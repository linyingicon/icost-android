part of 'store.dart';

extension StoreTags on Store {
  /// 确保标签存在：优先复用同名标签，不存在时创建并返回新 ID。
  /// 用于系统自动打标，避免新装账本因缺少预置标签而静默漏标。
  String? ensureTag(String name) {
    final nm = name.trim();
    if (nm.isEmpty) return null;
    for (final t in state.tags) {
      if (t.name == nm) return t.id;
    }
    return addTag(nm)?.id;
  }

  Tag? channelTag(String channel) {
    if (!Store.channelTagNames.containsKey(channel)) return null;
    // 先找名称完全一致的官方标签；找不到时接受用户手输的等价名称
    // （applepay / ApplePay / apple pay），避免重复建标签且让手输标签生效。
    for (final t in state.tags) {
      if (t.name == Store.channelTagNames[channel]) return t;
    }
    for (final t in state.tags) {
      if (Store.channelOfTagName(t.name) == channel) return t;
    }
    return null;
  }

  /// 取渠道标签，没有就创建；渠道值非法时返回 null
  Tag? ensureChannelTag(String channel) {
    if (!Store.channelTagNames.containsKey(channel)) return null;
    return channelTag(channel) ??
        addTag(Store.channelTagNames[channel]!, color: '#5E5CE6');
  }

  /// 所有渠道标签的 ID（用于互斥：一笔账单只保留一个渠道标签）
  Set<String> channelTagIds() => {
        for (final t in state.tags)
          if (Store.channelOfTagName(t.name).isNotEmpty) t.id
      };

  /// 从标签列表反推支付渠道：移动支付优先于线下刷卡
  String channelFromTagIds(Iterable<String> ids) {
    final set = ids.toSet();
    // 不能只认官方标签名：用户可能自己建了 applepay / ApplePay 标签，
    // 同时官方「Apple Pay」也存在，按 channelTag() 取 ID 会漏掉手输标签。
    for (final c in const [
      'applepay',
      'unionpay_qr',
      'wechat_alipay',
      'card'
    ]) {
      for (final t in state.tags) {
        if (set.contains(t.id) && Store.channelOfTagName(t.name) == c) {
          return c;
        }
      }
    }
    return '';
  }

  Tag? addTag(String name, {String color = '#0A84FF'}) {
    final nm = name.trim();
    if (nm.isEmpty || nm.length > 12) return null;
    if (state.tags.any((t) => t.name == nm)) return null;
    final raw = <String, dynamic>{
      'id': 'tag${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': nm,
      'color': color,
    };
    final list =
        state.raw['tags'] as List? ?? (state.raw['tags'] = <dynamic>[]);
    list.add(raw);
    return Tag(raw);
  }

  bool updateTag(String id, {String? name, String? color}) {
    for (final t in state.tags) {
      if (t.id != id) continue;
      final nm = (name ?? '').trim();
      if (nm.isNotEmpty && nm.length <= 12) t.raw['name'] = nm;
      if (color != null) t.raw['color'] = color;
      return true;
    }
    return false;
  }

  bool removeTag(String id) {
    final list = state.raw['tags'] as List?;
    if (list == null) return false;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    for (final r in records) {
      final ids = r.raw['tagIds'];
      if (ids is List) ids.removeWhere((x) => '$x' == id);
    }
    return true;
  }

  Map<String, dynamic>? addTemplate(Map<String, dynamic> data) {
    final list = state.raw['templates'] as List? ??
        (state.raw['templates'] = <dynamic>[]);
    list.add(data);
    return data;
  }

  bool removeTemplate(String id) {
    final list = state.raw['templates'] as List?;
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    return list.length != before;
  }
}
