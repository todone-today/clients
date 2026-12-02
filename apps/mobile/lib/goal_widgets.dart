// Goals (web Goals.tsx): why each one matters, how it's going, the next step and the if-then plan. Four kinds:
// a habit (showing up N times a week), a target (a number to reach), a daily amount, and an outcome (milestones by
// a date, through linked tasks). Nothing here ever "fails"; logging a little earns XP.
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'goals.dart';
import 'icons.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

final _fills = [
  Fill.butter,
  Fill.pink,
  Fill.cyan,
  Fill.lime,
  Fill.peri,
  Fill.peach,
  Fill.aqua,
];
Color goalFill(String id) {
  var h = 7;
  for (final c in id.codeUnits) {
    h = ((h * 31 + c) & 0xFFFFFFFF).toSigned(32);
  }
  return _fills[(h & 0xFFFFFFFF) % _fills.length];
}

// One-tap starting points, one of each kind.
final starters = <(Map<String, dynamic>, String, Color)>[
  (
    {'title': 'Read most days', 'kind': 'habit', 'perWeek': 5},
    'A habit · 5× a week',
    Fill.lime,
  ),
  (
    {
      'title': 'Drink 8 glasses of water',
      'kind': 'daily',
      'target': 8,
      'unit': 'glasses',
    },
    'A daily amount',
    Fill.cyan,
  ),
  (
    {
      'title': 'Save ₹50,000',
      'kind': 'target',
      'start': 0,
      'target': 50000,
      'unit': '₹',
    },
    'A number to reach',
    Fill.butter,
  ),
  (
    {'title': 'Ship my side project', 'kind': 'outcome'},
    'Milestones, by a date',
    Fill.pink,
  ),
];

// Saves a new or edited goal, and the first steps it came with as tasks (a habit's one step repeats).
Future<void> saveGoal(
  Store store,
  Item g,
  List<String> steps,
  String? listId,
) async {
  await store.changeGoals(
    (xs) => xs.any((x) => x['id'] == g['id'])
        ? [for (final x in xs) x['id'] == g['id'] ? g : x]
        : [...xs, g],
  );
  if (steps.isNotEmpty && listId != null) {
    await store.setTasks(
      listId,
      (ts) => [
        ...ts,
        ...(g['kind'] == 'habit'
            ? [goalTask(g, steps.first, true)]
            : [for (final s in steps) goalTask(g, s, false)]),
      ],
    );
  }
}

Future<void> openGoalDialog(
  BuildContext context,
  Store store, {
  Item? initial,
  Map<String, dynamic>? preset,
  String? list,
}) => Navigator.push(
  context,
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        GoalDialog(store: store, initial: initial, preset: preset, list: list),
  ),
);

// ── The Goals page ──
class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key, required this.store, required this.onOpenList});
  final Store store;
  final ValueChanged<String> onOpenList;

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final goals = store.goals;
        final open = goals.where((g) => g['done'] == null).toList();
        final achieved = goals.where((g) => g['done'] != null).toList();
        final lists = store.lists;
        final groups = [
          for (final l in lists)
            (
              l.id,
              l.name,
              l.icon,
              open.where((g) => g['list'] == l.id).toList(),
            ),
          (
            '',
            'No list',
            null,
            open.where((g) => !lists.any((l) => l.id == g['list'])).toList(),
          ),
        ].where((x) => x.$4.isNotEmpty).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Text('GOALS', style: display(56, color: tone.ink)),
            const SizedBox(height: 8),
            Text(
              open.isNotEmpty
                  ? '${open.length} going${achieved.isNotEmpty ? ', ${achieved.length} achieved' : ''}. One small step today counts.'
                  : 'Pick one thing. Small steps, every one counted.',
              style: body(size: 18, weight: FontWeight.w700, color: tone.ink),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: StickerButton(
                label: 'New goal',
                icon: Icons.add_rounded,
                fill: Fill.lime,
                onTap: () => openGoalDialog(context, store),
              ),
            ),
            if (goals.isEmpty) ...[const SizedBox(height: 22), _HowItWorks()],
            for (final (id, name, icon, gs) in groups) ...[
              if (groups.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 22, bottom: 4),
                  child: id.isEmpty
                      ? SideHead(name)
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: Tile(
                            fill: listColor(id),
                            label: 'Open $name',
                            onTap: () => onOpenList(id),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(listIcon(id, name, icon), size: 17),
                                const SizedBox(width: 6),
                                Text(name),
                              ],
                            ),
                          ),
                        ),
                ),
              const SizedBox(height: 10),
              for (final g in gs)
                GoalCard(store: store, goal: g, onOpenList: onOpenList),
            ],
            if (achieved.isNotEmpty) ...[
              const SideHead('Achieved'),
              for (final g in achieved)
                GoalCard(store: store, goal: g, onOpenList: onOpenList),
            ],
            _Starters(
              store: store,
              more: goals.isNotEmpty,
              taken: [for (final g in goals) g['title'] as String],
            ),
          ],
        );
      },
    );
  }
}

