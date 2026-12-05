/// Pure rules for the generic v2 owner home.
library;

/// Same normalisation the old owner dashboard used to pick its tiles.
String tileKey(String? businessType) => (businessType ?? '').toLowerCase().replaceAll('_', '').replaceAll(' ', '');

/// Whole days left on a plan, never negative; null when there is no end date.
int? daysLeft(DateTime? end, DateTime now) => end == null ? null : end.difference(now).inDays.clamp(0, 99999);

/// Filter tiles by title or subtitle; blank keeps everything.
List<T> filterTiles<T>(List<T> all, String query, String Function(T) title, String Function(T) subtitle) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return all.where((t) => title(t).toLowerCase().contains(q) || subtitle(t).toLowerCase().contains(q)).toList();
}

/// Tile columns by width: 2 on phones, 3 on tablets, 4 on wide screens.
int tileColumns(double width) => width >= 900 ? 4 : (width >= 600 ? 3 : 2);

/// Which accent slot (0..3) a business type uses, so each type keeps its own
/// colour from the token set without literal colours.
int accentSlot(String? businessType) {
  final k = tileKey(businessType);
  var h = 0;
  for (final c in k.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h % 4;
}
