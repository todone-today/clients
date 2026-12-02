// Tasks as the web stores them (sdk/src/tasks.ts). A task stays a plain JSON map, so fields the phone doesn't show
// (files, history, goals, focus time) go back to the server untouched.
import 'dart:math';

typedef Task = Map<String, dynamic>;

final _rand = Random.secure();
const _chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
String uid([int n = 8]) =>
    List.generate(n, (_) => _chars[_rand.nextInt(_chars.length)]).join();

String todayISO([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

Task newTask(String title) => {
  'id': uid(),
  'title': title.trim(),
  'done': false,
  'created': DateTime.now().millisecondsSinceEpoch,
  'sub': <Task>[],
};

List<Task> subOf(Task t) => ((t['sub'] as List?) ?? const []).cast<Task>();
bool isDone(Task t) => t['done'] == true;

// "today", "tomorrow", "Fri", "Dec 3" or "2d late".
String relDue(String due, String today) {
  final k = _day(due).difference(_day(today)).inDays;
  if (k < 0) return '${-k}d late';
  if (k == 0) return 'today';
  if (k == 1) return 'tomorrow';
  final d = _day(due);
  const wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
  return k < 7 ? wd[d.weekday - 1] : '${mo[d.month - 1]} ${d.day}';
}

DateTime _day(String iso) => DateTime.utc(
  int.parse(iso.substring(0, 4)),
  int.parse(iso.substring(5, 7)),
  int.parse(iso.substring(8, 10)),
);
String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
String plusDays(String iso, int n) => _iso(_day(iso).add(Duration(days: n)));

final _repeat = RegExp(
  r'^every (?:weekday|weekend|(?:(\d{1,3}) )?(day|week|month|year)s?)$',
  caseSensitive: false,
);
bool validRepeat(String r) => _repeat.hasMatch(r.trim());

String repeatLabel(String rule) {
  final r = rule.trim().toLowerCase();
  const named = {
    'every day': 'Daily',
    'every weekday': 'Weekdays',
    'every weekend': 'Weekends',
    'every week': 'Weekly',
    'every month': 'Monthly',
    'every year': 'Yearly',
  };
  return named[r] ?? (r.isEmpty ? r : r[0].toUpperCase() + r.substring(1));
}

// The next due day after `from`; months keep the day inside the month (Jan 31 -> Feb 28).
String nextDue(String from, String rule) {
  if (RegExp('week(day|end)', caseSensitive: false).hasMatch(rule)) {
    final weekend = rule.toLowerCase().contains('weekend');
    var d = _day(from);
    do {
      d = d.add(const Duration(days: 1));
    } while ((d.weekday >= 6) != weekend);
    return _iso(d);
  }
  final m = _repeat.firstMatch(rule.trim())!;
  final k = int.parse(m.group(1) ?? '1');
  final unit = m.group(2)!.toLowerCase();
  final d = _day(from);
  if (unit == 'day') return _iso(d.add(Duration(days: k)));
  if (unit == 'week') return _iso(d.add(Duration(days: 7 * k)));
  final months = unit == 'month' ? k : 12 * k;
  final first = DateTime.utc(d.year, d.month + months, 1);
  final last = DateTime.utc(first.year, first.month + 1, 0).day;
  return _iso(DateTime.utc(first.year, first.month, min(d.day, last)));
}

// A repeating task whose next day hasn't come: its box stays locked until then.
bool waiting(Task t, String today) =>
    !isDone(t) &&
    t['rep'] != null &&
    t['due'] != null &&
    (t['due'] as String).compareTo(today) > 0;

Task _without(Task t, List<String> keys) =>
    {...t}..removeWhere((k, _) => keys.contains(k));

// Ticks (or unticks) a task, as the web does: finishing a repeat keeps it done and adds the next one right after it;
// unticking takes that next one back while it's untouched.
List<Task> tick(List<Task> tasks, String id, String today, [String? by]) {
  final skip = <String>{};
  Task next(Task t) {
    var due = nextDue((t['due'] as String?) ?? today, t['rep'] as String);
    while (due.compareTo(today) <= 0) {
      due = nextDue(due, t['rep'] as String);
    }
    return {
      ..._without(t, ['doneAt', 'doneBy', 'spent', 'then']),
      'id': uid(),
      'done': false,
      'due': due,
      'sub': [
        for (final x in subOf(t))
          {
            ..._without(x, ['spent']),
            'id': uid(),
            'done': false,
          },
      ],
    };
  }

  bool untouched(Task t, Task? n) =>
      n != null &&
      !isDone(n) &&
      n['rep'] != null &&
      n['title'] == t['title'] &&
      subOf(n).every((x) => !isDone(x));

  List<Task> walk(List<Task> ts) {
    final out = <Task>[];
    for (final t in ts) {
      if (t['id'] != id) {
        out.add({...t, 'sub': walk(subOf(t))});
        continue;
      }
      final at = DateTime.now().millisecondsSinceEpoch;
      Task finish(Task t) => {
        ...t,
        'done': true,
        'doneAt': at,
        'doneBy': ?by,
        'sub': [
          for (final x in subOf(t)) {...x, 'done': true},
        ],
      };
      if (isDone(t)) {
        final n = t['then'] == null
            ? null
            : ts.where((x) => x['id'] == t['then']).firstOrNull;
        final back = {
          ..._without(t, ['doneAt', 'doneBy', 'then']),
          'done': false,
        };
        if (untouched(t, n)) {
          out.add({...back, 'rep': n!['rep']});
          skip.add(n['id'] as String);
        } else {
          out.add(back);
        }
        continue;
      }
      if (t['rep'] == null) {
        out.add(finish(t));
        continue;
      }
      final n = next(t);
      out.add({
        ..._without(finish(t), ['rep']),
        'then': n['id'],
      });
      out.add(n);
    }
    return out.where((t) => !skip.contains(t['id'])).toList();
  }

  return walk(tasks);
}

// Changes one task (or step) wherever it is.
List<Task> edit(List<Task> tasks, String id, Task Function(Task) f) => [
  for (final t in tasks)
    if (t['id'] == id) f(t) else {...t, 'sub': edit(subOf(t), id, f)},
];

// Takes a task (or step) out; returns what's left and what was taken.
(List<Task>, Task?) take(List<Task> tasks, String id) {
  Task? taken;
  List<Task> walk(List<Task> ts) => [
    for (final t in ts)
      if (t['id'] == id)
        ...(() {
          taken = t;
          return <Task>[];
        })()
      else
        {...t, 'sub': walk(subOf(t))},
  ];
  final rest = walk(tasks);
  return (rest, taken);
}

// ── More of the web's task rules (sdk/src/tasks.ts, apps/web/src/lib/board.ts) ──

const efforts = ['xs', 's', 'm', 'l', 'xl'];
List<String> get effortSizes => efforts;

// How late an open task is, in minutes: past its time today, or any time after its day (a huge number). null if not.
int? lateBy(Task t, String today, int nowMin) {
  final due = t['due'] as String?;
  if (isDone(t) || due == null || due.compareTo(today) > 0) return null;
  if (due.compareTo(today) < 0) return 1 << 30;
  final at = t['at'] as String?;
  if (at == null) return null;
  final m =
      nowMin -
      (int.parse(at.substring(0, 2)) * 60 + int.parse(at.substring(3, 5)));
  return m > 0 ? m : null;
}

String lateLabel(int m) => m < 60 ? '${m}m late' : '${m ~/ 60}h late';

int leadDays(String rule) {
  final m = _repeat.firstMatch(rule.trim());
  if (m == null ||
      RegExp('week(day|end)', caseSensitive: false).hasMatch(rule)) {
    return 0;
  }
  final k = int.parse(m.group(1) ?? '1');
  final unit = m.group(2)!.toLowerCase();
  if (unit == 'day') return k >= 7 ? 1 : 0;
  if (unit == 'week') return 1;
  return 2;
}

// A waiting repeat close enough to show early ("Up next"), and a repeat finished today ("Done for today").
bool upcoming(Task t, String today) =>
    waiting(t, today) &&
    (t['due'] as String).compareTo(
          plusDays(today, leadDays(t['rep'] as String)),
        ) <=
        0;
bool doneToday(Task t, String today) {
  if (!isDone(t) || t['then'] == null || t['doneAt'] is! num) return false;
  return todayISO(
        DateTime.fromMillisecondsSinceEpoch((t['doneAt'] as num).toInt()),
      ) ==
      today;
}

int? parseMinutes(String s) {
  final e = s.toLowerCase().replaceAll(RegExp(r'\s'), '');
  if (RegExp(r'^\d+(\.\d+)?h?$').hasMatch(e)) {
    return (double.parse(e.replaceAll('h', '')) * 60).round();
  }
  if (RegExp(r'^\d+m$').hasMatch(e)) {
    return int.parse(e.substring(0, e.length - 1));
  }
  final m = RegExp(r'^(\d+)h(\d+)m?$').firstMatch(e);
  return m == null
      ? null
      : int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
}

// The board's filters and sorts, as on the web.
enum Show { all, open, done, today, late, undated }

const showNames = {
  Show.all: 'All',
  Show.open: 'Open',
  Show.done: 'Done',
  Show.today: 'Today',
  Show.late: 'Late',
  Show.undated: 'No date',
};

enum SortBy { mine, due, est, pri, name }

const sortNames = {
  SortBy.mine: 'My order',
  SortBy.due: 'Due date',
  SortBy.est: 'How long',
  SortBy.pri: 'Priority',
  SortBy.name: 'A–Z',
};

List<Task> board(
  List<Task> tasks,
  Show show,
  SortBy sort,
  String today,
  int nowMin,
) {
  bool isIt(Task t) => switch (show) {
    Show.all => true,
    Show.open =>
      (!isDone(t) && (!waiting(t, today) || upcoming(t, today))) ||
          doneToday(t, today),
    Show.done => isDone(t),
    Show.today => !isDone(t) && t['due'] == today,
    Show.late => lateBy(t, today, nowMin) != null,
    Show.undated => !isDone(t) && t['due'] == null,
  };
  final shown = show == Show.all
      ? [...tasks]
      : tasks
            .where(
              (t) => isIt(t) || (show != Show.undated && subOf(t).any(isIt)),
            )
            .toList();
  const last = '￿';
  int Function(Task, Task)? by = switch (sort) {
    SortBy.mine => null,
    SortBy.due => (a, b) {
      final d = ((a['due'] as String?) ?? last).compareTo(
        (b['due'] as String?) ?? last,
      );
      return d != 0
          ? d
          : ((a['at'] as String?) ?? '').compareTo((b['at'] as String?) ?? '');
    },
    SortBy.est => (a, b) => ((a['est'] as num?) ?? double.infinity).compareTo(
      (b['est'] as num?) ?? double.infinity,
    ),
    SortBy.pri => (a, b) => ((a['pri'] as num?) ?? 4).compareTo(
      (b['pri'] as num?) ?? 4,
    ),
    SortBy.name => (a, b) => (a['title'] as String).toLowerCase().compareTo(
      (b['title'] as String).toLowerCase(),
    ),
  };
  if (by != null) shown.sort(by);
  return shown;
}

// Tasks only (steps belong to their task); repeats waiting for their day aren't counted until it comes.
({int open, int done, int all}) countOf(List<Task> ts, [String? today]) {
  final d = today ?? todayISO();
  final all = ts.where((t) => !waiting(t, d)).toList();
  return (
    open: all.where((t) => !isDone(t)).length,
    done: all.where(isDone).length,
    all: all.length,
  );
}

List<Task> flatten(List<Task> ts) => [
  for (final t in ts) ...[t, ...subOf(t)],
];

// Moves tasks before or after a target, or into it as steps (one level deep), as the web's moveTasks.
List<Task> moveTasks(
  List<Task> tasks,
  List<String> ids,
  String targetId,
  String place,
) {
  if (ids.contains(targetId)) return tasks;
  final moved = <Task>[];
  var rest = tasks;
  for (final id in ids) {
    final (r, t) = take(rest, id);
    if (t != null) moved.add(t);
    rest = r;
  }
  if (moved.isEmpty) return tasks;
  final flat = [
    for (final t in moved) ...[
      {...t, 'sub': <Task>[]},
      ...subOf(t),
    ],
  ];
  final top = rest.indexWhere((t) => t['id'] == targetId);
  if (top >= 0) {
    if (place == 'inside') {
      return [
        for (final t in rest)
          t['id'] == targetId
              ? {
                  ...t,
                  'sub': [...subOf(t), ...flat],
                }
              : t,
      ];
    }
    final i = place == 'before' ? top : top + 1;
    return [...rest.sublist(0, i), ...moved, ...rest.sublist(i)];
  }
  final parent = rest
      .where((t) => subOf(t).any((x) => x['id'] == targetId))
      .firstOrNull;
  if (parent == null) return tasks;
  return [
    for (final t in rest)
      if (t != parent)
        t
      else
        () {
          final sub = [...subOf(t)];
          final i =
              sub.indexWhere((x) => x['id'] == targetId) +
              (place == 'before' ? 0 : 1);
          sub.insertAll(i, flat);
          return {...t, 'sub': sub};
        }(),
  ];
}

// A step becomes a task of its own, right after its parent.
List<Task> unnest(List<Task> tasks, String id) {
  final out = <Task>[];
  for (final t in tasks) {
    final s = subOf(t).where((x) => x['id'] == id).firstOrNull;
    if (s == null) {
      out.add(t);
      continue;
    }
    out.add({...t, 'sub': subOf(t).where((x) => x['id'] != id).toList()});
    out.add({...s, 'sub': <Task>[]});
  }
  return out;
}

// Dates for the "When" stickers: today, tomorrow, next week, next month, next year.
String shiftMonths(String iso, int n) {
  final d = _day(iso);
  final first = DateTime.utc(d.year, d.month + n, 1);
  final last = DateTime.utc(first.year, first.month + 1, 0).day;
  return _iso(DateTime.utc(first.year, first.month, min(d.day, last)));
}

int weekdayOf(String iso) => _day(iso).weekday - 1; // Monday = 0
String weekStart(String iso) => plusDays(iso, -weekdayOf(iso));
DateTime dayOf(String iso) => _day(iso);