class _HowItWorks extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    Widget step(int n, String b, String rest) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Fill.lime,
              border: Border.all(color: Fill.black, width: 2),
            ),
            child: Text('$n', style: label(color: Fill.black)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$b ',
                    style: label(size: 15.5, color: t.ink),
                  ),
                  TextSpan(
                    text: rest,
                    style: body(size: 15.5, color: t.ink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      children: [
        step(
          1,
          'Pick one thing.',
          "Say why it matters, and what you'll do when it gets hard.",
        ),
        step(
          2,
          'Log tiny wins.',
          'A tap a day. A quiet week never resets anything.',
        ),
        step(
          3,
          'Treat yourself.',
          'Every finished task earns XP; spend it on rewards you choose.',
        ),
      ],
    );
  }
}

class _Starters extends StatelessWidget {
  const _Starters({
    required this.store,
    required this.more,
    required this.taken,
  });
  final Store store;
  final bool more;
  final List<String> taken;
  @override
  Widget build(BuildContext context) {
    final left = starters.where((s) => !taken.contains(s.$1['title'])).toList();
    if (left.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        more
            ? const SideHead('More ideas')
            : Padding(
                padding: const EdgeInsets.only(top: 22, bottom: 12),
                child: Text(
                  'START WITH ONE.',
                  style: display(36, color: Tone.of(context).ink),
                ),
              ),
        for (final (i, (g, note, fill)) in left.indexed)
          StarterCard(
            title: g['title'] as String,
            note: note,
            fill: fill,
            tilt: more
                ? 0
                : (i.isEven
                      ? -1
                      : 1), // once you have goals, the page holds still
            onTap: () => openGoalDialog(context, store, preset: g),
          ),
      ],
    );
  }
}

