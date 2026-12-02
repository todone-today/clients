// Goals, XP and rewards, as the web keeps them (sdk/src/goals.ts): one list of kind "goals" per workspace,
// end-to-end encrypted like any list, whose items are goals, rewards, the XP log and goal logs, told apart by `t`.
// Items stay plain JSON maps so the web and the phone read and write exactly the same thing.
import 'dart:math';

import 'tasks.dart';

typedef Item = Map<String, dynamic>;

const logMax = 5000;
const logsMax = 3000;

bool isGoal(Item i) => i['t'] == 'goal';
bool isReward(Item i) => i['t'] == 'reward';

String _day(DateTime d) => todayISO(d);
// Monday of the week a moment falls in.
String _monday(DateTime d) => weekStart(todayISO(d));

const effortXp = {'xs': 0, 's': 3, 'm': 6, 'l': 10, 'xl': 15};

// XP for finishing a task: 5, + estimate/5 (up to 4 h), + effort, + 6 high / 3 medium priority, + 4 on time,
// + 2 a step (up to 10), + 5 toward a goal.
int xpFor(Task t, String doneDay) {
  final est = ((t['est'] as num?) ?? 0).toDouble();
  final effort = (min(est, 240) / 5).round();
  final size = effortXp[t['effort']] ?? 0;
  final urgency = t['pri'] == 1
      ? 6
      : t['pri'] == 2
      ? 3
      : 0;
  final due = t['due'] as String?;
  final onTime = due != null && doneDay.compareTo(due) <= 0 ? 4 : 0;
  final steps = min(subOf(t).length * 2, 10);
  final goal = t['goal'] != null ? 5 : 0;
  return 5 + effort + size + urgency + onTime + steps + goal;
}

// Someone's XP to spend (everyone's without `by`).
int balance(List<Item> items, [String? by]) => items.fold(0, (n, i) {
  if ((i['t'] == 'win' || i['t'] == 'carried') &&
      (by == null || i['by'] == by)) {
    return n + ((i['xp'] as num?) ?? 0).toInt();
  }
  return n;
});

// The XP log after the lists changed: a win for every finished task not in it yet, none for one unticked.
// Tasks that are gone keep their XP. Returns the same list object when nothing changed.
List<Item> reconcile(
  List<Item> items,
  List<Task> tasks,
  String today,
  String? me,
) {
  final byId = {for (final t in flatten(tasks)) t['id']: t};
  final logged = {
    for (final i in items)
      if (i['t'] == 'win') i['id'],
  };
  var changed = false;
  final kept = items.where((i) {
    if (i['t'] != 'win' || i['spend'] == true) return true;
    final t = byId[i['id']];
    if (t != null && !isDone(t)) {
      changed = true;
      return false;
    }
    return true;
  }).toList();
  final added = <Item>[];
  for (final t in tasks) {
    if (isDone(t) && t['doneAt'] is num && !logged.contains(t['id'])) {
      final by = (t['doneBy'] as String?) ?? me;
      added.add({
        't': 'win',
        'id': t['id'],
        'title': t['title'],
        'at': t['doneAt'],
        'xp': xpFor(t, today),
        'by': ?by,
        if (t['goal'] != null) 'goal': t['goal'],
      });
    }
  }
  return changed || added.isNotEmpty ? [...kept, ...added] : items;
}

// Keeps the log under its cap: the oldest wins become one "carried" total per person.
List<Item> fold(List<Item> items) {
  final log = items.where((i) => i['t'] == 'win').toList()
    ..sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  if (log.length <= logMax) return items;
  final old = log.sublist(0, log.length - logMax + 500).toSet();
  final carried = <String, int>{};
  for (final i in items) {
    if ((i['t'] == 'win' && old.contains(i)) || i['t'] == 'carried') {
      final by = (i['by'] as String?) ?? '';
      carried[by] = (carried[by] ?? 0) + (i['xp'] as num).toInt();
    }
  }
  return [
    ...items.where(
      (i) => i['t'] != 'carried' && !(i['t'] == 'win' && old.contains(i)),
    ),
    for (final e in carried.entries)
      {
        't': 'carried',
        'id': uid(16),
        'xp': e.value,
        if (e.key.isNotEmpty) 'by': e.key,
      },
  ];
}

// Logs a value toward a goal. The first log of a goal each day earns 3 XP; a daily goal's amount reaching its
// target earns 10 more, once that day.
List<Item> logGoal(List<Item> items, Item goal, num value, int at, String? by) {
  final d = _day(DateTime.fromMillisecondsSinceEpoch(at));
  bool mine(Item i) =>
      i['t'] == 'win' &&
      i['log'] == true &&
      i['goal'] == goal['id'] &&
      (i['by'] ?? '') == (by ?? '') &&
      _day(DateTime.fromMillisecondsSinceEpoch((i['at'] as num).toInt())) == d;
  final earned = items.where(mine).length;
  Item win(int xp, String title) => {
    't': 'win',
    'id': uid(16),
    'title': title,
    'at': at,
    'xp': xp,
    'goal': goal['id'],
    'log': true,
    'by': ?by,
  };
  final out = [
    ...items,
    {
      't': 'log',
      'id': uid(16),
      'goal': goal['id'],
      'at': at,
      'value': value,
      'by': ?by,
    },
  ];
  if (earned == 0) out.add(win(3, 'Logged: ${goal['title']}'));
  final target = goal['target'] as num?;
  if (goal['kind'] == 'daily' && target != null && target > 0 && earned < 2) {
    final before = items
        .where(
          (i) =>
              i['t'] == 'log' &&
              i['goal'] == goal['id'] &&
              _day(
                    DateTime.fromMillisecondsSinceEpoch(
                      (i['at'] as num).toInt(),
                    ),
                  ) ==
                  d,
        )
        .fold<num>(0, (n, l) => n + (l['value'] as num));
    if (before < target && before + value >= target) {
      out.add(win(10, "Hit today's ${goal['title']}"));
    }
  }
  final logs = out.where((i) => i['t'] == 'log').toList();
  if (logs.length <= logsMax) return out;
  logs.sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  final old = logs.sublist(0, logs.length - logsMax).toSet();
  return out.where((i) => !old.contains(i)).toList();
}

