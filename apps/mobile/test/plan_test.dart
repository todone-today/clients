import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:todone/plan.dart';

// plan_expected.json is the web's own parsePlan (sdk/src/plan.ts) on plan_answer.md: the phone must read it the same.
void main() {
  test('an Ask todone answer reads exactly as on the web', () {
    final want = jsonDecode(File('test/plan_expected.json').readAsStringSync()) as Map<String, dynamic>;
    final p = parsePlan(File('test/plan_answer.md').readAsStringSync());
    Map<String, dynamic> strip(Map<String, dynamic> t) => {
          for (final e in t.entries)
            if (e.key != 'id' && e.key != 'created') e.key: e.key == 'sub' ? [for (final s in e.value as List) strip((s as Map).cast<String, dynamic>())] : e.value,
        };
    final got = {
      'lists': [for (final l in p.lists) {'name': l.name, 'tasks': [for (final t in l.tasks) strip(t)]}],
      'goals': [for (final g in p.goals) strip(g)],
      'rewards': [for (final r in p.rewards) strip(r)],
      'questions': p.questions,
      'needs': p.needs,
      'changes': [
        for (final c in p.changes) {'ref': c.ref, 'op': c.op, if (c.to != null) 'to': c.to, if (c.set != null) 'set': c.set, if (c.why != null) 'why': c.why},
      ],
    };
    expect(jsonDecode(jsonEncode(got)), want);
  });
}
