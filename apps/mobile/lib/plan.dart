// What Ask todone answers, in the one Markdown format the web reads (sdk/src/plan.ts and the task Markdown in
// sdk/src/tasks.ts): lists of tasks, plus goals, rewards, questions it asks back, lists it needs to read, and changes
// to tasks it was shown. Ported line for line, so the phone reads an answer exactly as the web does.
import 'goals.dart';
import 'tasks.dart';

const priMark = ['⏫', '🔼', '🔽'];
final _line = RegExp(r'^([ \t]*)- \[([ xX])\] (.*)$');

Map<String, dynamic> _meta(String text) {
  var s = text;
  final t = <String, dynamic>{};
  s = s.replaceFirstMapped(
    RegExp(
      r' ?🔁 ([a-z0-9 ]+?)(?= [^\sa-z0-9]|$)',
      caseSensitive: false,
      unicode: true,
    ),
    (m) {
      final r = m[1]!.trim();
      if (!validRepeat(r)) return m[0]!;
      t['rep'] = r.toLowerCase();
      return '';
    },
  );
  s = s.replaceFirstMapped(RegExp(r' ?📅 (\d{4}-\d{2}-\d{2})', unicode: true), (
    m,
  ) {
    t['due'] = m[1];
    return '';
  });
  s = s.replaceFirstMapped(
    RegExp(r' ?💪 ?(xs|xl|s|m|l)\b', caseSensitive: false, unicode: true),
    (m) {
      t['effort'] = m[1]!.toLowerCase();
      return '';
    },
  );
  s = s.replaceFirstMapped(RegExp(r' ?(⏫|🔼|🔽)', unicode: true), (m) {
    t['pri'] = priMark.indexOf(m[1]!) + 1;
    return '';
  });
  s = s.replaceFirstMapped(
    RegExp(r' ?⏰ ([01]?\d|2[0-3]):([0-5]\d)', unicode: true),
    (m) {
      t['at'] = '${m[1]!.padLeft(2, '0')}:${m[2]}'; // as sdk plan.ts; dropped when applied (ask.dart)
      return '';
    },
  );
  s = s.replaceFirstMapped(RegExp(r' ?⏱️? ([0-9hm.]+)', unicode: true), (m) {
    final v = parseMinutes(m[1]!);
    if (v != null) t['est'] = v;
    return '';
  });
  s = s.replaceFirstMapped(RegExp(r' ?⏳ ([0-9hm.]+)', unicode: true), (m) {
    final v = parseMinutes(m[1]!);
    if (v != null) t['spent'] = v;
    return '';
  });
  t['title'] = s.trim();
  return t;
}

// Task lines (two-space indent = a step); anything else is dropped.
List<Task> parseTasks(String md) {
  final tasks = <Task>[];
  for (final line in md.split('\n')) {
    final m = _line.firstMatch(line);
    if (m == null) continue;
    final task = <String, dynamic>{
      'id': uid(),
      'done': m[2] != ' ',
      'sub': <Task>[],
      ..._meta(m[3]!),
    };
    if (m[1]!.isNotEmpty && tasks.isNotEmpty) {
      (tasks.last['sub'] as List).add(task);
    } else {
      tasks.add(task);
    }
  }
  return tasks;
}

String _taskLine(Task t, String indent) {
  final est = t['est'] as num?;
  final spent = t['spent'] as num?;
  String mins(num m) {
    final h = m ~/ 60, r = (m % 60).round();
    return h > 0 ? '${h}h${r > 0 ? '${r}m' : ''}' : '${r}m';
  }

  final fields =
      '${t['pri'] is int ? ' ${priMark[(t['pri'] as int) - 1]}' : ''}'
      '${t['effort'] != null ? ' 💪 ${t['effort']}' : ''}'
      '${t['rep'] != null ? ' 🔁 ${t['rep']}' : ''}'
      '${est != null && est > 0 ? ' ⏱ ${mins(est)}' : ''}'
      '${t['due'] != null ? ' 📅 ${t['due']}' : ''}'
      '${spent != null && spent > 0 ? ' ⏳ ${mins(spent)}' : ''}';
  return '$indent- [${isDone(t) ? 'x' : ' '}] ${t['title']}$fields';
}

