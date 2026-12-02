import 'package:flutter_test/flutter_test.dart';
import 'package:todone/goals.dart';

// Expected values come from the web's sdk/src/goals.ts on the same input.
void main() {
  Map<String, dynamic> t(String id, [Map<String, dynamic> o = const {}]) => {'id': id, 'title': 'x', 'done': false, 'sub': <Map<String, dynamic>>[], ...o};
  test('XP for finished tasks, unticking and logging match the web', () {
    final tasks = [
      t('a1aaaaaa', {'done': true, 'doneAt': 1795000000000, 'est': 45, 'pri': 1, 'due': '2026-11-21', 'effort': 'm', 'goal': 'g1', 'sub': [t('s1'), t('s2')]}),
      t('b1bbbbbb', {'done': true, 'doneAt': 1795000000000, 'pri': 2, 'due': '2026-11-01'}),
      t('c1cccccc'),
    ];
    final items = <Item>[{'t': 'win', 'id': 'c1cccccc', 'title': 'was done', 'at': 1, 'xp': 9, 'by': 'me'}];
    final r = reconcile(items, tasks, '2026-11-21', 'me');
    expect([for (final i in r) [i['id'], i['xp']]], [['a1aaaaaa', 39], ['b1bbbbbb', 8]]);
    final goal = {'t': 'goal', 'id': 'g2gggggg', 'title': 'Water', 'kind': 'daily', 'target': 8, 'created': 0};
    final at = DateTime.utc(2026, 11, 21, 10).millisecondsSinceEpoch;
    var l = logGoal(r, goal, 5, at, 'me');
    l = logGoal(l, goal, 4, at + 1000, 'me');
    expect(balance(l, 'me'), 60);
    expect(l.where((i) => i['t'] == 'win').length, 4);
    expect(identical(reconcile(r, tasks, '2026-11-21', 'me'), r), true); // nothing new: the same list, not saved again
  });
}
