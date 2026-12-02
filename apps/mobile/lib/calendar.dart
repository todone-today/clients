// Every dated task by day (web CalendarView.tsx, as it reads on a phone: an agenda). Day, Week, Month and Year;
// all lists or one; tick tasks off, open them, and plan the "To plan" tray onto days. Dragging is a desktop thing:
// here you tap Plan, or hold a task to move it to another day.
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'goals.dart' show shortDay;
import 'store.dart';
import 'task_panel.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

enum CalView { day, week, month, year }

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

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.store});
  final Store store;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

const _viewIcon = {
  CalView.day: LucideIcons.calendarDays,
  CalView.week: LucideIcons.calendarRange,
  CalView.month: LucideIcons.calendar,
  CalView.year: LucideIcons.calendarFold,
};

class _CalendarPageState extends State<CalendarPage> {
  Store get store => widget.store;
  CalView view = CalView.week; // the week reads best on a phone
  bool showPast =
      false; // past days with only finished tasks, folded into one line
  String at = todayISO();
  String? only; // one list, or all
  // As on the web: Open keeps finished tasks off the days, All shows them; remembered on this phone.
  bool showDone = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => showDone = p.getBool('calendarAll') ?? false);
    });
  }

  void setShowDone(bool v) {
    setState(() => showDone = v);
    SharedPreferences.getInstance().then((p) => p.setBool('calendarAll', v));
  }

  (String, String) get range {
    final d = dayOf(at);
    return switch (view) {
      CalView.day => (at, at),
      CalView.week => (weekStart(at), plusDays(weekStart(at), 6)),
      CalView.month => (
        todayISO(DateTime(d.year, d.month, 1)),
        todayISO(DateTime(d.year, d.month + 1, 0)),
      ),
      CalView.year => ('${d.year}-01-01', '${d.year}-12-31'),
    };
  }

  void shift(int n) => setState(() {
    final d = dayOf(at);
    at = switch (view) {
      CalView.day => plusDays(at, n),
      CalView.week => plusDays(at, 7 * n),
      CalView.month => todayISO(DateTime(d.year, d.month + n, 1)),
      CalView.year => todayISO(DateTime(d.year + n, 1, 1)),
    };
  });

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
        final (from, to) = range;
        final dated = <String, List<(TodoList, Task)>>{};
        final tray = <(TodoList, Task)>[];
        for (final l in lists) {
          for (final t in flatten(l.tasks)) {
            final due = t['due'] as String?;
            if (due == null) {
              if (!isDone(t)) tray.add((l, t));
            } else if (due.compareTo(from) >= 0 && due.compareTo(to) <= 0) {
              (dated[due] ??= []).add((l, t));
            }
          }
        }
        for (final v in dated.values) {
          v.sort((a, b) {
            final d = (isDone(a.$2) ? 1 : 0) - (isDone(b.$2) ? 1 : 0);
            return d != 0
                ? d
                : ((a.$2['at'] as String?) ?? '99').compareTo(
                    (b.$2['at'] as String?) ?? '99',
                  );
          });
        }
        final all = dated.values.expand((x) => x).toList();
        final planned = all.length;
        final done = all.where((e) => isDone(e.$2)).length;
        final late = all
            .where(
              (e) =>
                  !isDone(e.$2) && (e.$2['due'] as String).compareTo(today) < 0,
            )
            .length;
        // The line above still counts finished ones; the days show them only under All.
        if (!showDone) {
          for (final v in dated.values) {
            v.removeWhere((e) => isDone(e.$2));
          }
        }
        final d = dayOf(at);
        final heading = switch (view) {
          CalView.day => '${_wd[weekdayOf(at)]} ${d.day}',
          CalView.week => 'Week of ${shortDay(from)}',
          CalView.month =>
            _months[d.month - 1] +
                (d.year == DateTime.now().year ? '' : ' ${d.year}'),
          CalView.year => '${d.year}',
        };
        final period = switch (view) {
          CalView.day => 'today',
          CalView.week => 'this week',
          CalView.month => 'this month',
          CalView.year => 'this year',
        };
        final days = switch (view) {
          CalView.day => [at],
          CalView.week => [for (var i = 0; i < 7; i++) plusDays(from, i)],
          _ => (dated.keys.toList()..sort()),
        };
        // Days already gone where everything got done: no need to scroll past them first.
        final foldable = [
          for (final d in days)
            if (d.compareTo(today) < 0 &&
                (dated[d] ?? const []).every((e) => isDone(e.$2)))
              d,
        ];

        Widget row(TodoList l, Task t) {
          final done = isDone(t);
          final lateT =
              !done &&
              (t['due'] as String?) != null &&
              (t['due'] as String).compareTo(today) < 0;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GestureDetector(
              onLongPress: () => plan(l.id, t),
              child: Container(
                margin: const EdgeInsets.only(right: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: done
                      ? Color.lerp(Fill.cream, tone.ground, .35)
                      : listColor(l.id),
                  border: Border.all(color: Fill.black, width: 2.5),
                  boxShadow: done
                      ? null
                      : [
                          BoxShadow(
                            color: tone.shadow,
                            offset: const Offset(4, 4),
                          ),
                        ],
                ),
                child: InkWell(
                  onTap: () =>
                      openTask(context, store, l.id, t['id'] as String),
                  child: Row(
                    children: [
                      TickBox(
                        done: done,
                        onFill: true,
                        size: 22,
                        locked: waiting(t, today),
                        onTap: () => store.toggle(l.id, t['id'] as String),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${t['at'] != null ? '${t['at']}  ' : ''}${t['title']}',
                                style:
                                    body(
                                      size: 15.5,
                                      weight: FontWeight.w700,
                                      color: Fill.black,
                                    ).copyWith(
                                      decoration: done
                                          ? TextDecoration.lineThrough
                                          : null,
                                      decorationColor: Fill.black,
                                    ),
                              ),
                              Text(
                                l.name.toUpperCase() +
                                    (lateT
                                        ? ' · ${relDue(t['due'] as String, today)}'
                                        : ''),
                                style: body(
                                  size: 12.5,
                                  weight: FontWeight.w600,
                                  color: lateT
                                      ? Fill.hot
                                      : Fill.black.withValues(alpha: .65),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (t['est'] is num)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Tag(fmtMinutes(t['est'] as num)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Text(heading.toUpperCase(), style: display(52, color: tone.ink)),
            const SizedBox(height: 8),
            Text(
              [
                '$planned planned $period',
                if (done > 0) '$done done',
                if (late > 0) '$late late',
                if (tray.isNotEmpty) '${tray.length} to plan',
              ].join(' · '),
              style: body(size: 17, weight: FontWeight.w700, color: tone.ink),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Tile(
                  fill: Fill.butter,
                  label: 'Previous ${view.name}',
                  onTap: () => shift(-1),
                  child: const Icon(LucideIcons.chevronLeft, size: 22),
                ),
                const SizedBox(width: 6),
                Tile(
                  fill: Fill.butter,
                  label: 'Go to today',
                  onTap: () => setState(() => at = today),
                  child: const Icon(LucideIcons.calendarCheck, size: 22),
                ),
                const SizedBox(width: 6),
                Tile(
                  fill: Fill.butter,
                  label: 'Next ${view.name}',
                  onTap: () => shift(1),
                  child: const Icon(LucideIcons.chevronRight, size: 22),
                ),
                const Spacer(),
                // Finished tasks on the days, or not (web Open / All).
                Tile(
                  fill: showDone ? Fill.lime : tone.ground,
                  label: showDone
                      ? 'Hide finished tasks'
                      : 'Show finished tasks',
                  onTap: () => setShowDone(!showDone),
                  child: Icon(
                    showDone ? LucideIcons.eye : LucideIcons.eyeOff,
                    size: 22,
                    color: showDone ? Fill.black : tone.ink,
                  ),
                ),
                const SizedBox(width: 6),
                PopupMenuButton<CalView>(
                  tooltip: 'View',
                  color: tone.raise,
                  shape: const Border.fromBorderSide(keyline),
                  onSelected: (v) => setState(() => view = v),
                  itemBuilder: (_) => [
                    for (final v in CalView.values)
                      PopupMenuItem(
                        value: v,
                        height: 48,
                        child: Row(
                          children: [
                            Icon(_viewIcon[v], color: tone.ink),
                            const SizedBox(width: 12),
                            Text(
                              '${v.name[0].toUpperCase()}${v.name.substring(1)}',
                              style: label(color: tone.ink),
                            ),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Fill.lime,
                      border: Border.all(color: Fill.black, width: 2.5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: 'View: ${view.name}',
                          child: Icon(
                            _viewIcon[view],
                            color: Fill.black,
                            size: 22,
                          ),
                        ),
                        const Icon(
                          Icons.expand_more_rounded,
                          color: Fill.black,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (store.lists.length > 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Pick(
                      'All lists',
                      fill: Fill.lime,
                      on: only == null,
                      onTap: () => setState(() => only = null),
                    ),
                    for (final l in store.lists) ...[
                      const SizedBox(width: 6),
                      Pick(
                        l.name.toUpperCase(),
                        fill: listColor(l.id),
                        on: only == l.id,
                        onTap: () => setState(() => only = l.id),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 16),
            if (view == CalView.year)
              for (var m = 1; m <= 12; m++)
                () {
                  final key = '${d.year}-${m.toString().padLeft(2, '0')}';
                  final n = all
                      .where((e) => (e.$2['due'] as String).startsWith(key))
                      .toList();
                  return InkWell(
                    onTap: () => setState(() {
                      view = CalView.month;
                      at = '$key-01';
                    }),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: tone.hair, width: 2.5),
                        color: key == today.substring(0, 7) ? tone.raise : null,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _months[m - 1],
                              style: label(size: 16, color: tone.ink),
                            ),
                          ),
                          Text(
                            '${n.length} planned · ${n.where((e) => isDone(e.$2)).length} done',
                            style: body(size: 14, color: tone.ink2),
                          ),
                        ],
                      ),
                    ),
                  );
                }()
            else if (days.isEmpty)
              Text(
                'Nothing planned $period. Plan something from the tray below.',
                style: body(color: tone.ink2),
              )
            else ...[
              if (!showPast && foldable.length > 1)
                InkWell(
                  onTap: () => setState(() => showPast = true),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      border: Border.all(color: tone.hair, width: 2.5),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_wd[weekdayOf(foldable.first)]} ${dayOf(foldable.first).day} – ${_wd[weekdayOf(foldable.last)]} ${dayOf(foldable.last).day} · ${showDone ? '${foldable.fold(0, (n, d) => n + (dated[d]?.length ?? 0))} done' : 'past days'}',
                            style: label(size: 14.5, color: tone.ink2),
                          ),
                        ),
                        Icon(Icons.expand_more_rounded, color: tone.ink2),
                      ],
                    ),
                  ),
                ),
              for (final day in days)
                if (showPast || foldable.length < 2 || !foldable.contains(day))
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: tone.hair, width: 2.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          color: day == today ? Fill.lime : null,
                          child: Text(
                            '${_wd[weekdayOf(day)]} ${dayOf(day).day}',
                            style: label(
                              size: 15,
                              color: day == today ? Fill.black : tone.ink,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if ((dated[day] ?? const []).isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Free',
                              style: body(size: 14, color: tone.ink2),
                            ),
                          )
                        else
                          for (final (l, t) in dated[day]!) row(l, t),
                      ],
                    ),
                  ),
            ],
            const SizedBox(height: 14),
            DashedBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'TO PLAN',
                        style: label(
                          size: 15,
                          color: tone.ink,
                        ).copyWith(letterSpacing: 1),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        color: Fill.lime,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '${tray.length}',
                          style: label(color: Fill.black),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tray.isEmpty ? 'Everything open has a day.' : 'Tap Plan to give one a day. Hold a planned task to move it.',
                    style: body(size: 14, color: tone.ink2),
                  ),
                  const SizedBox(height: 10),
                  for (final (l, t) in tray)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        margin: const EdgeInsets.only(right: 4, bottom: 4),
                        decoration: BoxDecoration(
                          color: listColor(l.id),
                          border: Border.all(color: Fill.black, width: 2.5),
                          boxShadow: [
                            BoxShadow(
                              color: tone.shadow,
                              offset: const Offset(4, 4),
                            ),
                          ],
                        ),
                        child: InkWell(
                          onTap: () =>
                              openTask(context, store, l.id, t['id'] as String),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t['title'] as String,
                                        style: body(
                                          size: 15.5,
                                          weight: FontWeight.w700,
                                          color: Fill.black,
                                        ),
                                      ),
                                      Text(
                                        l.name.toUpperCase(),
                                        style: body(
                                          size: 12.5,
                                          weight: FontWeight.w600,
                                          color: Fill.black.withValues(
                                            alpha: .65,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    backgroundColor: Fill.cream,
                                    foregroundColor: Fill.black,
                                    shape: const RoundedRectangleBorder(
                                      side: BorderSide(
                                        color: Fill.black,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                  onPressed: () => plan(l.id, t),
                                  icon: const Icon(
                                    Icons.event_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    'Plan',
                                    style: label(size: 13.5, color: Fill.black),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