// A starting point as a tilted sticker with "+ MAKE IT MINE" (goals and rewards).
class StarterCard extends StatelessWidget {
  const StarterCard({
    super.key,
    required this.title,
    required this.note,
    required this.fill,
    required this.onTap,
    this.tilt = 0,
  });
  final String title, note;
  final Color fill;
  final VoidCallback onTap;
  final int tilt;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Transform.rotate(
      angle: tilt * .012,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Sticker(
            fill: fill,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: body(
                    size: 19,
                    weight: FontWeight.w800,
                    color: Fill.black,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  note,
                  style: body(
                    size: 15,
                    weight: FontWeight.w600,
                    color: Fill.black.withValues(alpha: .7),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  color: Fill.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        color: Fill.cream,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'MAKE IT MINE',
                        style: label(
                          size: 13,
                          color: Fill.cream,
                        ).copyWith(letterSpacing: .5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ── A goal's card ──
class GoalCard extends StatelessWidget {
  const GoalCard({
    super.key,
    required this.store,
    required this.goal,
    required this.onOpenList,
  });
  final Store store;
  final Item goal;
  final ValueChanged<String> onOpenList;

  Future<void> set(Item? Function(Item) f) => store.changeGoals(
    (xs) => [
      for (final x in xs)
        if (x['t'] == 'goal' && x['id'] == goal['id']) ...[?f(x)] else x,
    ],
  );

  Future<void> remove(BuildContext context) async {
    bool mine(Task t) => t['goal'] == goal['id'];
    final withTasks = store.lists
        .where((l) => flatten(l.tasks).any(mine))
        .toList();
    final n = [for (final l in withTasks) ...flatten(l.tasks).where(mine)]
        .length;
    var drop = false;
    if (n > 0) {
      final r = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            'DELETE “${(goal['title'] as String).toUpperCase()}”?',
            style: display(26, color: Tone.of(ctx).ink),
          ),
          content: Text(
            'Also delete its ${n == 1 ? 'task' : '$n tasks'}?',
            style: body(color: Tone.of(ctx).ink),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: label(color: Tone.of(ctx).ink)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: Text(
                'Keep ${n == 1 ? 'it' : 'them'}',
                style: label(color: Tone.of(ctx).ink),
              ),
            ),
            StickerButton(
              label: 'Delete ${n == 1 ? 'it' : 'them'} too',
              fill: Fill.hot,
              onTap: () => Navigator.pop(ctx, 'drop'),
            ),
          ],
        ),
      );
      if (r == null) return;
      drop = r == 'drop';
    } else if (!await ask(
      context,
      title: 'Delete this goal?',
      text: '“${goal['title']}” and its log go. XP already earned stays.',
      yes: 'Delete',
    )) {
      return;
    }
    for (final l in withTasks) {
      if (drop) await store.toBin(l.tasks.where(mine).toList(), l);
      await store.setTasks(
        l.id,
        (ts) => [
          for (final t in ts)
            if (!(drop && mine(t)))
              {
                ...(mine(t) ? ({...t}..remove('goal')) : t),
                'sub': [
                  for (final u in subOf(t))
                    if (!mine(u)) u else if (!drop) ({...u}..remove('goal')),
                ],
              },
        ],
      );
    }
    await set((_) => null);
  }

  Future<void> achieve(BuildContext context) async {
    final r = await askText(
      context,
      title: 'You did it!',
      hint: 'What helped most? (optional)',
      yes: 'Done',
      max: 2000,
      lines: 3,
    );
    if (r == null) return;
    await set(
      (g) => {
        ...g,
        'done': DateTime.now().millisecondsSinceEpoch,
        if (r.trim().isNotEmpty) 'reflection': r.trim(),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = goalProgress(goal, store.allTasks, store.items);
    final done = goal['done'] != null;
    final next = p.next;
    final nextList = next == null
        ? null
        : store.lists
              .where((l) => flatten(l.tasks).any((t) => t['id'] == next['id']))
              .firstOrNull;
    final plan = goal['plan'] as String?;
    final obstacle = goal['obstacle'] as String?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GestureDetector(
        onTap: () => openGoalDialog(context, store, initial: goal),
        child: Opacity(
          opacity: done ? .75 : 1,
          child: Sticker(
            fill: goalFill(goal['id'] as String),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Icon(
                        LucideIcons.target,
                        size: 18,
                        color: Fill.black,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        goal['title'] as String,
                        style: body(
                          size: 19,
                          weight: FontWeight.w800,
                          color: Fill.black,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tag(kindLabel(goal)),
                  ],
                ),
                if (goal['why'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      goal['why'] as String,
                      style: body(size: 15, color: Fill.black),
                    ),
                  ),
                if (goal['become'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Becoming: ${goal['become']}',
                      style: body(
                        size: 14.5,
                        weight: FontWeight.w600,
                        color: Fill.black.withValues(alpha: .7),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Meter(goal: goal, p: p),
                if (!done) LogBox(store: store, goal: goal, p: p),
                LogHistory(store: store, goal: goal, p: p),
                if (next != null && !done)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Fill.black,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: nextList == null
                        ? null
                        : () => onOpenList(nextList.id),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Next: ',
                            style: body(size: 15, color: Fill.black),
                          ),
                          TextSpan(
                            text: next['title'] as String,
                            style: label(size: 15, color: Fill.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (goal['kind'] == 'habit' &&
                    next == null &&
                    !done &&
                    store.lists.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Fill.black,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () {
                      final l =
                          store.lists
                              .where((l) => l.id == goal['list'])
                              .firstOrNull ??
                          store.lists.first;
                      store.setTasks(
                        l.id,
                        (ts) => [
                          ...ts,
                          goalTask(goal, goal['title'] as String, true),
                        ],
                      );
                      onOpenList(l.id);
                    },
                    child: Text(
                      'Make it a repeating task',
                      style: label(
                        size: 15,
                        color: Fill.black,
                      ).copyWith(decoration: TextDecoration.underline),
                    ),
                  ),
                if (p.total == 0 && !done && goal['kind'] == 'outcome')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      "Link tasks to this goal from a task's panel (Goal field).",
                      style: body(
                        size: 14,
                        color: Fill.black.withValues(alpha: .7),
                      ),
                    ),
                  ),
                if (plan != null)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Fill.cream,
                      border: Border.all(color: Fill.black, width: 2),
                    ),
                    child: Text(
                      '${obstacle != null ? 'If ${obstacle.replaceFirst(RegExp(r'^if\s+', caseSensitive: false), '')} → ' : ''}$plan',
                      style: body(
                        size: 14.5,
                        weight: FontWeight.w600,
                        color: Fill.black,
                      ),
                    ),
                  ),
                if (done && goal['reflection'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'What helped: ${goal['reflection']}',
                      style: body(size: 15, color: Fill.black),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (goal['kind'] == 'outcome' && !done)
                      _SmallBtn(
                        icon: Icons.check_rounded,
                        text: 'Achieved',
                        fill: Fill.lime,
                        onTap: () => achieve(context),
                      ),
                    if (done)
                      _SmallBtn(
                        text: 'Not yet',
                        onTap: () => set((g) => {...g}..remove('done')),
                      ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Delete goal',
                      icon: const Icon(
                        LucideIcons.trash2,
                        color: Fill.black,
                        size: 20,
                      ),
                      onPressed: () => remove(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallBtn extends StatelessWidget {
  const _SmallBtn({
    required this.text,
    required this.onTap,
    this.icon,
    this.fill = Fill.cream,
  });
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color fill;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .5 : 1,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: Fill.black, width: 2.5),
          boxShadow: const [BoxShadow(color: Fill.black, offset: Offset(3, 3))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: Fill.black),
              const SizedBox(width: 6),
            ],
            Text(text, style: label(color: Fill.black)),
          ],
        ),
      ),
    ),
  );
}

// A bar on a sticker: black keyline, lime fill.
class StickBar extends StatelessWidget {
  const StickBar(this.value, {super.key});
  final double value;
  @override
  Widget build(BuildContext context) => Container(
    height: 12,
    width: double
        .infinity, // the whole card's width, even when nothing's logged yet
    decoration: BoxDecoration(
      color: Fill.cream,
      border: Border.all(color: Fill.black, width: 2),
    ),
    child: FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: value.clamp(0, 1),
      child: Container(color: Fill.black),
    ),
  );
}

// How a goal is going, the way its kind measures it.
class Meter extends StatelessWidget {
  const Meter({
    super.key,
    required this.goal,
    required this.p,
    this.compact = false,
  });
  final Item goal;
  final Progress p;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final b = label(size: 15, color: Fill.black);
    final small = body(
      size: 13.5,
      weight: FontWeight.w600,
      color: Fill.black.withValues(alpha: .7),
    );
    final unit = goal['unit'] != null ? ' ${goal['unit']}' : '';
    final left = goal['by'] != null ? daysLeft(goal['by'] as String) : null;
    final target = goal['target'] as num?;
    final perWeek = (goal['perWeek'] as int?) ?? 1;
    Widget col(List<Widget> c) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final w in c)
          Padding(padding: const EdgeInsets.only(bottom: 5), child: w),
      ],
    );
    switch (goal['kind']) {
      case 'target':
        final start = goal['start'] as num?;
        return col([
          StickBar(p.towards),
          Text(
            '${p.current == null ? 'Log where you are' : '${fmtNum(p.current!)}$unit now'}${target != null ? ' · goal ${fmtNum(target)}$unit' : ''}',
            style: b,
          ),
          if (start != null && target != null && p.current != null)
            Text(
              p.towards >= 1
                  ? "You're there."
                  : '${fmtNum((target - p.current!).abs())}$unit to go, from ${fmtNum(start)}$unit',
              style: small,
            ),
          if (left != null && p.towards < 1)
            Text(
              left < 0
                  ? 'Past the date: still worth it'
                  : left == 0
                  ? 'Due today'
                  : '${left == 1 ? 'Due tomorrow' : '$left days left'}${target != null && p.current != null ? (left >= 14 ? ' · about ${fmtNum((target - p.current!).abs() / (left / 7))}$unit a week' : ' · about ${fmtNum((target - p.current!).abs() / left)}$unit a day') : ''}',
              style: small,
            ),
        ]);
      case 'daily':
        final passed = DateTime.now().weekday;
        return col([
          StickBar(
            target != null && target > 0 ? (p.today / target).toDouble() : 0,
          ),
          Text(
            '${fmtNum(p.today)} of ${fmtNum(target ?? 0)}$unit today',
            style: b,
          ),
          Text(
            'Hit on ${p.daysHit} of $passed day${passed == 1 ? '' : 's'} this week',
            style: small,
          ),
        ]);
      case 'outcome':
        return col([
          StickBar(p.total == 0 ? 0 : p.done / p.total),
          Text('${p.done} of ${p.total} milestones', style: b),
          if (goal['done'] == null && left != null)
            Text(
              left > 1
                  ? '$left days left'
                  : left == 1
                  ? 'Due tomorrow'
                  : left == 0
                  ? 'Due today'
                  : 'Past the date: still worth it',
              style: small,
            ),
        ]);
      default: // habit: the last 8 weeks as bars, this one outlined
        if (compact) {
          return col([
            StickBar(p.thisWeek / perWeek),
            Text('${p.thisWeek} of $perWeek this week', style: b),
          ]);
        }
        return col([
          SizedBox(
            height: 44,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, w) in p.weeks.indexed)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 44,
                      alignment: Alignment.bottomCenter,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Fill.black,
                          width: i == p.weeks.length - 1 ? 2.5 : 1.5,
                        ),
                      ),
                      child: FractionallySizedBox(
                        heightFactor: (w.n / perWeek).clamp(0, 1).toDouble(),
                        child: Container(color: Fill.black),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Text('${p.thisWeek} of $perWeek this week', style: b),
          if (p.thisWeek == 0)
            Text('Fresh week. One small one counts.', style: small),
        ]);
    }
  }
}

