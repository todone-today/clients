import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:todone/sort.dart';
import 'package:todone/store.dart';

void main() {
  Map<String, dynamic> t(String id, [Map<String, dynamic> o = const {}]) =>
      {'id': id, 'title': id, 'done': false, 'sub': <Map<String, dynamic>>[], ...o};
  test('late first (oldest first), then undated, then a few planned; never done ones or other kinds', () {
    final l = TodoList(id: 'a', version: 1, name: 'Work', tasks: [
      t('late2', {'due': '2026-11-30'}),
      t('late1', {'due': '2026-11-20'}),
      t('free'),
      t('soon', {'due': '2026-12-05'}),
      t('gone', {'done': true}),
    ]);
    final ideas = TodoList(id: 'i', version: 1, name: 'Brainstorm', kind: 'ideas', tasks: [t('idea')]);
    final d = deckOf([l, ideas], '2026-12-03', rng: Random(1));
    expect([for (final c in d) c.task['id']], ['late1', 'late2', 'free', 'soon']);
    expect(toSort([l, ideas], '2026-12-03'), 3);
    expect(dayFor(Choice.week, '2026-12-03'), '2026-12-06'); // a Thursday: by Sunday
    expect(dayFor(Choice.month, '2026-12-03'), '2026-12-31');
  });
}
