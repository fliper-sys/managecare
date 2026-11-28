import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards against stacked or duplicated edits: every v2 source file must have
/// balanced brackets and declare each top-level class once.
void main() {
  final roots = ['lib/design', 'lib/shared_features', 'lib/templates', 'lib/features/retail'];
  final files = [
    for (final r in roots)
      if (Directory(r).existsSync())
        ...Directory(r).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
  ];

  test('v2 sources are found', () => expect(files, isNotEmpty));

  for (final f in files) {
    test('structure of ${f.path}', () {
      final s = f.readAsStringSync();
      expect(s.split('{').length, s.split('}').length, reason: 'unbalanced braces');
      expect(s.split('(').length, s.split(')').length, reason: 'unbalanced parentheses');
      final names = RegExp(r'^(?:abstract |final |sealed )?class (\w+)', multiLine: true).allMatches(s).map((m) => m.group(1)).toList();
      expect(names.toSet().length, names.length, reason: 'a class is declared twice: $names');
    });
  }
}