// Logging toward a goal right where it shows: a number (target), an amount (daily) or a check-in (habit).
class LogBox extends StatefulWidget {
  const LogBox({
    super.key,
    required this.store,
    required this.goal,
    required this.p,
  });
  final Store store;
  final Item goal;
  final Progress p;
  @override
  State<LogBox> createState() => _LogBoxState();
}

class _LogBoxState extends State<LogBox> {
  final v = TextEditingController();
  @override
  void dispose() {
    v.dispose();
    super.dispose();
  }

  void log(num value) => widget.store.changeGoals(
    (xs) => logGoal(
      xs,
      widget.goal,
      value,
      DateTime.now().millisecondsSinceEpoch,
      widget.store.me,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final g = widget.goal;
    if (g['kind'] == 'outcome') return const SizedBox();
    if (g['kind'] == 'habit') {
      final today = todayISO();
      final done = widget.p.logs.any(
        (l) =>
            todayISO(
              DateTime.fromMillisecondsSinceEpoch((l['at'] as num).toInt()),
            ) ==
            today,
      );
      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: _SmallBtn(
          icon: Icons.check_rounded,
          text: done ? 'Done today' : 'Did it today',
          fill: done ? Fill.cream : Fill.lime,
          onTap: done ? null : () => log(1),
        ),
      );
    }
    final unit =
        (g['unit'] as String?) ?? (g['kind'] == 'target' ? 'number' : 'amount');
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: v,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              style: body(color: Fill.black),
              decoration: InputDecoration(
                isDense: true,
                hintText: g['kind'] == 'target' ? "Today's $unit" : '+ $unit',
                hintStyle: body(color: Fill.black.withValues(alpha: .5)),
                fillColor: Fill.cream,
                enabledBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: Fill.black, width: 2),
                ),
                focusedBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: Fill.black, width: 2.5),
                ),
              ),
              onSubmitted: (_) => submit(),
            ),
          ),
          const SizedBox(width: 8),
          _SmallBtn(
            text: g['kind'] == 'target' ? 'Log' : 'Add',
            fill: Fill.lime,
            onTap: submit,
          ),
        ],
      ),
    );
  }

  void submit() {
    final n = num.tryParse(v.text.trim().replaceAll(',', '.'));
    if (n == null) return;
    log(n);
    v.clear();
    FocusScope.of(context).unfocus();
  }
}