String serialize(List<Task> tasks) =>
    '${[
      for (final t in tasks) ...[_taskLine(t, ''), for (final s in subOf(t)) _taskLine(s, '  ')],
    ].join('\n')}\n';

final _heading = RegExp(r'^#{1,3}\s+(.+?)\s*#*\s*$');

List<({String? name, List<Task> tasks})> parseLists(String md) {
  final groups = <({String? name, StringBuffer text})>[
    (name: null, text: StringBuffer()),
  ];
  for (final line in md.split('\n')) {
    final h = _heading.firstMatch(line);
    if (h != null) {
      final n = h[1]!.trim();
      groups.add((
        name: n.length > 60 ? n.substring(0, 60) : n,
        text: StringBuffer(),
      ));
    } else {
      groups.last.text.writeln(line);
    }
  }
  return [
    for (final g in groups)
      (name: g.name, tasks: parseTasks(g.text.toString())),
  ].where((g) => g.tasks.isNotEmpty).toList();
}

// Tasks as sent for the AI to change: numbered [#n], notes as "> " lines. refs[n] is the task's id.
({String md, Map<int, String> refs, int next}) numbered(
  List<Task> tasks, [
  int from = 1,
]) {
  final refs = <int, String>{};
  var n = from;
  List<String> line(Task t, String indent) {
    refs[n] = t['id'] as String;
    final out = [
      '$indent${serialize([
        {...t, 'sub': <Task>[]},
      ]).trim()} [#${n++}]',
    ];
    final note = t['note'] as String?;
    if (note != null && note.isNotEmpty) {
      final flat = note.replaceAll(RegExp(r'\s+'), ' ');
      out.add(
        '$indent  > ${flat.length > 400 ? flat.substring(0, 400) : flat}',
      );
    }
    return out;
  }

  final md = [
    for (final t in tasks) ...[
      ...line(t, ''),
      for (final u in subOf(t)) ...line(u, '  '),
    ],
  ].join('\n');
  return (md: md, refs: refs, next: n);
}

class Change {
  Change(this.ref, this.op, {this.to, this.set});
  final int ref;
  final String op; // done | delete | move | edit
  final String? to;
  final Map<String, dynamic>? set;
  String? why;

  String get label => switch (op) {
    'done' => 'Mark done',
    'delete' => 'Delete',
    'move' => 'Move to $to',
    _ => [
      if (set!['title'] != null) 'Rename to “${set!['title']}”',
      if (set!['due'] != null) 'Due ${set!['due']}',
      if (set!['pri'] is int)
        '${['High', 'Medium', 'Low'][(set!['pri'] as int) - 1]} priority',
      if (set!['est'] != null) '${set!['est']}m',
      if (set!['effort'] != null)
        'Effort ${(set!['effort'] as String).toUpperCase()}',
    ].join(' · '),
  };
}

Change? _changeLine(String line) {
  final m = RegExp(
    r'^\s*-\s*(done|delete|move|edit)\s+#(\d+)\s*(.*)$',
    caseSensitive: false,
  ).firstMatch(line);
  if (m == null) return null;
  final op = m[1]!.toLowerCase(), ref = int.parse(m[2]!), rest = m[3]!.trim();
  if (op == 'done' || op == 'delete') return Change(ref, op);
  if (op == 'move') {
    var to = rest
        .replaceFirst(RegExp(r'^(→|->|to)\s*', caseSensitive: false), '')
        .trim();
    if (to.length > 60) to = to.substring(0, 60);
    return to.isEmpty ? null : Change(ref, op, to: to);
  }
  final ts = parseLists('- [ ] ${rest.replaceFirst(RegExp(r'^\|\s*'), '')}');
  if (ts.isEmpty) return null;
  final t = ts.first.tasks.first;
  final set = <String, dynamic>{};
  final title = t['title'] as String;
  if (title.isNotEmpty) {
    set['title'] = title.length > 300 ? title.substring(0, 300) : title;
  }
  for (final k in ['due', 'at', 'est', 'pri', 'effort']) {
    if (t[k] != null) set[k] = t[k];
  }
  return set.isEmpty ? null : Change(ref, 'edit', set: set);
}

