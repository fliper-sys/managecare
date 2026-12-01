import 'package:business_manager/features/retail/search/spotlight_data.dart';
import 'package:flutter_test/flutter_test.dart';

SpotlightItem a(String id, String t, {List<String> k = const []}) => SpotlightItem(kind: SpotlightKind.action, id: id, title: t, keywords: k);
SpotlightItem p(String id, String t, {String sub = '', List<String> k = const []}) => SpotlightItem(kind: SpotlightKind.product, id: id, title: t, subtitle: sub, keywords: k);
SpotlightItem c(String id, String t, {List<String> k = const []}) => SpotlightItem(kind: SpotlightKind.customer, id: id, title: t, keywords: k);

void main() {
  final items = [
    a('sale', 'New sale', k: ['pos', 'sell']),
    a('credit', 'Credit', k: ['debt', 'owe']),
    p('1', 'Indomie Chicken', k: ['6221234']),
    p('2', 'Chicken Seasoning', sub: 'Spices'),
    p('3', 'Rice 50kg', sub: 'Grains'),
    p('4', 'Brown Rice'),
    c('c1', 'Amina Bello', k: ['08031234567']),
    c('c2', 'Rice Seller Ltd'),
  ];

  test('empty query shows actions only', () {
    final r = spotlightSearch('  ', items);
    expect(r.every((i) => i.kind == SpotlightKind.action), isTrue);
    expect(r.length, 2);
  });

  test('prefix beats word start beats contains', () {
    final r = spotlightSearch('rice', items).where((i) => i.kind == SpotlightKind.product).map((i) => i.id).toList();
    expect(r, ['3', '4']); // "Rice 50kg" starts with it, "Brown Rice" has it as a word
  });

  test('groups are ordered actions, products, customers', () {
    final r = spotlightSearch('ri', items);
    final kinds = r.map((i) => i.kind).toList();
    final sorted = [...kinds]..sort((x, y) => x.index.compareTo(y.index));
    expect(kinds, sorted);
  });

  test('keywords and subtitles find items', () {
    expect(spotlightSearch('owe', items).single.id, 'credit');
    expect(spotlightSearch('622123', items).single.id, '1');
    expect(spotlightSearch('0803', items).single.id, 'c1');
    expect(spotlightSearch('spices', items).single.id, '2');
  });

  test('case is ignored and no match gives nothing', () {
    expect(spotlightSearch('INDOMIE', items).single.id, '1');
    expect(spotlightSearch('zzz', items), isEmpty);
  });

  test('each group is capped', () {
    final many = [for (var i = 0; i < 20; i++) p('$i', 'Item $i')];
    expect(spotlightSearch('item', many).length, 6);
  });
}