// Everything logged, newest first, folded away until asked for; × removes a mistaken entry (its XP stays).
class LogHistory extends StatelessWidget {
  const LogHistory({
    super.key,
    required this.store,
    required this.goal,
    required this.p,
  });
  final Store store;
  final Item goal;
  final Progress p;
  @override
  Widget build(BuildContext context) {
    if (goal['kind'] == 'outcome' || p.logs.isEmpty) return const SizedBox();
    final unit = goal['unit'] != null ? ' ${goal['unit']}' : '';
    String what(num v) => goal['kind'] == 'habit'
        ? 'Checked in'
        : goal['kind'] == 'daily'
        ? '+${fmtNum(v)}$unit'
        : '${fmtNum(v)}$unit';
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
    String when(num at) {
      final d = DateTime.fromMillisecondsSinceEpoch(at.toInt());
      return '${d.day} ${mo[d.month - 1]}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }

    final logs = p.logs.reversed.take(30).toList();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        dense: true,
        iconColor: Fill.black,
        collapsedIconColor: Fill.black,
        title: Text(
          'History (${p.logs.length})',
          style: label(size: 14, color: Fill.black),
        ),
        children: [
          for (final l in logs)
            Row(
              children: [
                Expanded(
                  child: Text(
                    when(l['at'] as num),
                    style: body(size: 13.5, color: Fill.black),
                  ),
                ),
                Text(
                  what(l['value'] as num),
                  style: label(size: 13.5, color: Fill.black),
                ),
                IconButton(
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: Fill.black,
                  ),
                  onPressed: () => store.changeGoals(
                    (xs) => xs.where((x) => x['id'] != l['id']).toList(),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ── A list's goals, at the top of the list: a small sticker each, with how it's going and a quick log ──
class ListGoals extends StatelessWidget {
  const ListGoals({super.key, required this.store, required this.list});
  final Store store;
  final TodoList list;

  // One tap logs the usual step: a check-in for a habit, one unit for a daily amount. Undo is offered.
  void quickLog(BuildContext context, Item g) {
    final before = store.items;
    store.changeGoals(
      (xs) =>
          logGoal(xs, g, 1, DateTime.now().millisecondsSinceEpoch, store.me),
    );
    HapticFeedback.lightImpact();
    undoBar(
      context,
      g['kind'] == 'habit'
          ? 'Checked in: ${g['title']}.'
          : 'Logged 1${g['unit'] != null ? ' ${g['unit']}' : ''} for ${g['title']}.',
      () => store.changeGoals((_) => before),
      binned: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mine = store.goals
        .where((g) => g['list'] == list.id && g['done'] == null)
        .toList();
    if (mine.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in mine)
          () {
            final p = goalProgress(g, store.allTasks, store.items);
            final today = todayISO();
            final checked =
                g['kind'] == 'habit' &&
                p.logs.any(
                  (l) =>
                      todayISO(
                        DateTime.fromMillisecondsSinceEpoch(
                          (l['at'] as num).toInt(),
                        ),
                      ) ==
                      today,
                );
            final status = switch (g['kind']) {
              'daily' =>
                '${fmtNum(p.today)}/${fmtNum((g['target'] as num?) ?? 0)} today',
              'habit' => '${p.thisWeek} of ${g['perWeek'] ?? 1} this week',
              'target' =>
                p.current == null
                    ? 'Log it'
                    : '${fmtNum(p.current!)}${g['unit'] != null ? ' ${g['unit']}' : ''}',
              _ => '${p.done} of ${p.total}',
            };
            final canLog = g['kind'] == 'daily' || g['kind'] == 'habit';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10, right: 8),
              child: Semantics(
                button: true,
                label: '${g['title']}, $status',
                child: InkWell(
                  onTap: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    builder: (ctx) => ListenableBuilder(
                      listenable: store,
                      builder: (ctx, _) {
                        final now = store.goals
                            .where((x) => x['id'] == g['id'])
                            .firstOrNull;
                        return SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            0,
                            16,
                            16 + bottomInset(ctx),
                          ),
                          child: now == null
                              ? const SizedBox(height: 80)
                              : GoalCard(
                                  store: store,
                                  goal: now,
                                  onOpenList: (_) => Navigator.pop(ctx),
                                ),
                        );
                      },
                    ),
                  ),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    margin: const EdgeInsets.only(right: 3, bottom: 3),
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      color: goalFill(g['id'] as String),
                      border: Border.all(color: Fill.black, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: Tone.of(context).shadow,
                          offset: const Offset(3, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.target,
                          size: 16,
                          color: Fill.black,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            g['title'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: label(size: 15, color: Fill.black),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          status,
                          style: body(
                            size: 13.5,
                            weight: FontWeight.w700,
                            color: Fill.black.withValues(alpha: .75),
                          ),
                        ),
                        if (canLog)
                          Semantics(
                            button: true,
                            label: g['kind'] == 'habit'
                                ? 'Check in'
                                : 'Log one',
                            excludeSemantics: true,
                            child: InkWell(
                              onTap: checked
                                  ? null
                                  : () => quickLog(context, g),
                              child: Container(
                                width: 48,
                                height: 48,
                                margin: const EdgeInsets.only(
                                  left: 6,
                                  right: 2,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: checked ? Fill.cream : Fill.lime,
                                  border: Border.all(
                                    color: Fill.black,
                                    width: 2,
                                  ),
                                ),
                                child: g['kind'] == 'habit'
                                    ? const Icon(
                                        Icons.check_rounded,
                                        color: Fill.black,
                                      )
                                    : Text(
                                        '+1',
                                        style: label(
                                          size: 15,
                                          color: Fill.black,
                                        ),
                                      ),
                              ),
                            ),
                          )
                        else
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12),
                            child: Icon(
                              Icons.chevron_right_rounded,
                              color: Fill.black,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }
}

// ── A new goal in four short steps (only the first is needed): the wish, why, the obstacle and plan, first steps ──
class GoalDialog extends StatefulWidget {
  const GoalDialog({
    super.key,
    required this.store,
    this.initial,
    this.preset,
    this.list,
  });
  final Store store;
  final Item? initial;
  final Map<String, dynamic>? preset;
  final String? list;
  @override
  State<GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<GoalDialog> {
  int step = 0;
  late final Item g = {
    ...(widget.initial ??
        {
          't': 'goal',
          'id': uid(16),
          'title': '',
          'kind': 'target',
          'created': DateTime.now().millisecondsSinceEpoch,
          if (widget.list != null) 'list': widget.list,
          ...?widget.preset,
        }),
  };
  final steps = List.generate(3, (_) => TextEditingController());
  late final ctl = <String, TextEditingController>{
    for (final k in [
      'title',
      'unit',
      'start',
      'target',
      'why',
      'become',
      'obstacle',
      'plan',
    ])
      k: TextEditingController(
        text: g[k] == null ? '' : (g[k] is num ? fmtNum(g[k]) : '${g[k]}'),
      ),
  };
  bool get editing => widget.initial != null;
  String? listId;

  @override
  void initState() {
    super.initState();
    listId = (g['list'] as String?) ?? widget.store.lists.firstOrNull?.id;
  }

  @override
  void dispose() {
    for (final c in [...steps, ...ctl.values]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get ready =>
      ctl['title']!.text.trim().isNotEmpty &&
      ((g['kind'] != 'target' && g['kind'] != 'daily') ||
          num.tryParse(ctl['target']!.text.replaceAll(',', '.')) != null);

  void save() {
    num? n(String k) => num.tryParse(ctl[k]!.text.trim().replaceAll(',', '.'));
    String? s(String k) =>
        ctl[k]!.text.trim().isEmpty ? null : ctl[k]!.text.trim();
    final kind = g['kind'];
    final out = <String, dynamic>{
      ...g,
      'title': ctl['title']!.text.trim(),
      'why': s('why'),
      'become': s('become'),
      'obstacle': s('obstacle'),
      'plan': s('plan'),
      // Only the fields this kind uses.
      'by': kind == 'outcome' || kind == 'target' ? g['by'] : null,
      'perWeek': kind == 'habit' ? ((g['perWeek'] as int?) ?? 3) : null,
      'unit': kind == 'target' || kind == 'daily' ? s('unit') : null,
      'start': kind == 'target' ? n('start') : null,
      'target': kind == 'target' || kind == 'daily' ? n('target') : null,
    }..removeWhere((_, v) => v == null);
    saveGoal(widget.store, out, [
      for (final c in steps)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ], listId);
    Navigator.pop(context);
  }

  Widget field(
    String name,
    String key, {
    String hint = '',
    int max = 120,
    bool number = false,
    int lines = 1,
    bool auto = false,
  }) {
    final t = Tone.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: label(color: t.ink)),
          const SizedBox(height: 6),
          TextField(
            controller: ctl[key],
            autofocus: auto,
            maxLength: max,
            minLines: lines,
            maxLines: lines == 1 ? 1 : 6,
            keyboardType: number
                ? const TextInputType.numberWithOptions(decimal: true)
                : null,
            textCapitalization: number
                ? TextCapitalization.none
                : TextCapitalization.sentences,
            style: body(color: t.ink),
            decoration: InputDecoration(hintText: hint, counterText: ''),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  Future<void> pickBy() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate:
          DateTime.tryParse((g['by'] as String?) ?? '') ??
          now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: DateTime(now.year + 10),
    );
    if (d != null) setState(() => g['by'] = todayISO(d));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    const titles = [
      'What do you want?',
      'Why does it matter?',
      'What could get in the way?',
      'First steps',
    ];
    final lists = widget.store.lists;
    final kind = g['kind'];
    Widget byWhen() => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('By when (optional)', style: label(color: t.ink)),
          const SizedBox(height: 6),
          Row(
            children: [
              Pick(
                g['by'] == null ? 'Pick a day' : shortDay(g['by'] as String),
                fill: Fill.butter,
                on: g['by'] != null,
                icon: Icons.event_rounded,
                onTap: pickBy,
              ),
              if (g['by'] != null)
                TextButton(
                  onPressed: () => setState(() => g.remove('by')),
                  child: Text('Clear', style: label(color: t.ink2)),
                ),
            ],
          ),
        ],
      ),
    );
    // Back steps back through the four steps; leaving with something typed asks first.
    final dirty = ctl.values.any((c) => c.text.trim().isNotEmpty) && !editing;
    return PopScope(
      canPop: step == 0 && !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (step > 0) return setState(() => step--);
        final nav = Navigator.of(context);
        if (await ask(
          context,
          title: 'Discard this goal?',
          text: "What you've typed here goes.",
          yes: 'Discard',
          no: 'Keep editing',
        )) {
          nav.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: () => Navigator.maybePop(context),
          ),
          // Four bars, lime up to this step.
          title: Semantics(
            label:
                '${editing ? 'Edit goal. ' : ''}Step ${step + 1} of 4${step > 0 ? ', optional' : ''}',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 36,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: i <= step ? Fill.lime : null,
                        border: Border.all(color: t.ink, width: 2),
                      ),
                    ),
                  const SizedBox(width: 6),
                  Text(
                    step > 0 ? 'Optional' : '',
                    style: label(size: 13, color: t.ink2),
                  ),
                ],
              ),
            ),
          ),
        ),
        // The actions ride above the keyboard and the gesture bar, never scrolled away.
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: t.ground,
              border: Border(top: BorderSide(color: t.hair, width: 2)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    if (step > 0)
                      TextButton(
                        onPressed: () => setState(() => step--),
                        child: Text('Back', style: label(color: t.ink)),
                      ),
                    const Spacer(),
                    if (!editing && step < 3)
                      TextButton(
                        onPressed: ready ? save : null,
                        child: Text(
                          'Save now',
                          style: label(color: ready ? t.ink : t.ink2),
                        ),
                      ),
                    const SizedBox(width: 8),
                    StickerButton(
                      label: editing || step == 3 ? 'Save goal' : 'Next',
                      fill: Fill.lime,
                      onTap: !ready
                          ? null
                          : () {
                              if (editing || step == 3) {
                                save();
                              } else {
                                setState(() => step++);
                              }
                            },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(titles[step].toUpperCase(), style: display(40, color: t.ink)),
            const SizedBox(height: 18),
            if (step == 0) ...[
              field(
                'The goal',
                'title',
                hint: 'Run a 5K, ship the app, read 12 books…',
                auto: !editing,
              ),
              for (final (k, name, hint) in [
                ('target', 'Reach a number', 'Weigh 68 kg, save ₹50,000'),
                ('habit', 'Show up', 'Gym 5× a week, read most days'),
                (
                  'daily',
                  'A daily amount',
                  '140 g protein, 8 glasses of water',
                ),
                (
                  'outcome',
                  'Get somewhere',
                  'Ship the app: milestones by a date',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GestureDetector(
                    onTap: () => setState(() => g['kind'] = k),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: kind == k ? Fill.lime : t.ground,
                        border: Border.all(
                          color: kind == k ? Fill.black : t.hair,
                          width: 2.5,
                        ),
                        boxShadow: kind == k
                            ? [
                                BoxShadow(
                                  color: t.shadow,
                                  offset: const Offset(4, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: label(
                              size: 16,
                              color: kind == k ? Fill.black : t.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hint,
                            style: body(
                              size: 14,
                              color: kind == k
                                  ? Fill.black.withValues(alpha: .7)
                                  : t.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (kind == 'target') ...[
                Row(
                  children: [
                    Expanded(child: field('Unit', 'unit', hint: 'kg', max: 20)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: field(
                        'Where you are',
                        'start',
                        hint: '74',
                        number: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: field(
                        'The goal',
                        'target',
                        hint: '68',
                        number: true,
                      ),
                    ),
                  ],
                ),
                byWhen(),
              ] else if (kind == 'daily')
                Row(
                  children: [
                    Expanded(
                      child: field(
                        'A day',
                        'target',
                        hint: '140',
                        number: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: field('Unit', 'unit', hint: 'g', max: 20)),
                  ],
                )
              else if (kind == 'outcome')
                byWhen()
              else ...[
                Text('How often', style: label(color: t.ink)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var n = 1; n <= 7; n++)
                      Pick(
                        n == 7 ? 'Every day' : '$n× a week',
                        fill: Fill.lime,
                        on: ((g['perWeek'] as int?) ?? 3) == n,
                        onTap: () => setState(() => g['perWeek'] = n),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (lists.isNotEmpty) ...[
                Text('Part of which list', style: label(color: t.ink)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Pick(
                      'No list',
                      fill: Fill.cream,
                      on: g['list'] == null,
                      onTap: () => setState(() => g.remove('list')),
                    ),
                    for (final l in lists)
                      Pick(
                        l.name,
                        fill: listColor(l.id),
                        on: g['list'] == l.id,
                        icon: listIcon(l.id, l.name, l.icon),
                        onTap: () => setState(() {
                          g['list'] = l.id;
                          listId = l.id;
                        }),
                      ),
                  ],
                ),
              ],
            ],
            if (step == 1) ...[
              field(
                'Why it matters to you',
                'why',
                hint: 'So I have energy for my kids…',
                max: 1000,
                lines: 3,
                auto: true,
              ),
              field(
                'Who you want to become',
                'become',
                hint: 'Someone who finishes what they start',
                max: 300,
              ),
            ],
            if (step == 2) ...[
              field(
                'What could get in the way',
                'obstacle',
                hint: "I'm too tired after work",
                max: 500,
                auto: true,
              ),
              field(
                "Then I'll…",
                'plan',
                hint: 'do the 10-minute version',
                max: 500,
              ),
              Text(
                "Deciding now what you'll do then makes it far more likely you will.",
                style: body(size: 14.5, color: t.ink2),
              ),
            ],
            if (step == 3) ...[
              Text(
                kind == 'habit'
                    ? 'This becomes a task that repeats ${habitRule((g['perWeek'] as int?) ?? 3)}; change how often in its panel. Keep it small enough to do on a bad day.'
                    : 'Make the first one tiny: something you could do in 5 minutes.',
                style: body(size: 15, color: t.ink2),
              ),
              const SizedBox(height: 12),
              for (final (i, c)
                  in (kind == 'habit' ? steps.take(1) : steps).indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: c,
                    autofocus: i == 0,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    style: body(color: t.ink),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: kind == 'habit'
                          ? (ctl['title']!.text.isEmpty
                                ? 'Go to the gym'
                                : ctl['title']!.text)
                          : 'Step ${i + 1}',
                    ),
                  ),
                ),
              if (lists.isNotEmpty)
                Text(
                  'They go to ${lists.where((l) => l.id == listId).firstOrNull?.name ?? lists.first.name}.',
                  style: body(size: 14, color: t.ink2),
                ),
            ],
            if (editing) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < 4; i++)
                    if (i != step)
                      TextButton(
                        onPressed: () => setState(() => step = i),
                        child: Text(
                          titles[i],
                          style: label(size: 13.5, color: t.ink2),
                        ),
                      ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