class Progress {
  Progress({
    required this.logs,
    required this.current,
    required this.towards,
    required this.today,
    required this.daysHit,
    required this.done,
    required this.total,
    required this.next,
    required this.weeks,
    required this.thisWeek,
  });
  final List<Item> logs;
  final num? current;
  final double towards;
  final num today;
  final int daysHit, done, total, thisWeek;
  final Task? next;
  final List<({String week, int n})> weeks;
}

// How a goal is going, the way its kind measures it (same rules as the web).
Progress goalProgress(
  Item goal,
  List<Task> tasks,
  List<Item> items, [
  DateTime? at,
]) {
  final now = at ?? DateTime.now();
  final linked = flatten(tasks).where((t) => t['goal'] == goal['id']).toList();
  final weeks = <({String week, int n})>[];
  final counts = <String, int>{};
  for (var w = 7; w >= 0; w--) {
    final k = _monday(now.subtract(Duration(days: w * 7)));
    weeks.add((week: k, n: 0));
    counts[k] = 0;
  }
  for (final i in items) {
    final win =
        i['t'] == 'win' &&
        i['spend'] != true &&
        i['log'] != true &&
        i['goal'] == goal['id'];
    final log = i['t'] == 'log' && i['goal'] == goal['id'];
    if (win || log) {
      final k = _monday(
        DateTime.fromMillisecondsSinceEpoch((i['at'] as num).toInt()),
      );
      if (counts.containsKey(k)) counts[k] = counts[k]! + 1;
    }
  }
  final ws = [for (final w in weeks) (week: w.week, n: counts[w.week]!)];
  final logs =
      items.where((i) => i['t'] == 'log' && i['goal'] == goal['id']).toList()
        ..sort((a, b) => (a['at'] as num).compareTo(b['at'] as num));
  final today = _day(now);
  final perDay = <String, num>{};
  for (final l in logs) {
    final k = _day(
      DateTime.fromMillisecondsSinceEpoch((l['at'] as num).toInt()),
    );
    perDay[k] = (perDay[k] ?? 0) + (l['value'] as num);
  }
  final thisMonday = ws.last.week;
  final num? current = logs.isNotEmpty
      ? logs.last['value'] as num
      : goal['start'] as num?;
  final target = goal['target'] as num?;
  final start = goal['start'] as num?;
  final span = (target ?? 0) - (start ?? 0);
  final towards =
      goal['kind'] == 'target' &&
          current != null &&
          target != null &&
          start != null &&
          span != 0
      ? ((current - start) / span).clamp(0, 1).toDouble()
      : 0.0;
  return Progress(
    logs: logs,
    current: current,
    towards: towards,
    today: perDay[today] ?? 0,
    daysHit: perDay.entries
        .where(
          (e) =>
              e.key.compareTo(thisMonday) >= 0 &&
              e.key.compareTo(today) <= 0 &&
              target != null &&
              e.value >= target,
        )
        .length,
    done: linked.where(isDone).length,
    total: linked.length,
    next: linked.where((t) => !isDone(t)).firstOrNull,
    weeks: ws,
    thisWeek: ws.last.n,
  );
}

// A habit is a repeating task; "N times a week" takes the nearest repeat rule.
String habitRule([int perWeek = 3]) => perWeek >= 6
    ? 'every day'
    : perWeek == 5
    ? 'every weekday'
    : perWeek >= 3
    ? 'every 2 days'
    : perWeek == 2
    ? 'every 3 days'
    : 'every week';

Task goalTask(Item g, String title, bool habit) => {
  'id': uid(),
  'title': title,
  'done': false,
  'sub': <Task>[],
  'goal': g['id'],
  if (habit) 'rep': habitRule((g['perWeek'] as int?) ?? 3),
  if (habit) 'due': todayISO(),
};

String fmtNum(num n) {
  final r = (n * 10).round() / 10;
  final s = r == r.roundToDouble() ? r.toInt().toString() : r.toString();
  // Thousands with commas: 21,500.
  final m = RegExp(r'^(-?)(\d+)(.*)$').firstMatch(s)!;
  final whole = m[2]!.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${m[1]}$whole${m[3]}';
}

// A number with its unit: a currency goes in front (₹21,500), anything else after (71.8 kg).
String withUnit(num n, String? unit) => unit == null
    ? fmtNum(n)
    : const ['₹', r'$', '€', '£'].contains(unit)
    ? '$unit${fmtNum(n)}'
    : '${fmtNum(n)} $unit';

String kindLabel(Item g) {
  return switch (g['kind']) {
    'habit' => '${g['perWeek'] ?? 1}× a week',
    'target' =>
      'Reach ${g['target'] != null ? withUnit(g['target'], g['unit'] as String?) : '?'}${g['by'] != null ? ' by ${shortDay(g['by'])}' : ''}',
    'daily' => '${g['target'] != null ? withUnit(g['target'], g['unit'] as String?) : '?'} a day',
    _ => 'Milestones',
  };
}

String shortDay(String iso) {
  const mo = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final d = dayOf(iso);
  return '${d.day} ${mo[d.month - 1]}';
}

int daysLeft(String by) => dayOf(by).difference(dayOf(todayISO())).inDays;