final _why = RegExp(r'^\s*>\s*(.+)$');
final _task = RegExp(r'^\s*- \[[ xX]\] ');

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

// Tasks with the "> why" line under each kept as its note.
List<({String? name, List<Task> tasks})> _tasksWithWhy(String md) {
  final why = <String?>[];
  final kept = <String>[];
  for (final line in md.split('\n')) {
    final w = _why.firstMatch(line);
    if (w != null && why.isNotEmpty) {
      why[why.length - 1] ??= _cut(w[1]!.trim(), 300);
    } else {
      if (_task.hasMatch(line)) why.add(null);
      kept.add(line);
    }
  }
  final lists = parseLists(kept.join('\n'));
  var i = 0;
  for (final t in [for (final l in lists) ...flatten(l.tasks)]) {
    final w = i < why.length ? why[i] : null;
    i++;
    if (w != null) t['note'] = w;
  }
  return lists;
}

num? _num(String s) => num.tryParse(s.replaceAll(RegExp(r'[,_\s]'), ''));

Item? _goalLine(String line, int now) {
  final parts = line
      .replaceFirst(RegExp(r'^\s*-\s*(\[[ xX]\]\s*)?'), '')
      .split('|')
      .map((p) => p.trim())
      .toList();
  final title = parts.isNotEmpty ? parts[0] : '';
  if (title.isEmpty || title.length > 120) return null;
  final kind = parts.length > 1 ? parts[1].toLowerCase() : '';
  final how = parts.length > 2 ? parts[2] : '';
  final rest = parts.length > 3 ? parts.sublist(3) : <String>[];
  final listRaw = rest
      .where((p) => RegExp(r'^list:', caseSensitive: false).hasMatch(p))
      .firstOrNull;
  final listName = listRaw == null
      ? null
      : _cut(
          listRaw.replaceFirst(RegExp(r'^list:\s*', caseSensitive: false), ''),
          60,
        );
  final g = <String, dynamic>{
    't': 'goal',
    'id': uid(16),
    'title': title,
    'created': now,
    if (listName != null && listName.isNotEmpty) 'listName': listName,
  };
  if (kind == 'habit') {
    final n =
        RegExp(
          r'(\d)\s*(?:x|×|times)?\s*(?:a|per|/)\s*week',
          caseSensitive: false,
        ).firstMatch(how) ??
        RegExp(r'^(\d)$').firstMatch(how);
    final per = n == null ? 0 : int.parse(n[1]!);
    if (per < 1 || per > 7) return null;
    return {...g, 'kind': 'habit', 'perWeek': per};
  }
  if (kind == 'outcome') {
    final by = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(how)?[1];
    return {...g, 'kind': 'outcome', 'by': ?by};
  }
  if (kind == 'target') {
    final m = RegExp(r'^(-?[\d.,]+)\s*(?:→|->|to)\s*(-?[\d.,]+)\s*(.*)$')
        .firstMatch(how);
    final start = m == null ? null : _num(m[1]!);
    final target = m == null ? null : _num(m[2]!);
    if (start == null || target == null || start == target) return null;
    final unit = m![3]!.trim();
    return {
      ...g,
      'kind': 'target',
      'start': start,
      'target': target,
      if (unit.isNotEmpty) 'unit': _cut(unit, 20),
    };
  }
  if (kind == 'daily') {
    final m = RegExp(r'^([\d.,]+)\s*(.*)$').firstMatch(how);
    final target = m == null ? null : _num(m[1]!);
    if (target == null || target <= 0) return null;
    final unit = m![2]!
        .replaceFirst(RegExp(r'\s*(a|per)\s*day$', caseSensitive: false), '')
        .trim();
    return {
      ...g,
      'kind': 'daily',
      'target': target,
      if (unit.isNotEmpty) 'unit': _cut(unit, 20),
    };
  }
  return null;
}

