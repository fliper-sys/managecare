/// Pure ranking for the Retail spotlight search. No providers, no widgets.
library;

enum SpotlightKind { action, product, customer }

class SpotlightItem {
  const SpotlightItem({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.keywords = const [],
  });

  final SpotlightKind kind;

  /// Action key, product id or customer id.
  final String id;
  final String title;
  final String subtitle;

  /// Extra words that find this item (a barcode, a category, a phone number).
  final List<String> keywords;
}

/// How well [q] matches [item]; null when it does not match at all.
/// Lower is better.
int? _rank(String q, SpotlightItem item) {
  final t = item.title.toLowerCase();
  if (t == q) return 0;
  if (t.startsWith(q)) return 1;
  if (t.split(RegExp(r'[\s\-/]+')).any((w) => w.startsWith(q))) return 2;
  if (t.contains(q)) return 3;
  if (item.keywords.any((k) => k.toLowerCase().startsWith(q))) return 4;
  if (item.keywords.any((k) => k.toLowerCase().contains(q)) || item.subtitle.toLowerCase().contains(q)) return 5;
  return null;
}

const _caps = {SpotlightKind.action: 4, SpotlightKind.product: 6, SpotlightKind.customer: 5};

/// Results in display order: actions, then products, then customers. Within a
/// group the best match comes first, then alphabetical. An empty query shows
/// the actions only.
List<SpotlightItem> spotlightSearch(String query, List<SpotlightItem> items, {Map<SpotlightKind, int> caps = _caps}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) {
    return items.where((i) => i.kind == SpotlightKind.action).take(caps[SpotlightKind.action]! + 2).toList();
  }
  final out = <SpotlightItem>[];
  for (final kind in SpotlightKind.values) {
    final hits = <(int, SpotlightItem)>[];
    for (final i in items.where((i) => i.kind == kind)) {
      final r = _rank(q, i);
      if (r != null) hits.add((r, i));
    }
    hits.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.title.toLowerCase().compareTo(b.$2.title.toLowerCase());
    });
    out.addAll(hits.take(caps[kind]!).map((h) => h.$2));
  }
  return out;
}
