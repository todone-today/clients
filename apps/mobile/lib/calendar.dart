// The calendar, the way phone calendars work (and not the web's drag-onto-a-grid): a week strip, or the month,
// with dots on the busy days. Tap a day and its tasks are listed under it; tick, open or move them from there. Tasks
// with no day wait in "To plan": one tap puts one on the chosen day. Finished tasks show only with the eye on
// (web Open / All, remembered here). Swipe the strip sideways for the next or last week (or month).
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'goals.dart' show shortDay;
import 'icons.dart';
import 'store.dart';
import 'task_panel.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _wdFull = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store});
  final Store store;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  Store get store => widget.store;
  String at = todayISO(); // the chosen day
  bool month = false; // the whole month, or one week
  String? only; // one list, or all
  bool showDone = false;
  bool allToPlan = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() {
          showDone = p.getBool('calendarAll') ?? false;
          month = p.getBool('calendarMonth') ?? false;
        });
      }
    });
  }

  void remember(String k, bool v) =>
      SharedPreferences.getInstance().then((p) => p.setBool(k, v));

  // Next or last week (or month); the chosen day moves with it.
  void shift(int n) => setState(() {
    final d = dayOf(at);
    at = month
        ? todayISO(DateTime(d.year, d.month + n, 1))
        : plusDays(at, 7 * n);
  });

  Future<void> pickList() async {
    final t = Tone.of(context);
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: Icon(LucideIcons.layers, color: t.ink),
              title: Text('All lists', style: label(size: 16, color: t.ink)),
              trailing: only == null
                  ? Icon(Icons.check_rounded, color: t.ink)
                  : null,
              onTap: () => Navigator.pop(ctx, ''),
            ),
            for (final l in store.lists)
              ListTile(
                leading: Icon(
                  listIcon(l.id, l.name, l.icon),
                  color: listColor(l.id),
                ),
                title: Text(
                  l.name.toUpperCase(),
                  style: label(size: 16, color: t.ink),
                ),
                trailing: only == l.id
                    ? Icon(Icons.check_rounded, color: t.ink)
                    : null,
                onTap: () => Navigator.pop(ctx, l.id),
              ),
          ],
        ),
      ),
    );
    if (v != null) setState(() => only = v.isEmpty ? null : v);
  }

  // Puts a "To plan" task on the chosen day, with Undo.
  void planHere(TodoList l, Task t) {
    final id = t['id'] as String;
    store.editTask(l.id, id, (x) => {...x, 'due': at});
    undoBar(
      context,
      'Planned for ${_wd[weekdayOf(at)]} ${dayOf(at).day}.',
      () => store.editTask(l.id, id, (x) => {...x}..remove('due')),
      binned: false,
    );
  }

  // Planning a task: the usual days in one tap, any day from the picker; Undo puts it back.
  Future<void> plan(String listId, Task t) async {
    final today = todayISO();
    final sat = plusDays(today, (5 - weekdayOf(today) + 7) % 7);
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final tone = Tone.of(ctx);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'PLAN “${(t['title'] as String).toUpperCase()}”',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: display(26, color: tone.ink),
                ),
              ),
              for (final (day, name) in [
                (today, 'Today'),
                (plusDays(today, 1), 'Tomorrow'),
                (sat, 'This weekend'),
                (plusDays(weekStart(today), 7), 'Next week'),
              ])
                ListTile(
                  minVerticalPadding: 12,
                  title: Text(name, style: label(size: 16, color: tone.ink)),
                  trailing: Text(
                    shortDay(day),
                    style: body(size: 14, color: tone.ink2),
                  ),
                  onTap: () => Navigator.pop(ctx, day),
                ),
              ListTile(
                minVerticalPadding: 12,
                leading: Icon(Icons.event_rounded, color: tone.ink),
                title: Text(
                  'Pick a date…',
                  style: label(size: 16, color: tone.ink),
                ),
                onTap: () => Navigator.pop(ctx, 'pick'),
              ),
            ],
          ),
        );
      },
    );
    if (pick == null || !mounted) return;
    String? day = pick;
    if (pick == 'pick') day = await _pickDate(t);
    if (day == null || !mounted) return;
    final before = t['due'];
    store.editTask(listId, t['id'] as String, (x) => {...x, 'due': day});
    undoBar(
      context,
      'Planned for ${_wd[weekdayOf(day)]} ${dayOf(day).day}.',
      () => store.editTask(
        listId,
        t['id'] as String,
        (x) => before == null ? ({...x}..remove('due')) : {...x, 'due': before},
      ),
      binned: false,
    );
  }

  Future<String?> _pickDate(Task t) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      helpText: 'Plan “${t['title']}”',
      initialDate: DateTime.tryParse((t['due'] as String?) ?? '') ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    return d == null ? null : todayISO(d);
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final today = todayISO();
        final lists = store.lists
            .where((l) => only == null || l.id == only)
            .toList();
        // Every dated task by day, and the undated open ones.
        final dated = <String, List<(TodoList, Task)>>{};
        final tray = <(TodoList, Task)>[];
        for (final l in lists) {
          for (final t in flatten(l.tasks)) {
            final due = t['due'] as String?;
            if (due == null) {
              if (!isDone(t)) tray.add((l, t));
            } else if (showDone || !isDone(t)) {
              (dated[due] ??= []).add((l, t));
            }
          }
        }
        final d = dayOf(at);
        // The days on show: one week, or the month's weeks from Monday.
        final first = month
            ? weekStart(todayISO(DateTime(d.year, d.month, 1)))
            : weekStart(at);
        final last = month
            ? plusDays(weekStart(todayISO(DateTime(d.year, d.month + 1, 0))), 6)
            : plusDays(first, 6);
        final days = <String>[
          for (var x = first; x.compareTo(last) <= 0; x = plusDays(x, 1)) x,
        ];
        final late = at == today
            ? [
                for (final e in dated.entries)
                  if (e.key.compareTo(today) < 0)
                    ...e.value.where((x) => !isDone(x.$2)),
              ]
            : <(TodoList, Task)>[];
        final todays = [...?dated[at]]
          ..sort((a, b) => (isDone(a.$2) ? 1 : 0) - (isDone(b.$2) ? 1 : 0));

        Widget dayCell(String day) {
          final items = dated[day] ?? const [];
          final chosen = day == at;
          final outside = month && dayOf(day).month != d.month;
          final hasLate =
              day.compareTo(today) < 0 && items.any((x) => !isDone(x.$2));
          return Expanded(
            child: Semantics(
              button: true,
              selected: chosen,
              label:
                  '${_wdFull[weekdayOf(day)]} ${dayOf(day).day} ${_months[dayOf(day).month - 1]}, ${items.length} tasks',
              excludeSemantics: true,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => at = day),
                child: SizedBox(
                  height: 58,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: chosen ? Fill.lime : null,
                          shape: BoxShape.circle,
                          border: day == today && !chosen
                              ? Border.all(color: tone.ink, width: 2)
                              : chosen
                              ? Border.all(color: Fill.black, width: 2)
                              : null,
                        ),
                        child: Text(
                          '${dayOf(day).day}',
                          style: label(
                            size: 16,
                            color: chosen
                                ? Fill.black
                                : outside
                                ? tone.ink2.withValues(alpha: .5)
                                : tone.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Up to three dots in their lists' colours; red when something's late there.
                      SizedBox(
                        height: 6,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final (l, _) in items.take(3))
                              Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: hasLate ? Fill.hot : listColor(l.id),
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        Widget row(TodoList l, Task t, {bool tray = false}) {
          final done = isDone(t);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: listColor(l.id),
              child: InkWell(
                onTap: () => openTask(
                  context,
                  store,
                  l.id,
                  t['id'] as String,
                  fill: listColor(l.id),
                ),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 60),
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                  decoration: BoxDecoration(
                    border: Border.all(color: Fill.black, width: 2.5),
                  ),
                  child: Row(
                    children: [
                      if (!tray)
                        TickBox(
                          done: done,
                          size: 24,
                          onTap: () => store.toggle(l.id, t['id'] as String),
                        )
                      else
                        const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t['title'] as String? ?? '',
                              style: label(size: 15.5, color: Fill.black)
                                  .copyWith(
                                    decoration: done
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                            ),
                            Text(
                              [
                                l.name.toUpperCase(),
                                if (t['est'] is num)
                                  fmtMinutes(t['est'] as num),
                                if (late.any((x) => x.$2 == t))
                                  relDue(t['due'] as String, today),
                              ].join(' · '),
                              style: body(
                                size: 12.5,
                                weight: FontWeight.w600,
                                color: Fill.black.withValues(alpha: .65),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // On the tray: put it on the chosen day. On a day: move it to another.
                      Semantics(
                        button: true,
                        label: tray
                            ? 'Plan for ${_wd[weekdayOf(at)]} ${dayOf(at).day}'
                            : 'Move to another day',
                        excludeSemantics: true,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => tray ? planHere(l, t) : plan(l.id, t),
                          child: Container(
                            width: 44,
                            height: 44,
                            margin: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: tray ? Fill.lime : Fill.cream,
                              shape: BoxShape.circle,
                              border: Border.all(color: Fill.black, width: 2),
                            ),
                            child: Icon(
                              tray
                                  ? LucideIcons.calendarPlus
                                  : LucideIcons.calendarArrowUp,
                              size: 20,
                              color: Fill.black,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        Widget heading(
          IconData icon,
          String text, {
          Color? color,
          int? count,
        }) => Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color ?? tone.ink),
              const SizedBox(width: 8),
              Text(text, style: label(size: 16, color: color ?? tone.ink)),
              if (count != null) ...[
                const SizedBox(width: 8),
                Text('$count', style: label(size: 14, color: tone.ink2)),
              ],
            ],
          ),
        );

        final shownTray = allToPlan ? tray : tray.take(5).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          children: [
            // Month and year; last / next; back to today; the eye; the list; week or month.
            Row(
              children: [
                IconButton(
                  tooltip: month ? 'Last month' : 'Last week',
                  onPressed: () => shift(-1),
                  icon: Icon(LucideIcons.chevronLeft, color: tone.ink),
                ),
                Expanded(
                  child: Text(
                    '${_months[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}'
                        .toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: display(32, color: tone.ink),
                  ),
                ),
                IconButton(
                  tooltip: month ? 'Next month' : 'Next week',
                  onPressed: () => shift(1),
                  icon: Icon(LucideIcons.chevronRight, color: tone.ink),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (at != today)
                  Tile(
                    fill: Fill.butter,
                    label: 'Go to today',
                    onTap: () => setState(() => at = today),
                    child: const Icon(
                      LucideIcons.calendarCheck,
                      size: 20,
                      color: Fill.black,
                    ),
                  ),
                const Spacer(),
                Tile(
                  fill: showDone ? Fill.lime : tone.ground,
                  label: showDone
                      ? 'Hide finished tasks'
                      : 'Show finished tasks',
                  onTap: () {
                    setState(() => showDone = !showDone);
                    remember('calendarAll', showDone);
                  },
                  child: Icon(
                    showDone ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 20,
                    color: showDone ? Fill.black : tone.ink,
                  ),
                ),
                const SizedBox(width: 6),
                if (store.lists.length > 1) ...[
                  Tile(
                    fill: only == null ? tone.ground : listColor(only!),
                    label: only == null ? 'All lists' : 'One list',
                    onTap: pickList,
                    child: Icon(
                      LucideIcons.listFilter,
                      size: 20,
                      color: only == null ? tone.ink : Fill.black,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Tile(
                  fill: tone.ground,
                  label: month ? 'Show a week' : 'Show the month',
                  onTap: () {
                    setState(() => month = !month);
                    remember('calendarMonth', month);
                  },
                  child: Icon(
                    month ? LucideIcons.rows3 : LucideIcons.layoutGrid,
                    size: 20,
                    color: tone.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // The strip (or month): swipe sideways for the next or last.
            GestureDetector(
              onHorizontalDragEnd: (e) {
                final v = e.primaryVelocity ?? 0;
                if (v.abs() > 200) shift(v < 0 ? 1 : -1);
              },
              child: Container(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                decoration: BoxDecoration(
                  color: tone.raise,
                  border: Border.all(color: tone.hair, width: 2),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final w in _wd)
                          Expanded(
                            child: Center(
                              child: Text(
                                w[0],
                                style: label(size: 12.5, color: tone.ink2),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (var i = 0; i < days.length; i += 7)
                      Row(
                        children: [
                          for (final x in days.sublist(i, i + 7)) dayCell(x),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // The chosen day.
            heading(
              at == today ? LucideIcons.sun : LucideIcons.calendar,
              '${at == today ? 'Today · ' : ''}${_wdFull[weekdayOf(at)]} ${dayOf(at).day} ${_months[dayOf(at).month - 1]}',
            ),
            if (late.isNotEmpty) ...[
              heading(
                LucideIcons.alarmClock,
                'Late',
                color: Fill.hot,
                count: late.length,
              ),
              for (final (l, t) in late) row(l, t),
              const SizedBox(height: 6),
            ],
            if (todays.isEmpty && late.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 22),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: tone.hair, width: 2),
                ),
                child: Column(
                  children: [
                    Icon(LucideIcons.coffee, size: 28, color: tone.ink2),
                    const SizedBox(height: 6),
                    Text('Free', style: label(size: 15, color: tone.ink2)),
                  ],
                ),
              )
            else
              for (final (l, t) in todays) row(l, t),
            // Tasks with no day: one tap puts one on the chosen day.
            if (tray.isNotEmpty) ...[
              const SizedBox(height: 18),
              heading(LucideIcons.inbox, 'To plan', count: tray.length),
              for (final (l, t) in shownTray) row(l, t, tray: true),
              if (tray.length > shownTray.length)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => setState(() => allToPlan = true),
                  child: Text(
                    'Show all ${tray.length}',
                    style: label(color: tone.ink),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