Item? _rewardLine(String line) {
  final parts = line
      .replaceFirst(RegExp(r'^\s*-\s*(\[[ xX]\]\s*)?'), '')
      .split('|')
      .map((p) => p.trim())
      .toList();
  final title = parts.isNotEmpty ? parts[0] : '';
  final xp = parts.length > 1
      ? _num(parts[1].replaceAll(RegExp('xp', caseSensitive: false), ''))
      : null;
  if (title.isEmpty ||
      title.length > 80 ||
      xp == null ||
      xp != xp.roundToDouble() ||
      xp < 1 ||
      xp > 100000) {
    return null;
  }
  return {'t': 'reward', 'id': uid(16), 'title': title, 'cost': xp.toInt()};
}

class Plan {
  Plan(
    this.lists,
    this.goals,
    this.rewards,
    this.questions,
    this.needs,
    this.changes,
  );
  final List<({String? name, List<Task> tasks})> lists;
  List<Item> goals, rewards;
  List<String> questions;
  final List<String> needs;
  final List<Change> changes;
}

// The answer split into task lists, goals, rewards, questions, needs and changes, as sdk parsePlan.
Plan parsePlan(String md, [int now = 0]) {
  final sections = <({String? name, StringBuffer text})>[
    (name: null, text: StringBuffer()),
  ];
  for (final line in md.split('\n')) {
    final h = _heading.firstMatch(line);
    if (h != null) {
      sections.add((name: h[1]!.trim(), text: StringBuffer()));
    } else {
      sections.last.text.writeln(line);
    }
  }
  bool named(String? n, String re) =>
      n != null && RegExp('^$re\$', caseSensitive: false).hasMatch(n);
  final goals = <Item>[],
      rewards = <Item>[],
      questions = <String>[],
      needs = <String>[],
      changes = <Change>[];
  final tasks = StringBuffer();
  for (final s in sections) {
    final text = s.text.toString();
    final lines = text
        .split('\n')
        .where((l) => RegExp(r'^\s*-\s+\S').hasMatch(l));
    if (named(s.name, 'goals?')) {
      for (final l in lines) {
        final g = _goalLine(l, now);
        if (g != null) goals.add(g);
      }
    } else if (named(s.name, 'rewards?')) {
      for (final l in lines) {
        final r = _rewardLine(l);
        if (r != null) rewards.add(r);
      }
    } else if (named(s.name, 'needs?')) {
      for (final l in lines) {
        needs.add(_cut(l.replaceFirst(RegExp(r'^\s*-\s*'), '').trim(), 60));
      }
    } else if (named(s.name, 'changes?')) {
      for (final l in text.split('\n')) {
        final w = _why.firstMatch(l);
        if (w != null && changes.isNotEmpty && changes.last.why == null) {
          changes.last.why = _cut(w[1]!.trim(), 200);
        } else if (w == null) {
          final c = _changeLine(l);
          if (c != null) changes.add(c);
        }
      }
    } else if (named(s.name, 'questions?')) {
      for (final l in lines) {
        questions.add(
          _cut(
            l.replaceFirst(RegExp(r'^\s*-\s*(\[[ xX]\]\s*)?'), '').trim(),
            200,
          ),
        );
      }
    } else {
      if (s.name != null) tasks.writeln('## ${s.name}');
      tasks.write(text);
    }
  }
  return Plan(
    _tasksWithWhy(tasks.toString()),
    goals.take(20).toList(),
    rewards.take(20).toList(),
    questions.where((q) => q.isNotEmpty).take(3).toList(),
    needs.where((n) => n.isNotEmpty).take(3).toList(),
    changes.take(200).toList(),
  );
}
