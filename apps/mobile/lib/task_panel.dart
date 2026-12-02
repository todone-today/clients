// Everything about one task (web TaskPanel.tsx), as a sheet: its colour across the top, then the fields as coloured
// stickers (Day, Time, How long, Effort, Priority, Repeat, Goal), steps, description, and moving or deleting it.
// Every change saves as you make it.
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'focus.dart';
import 'goals.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

const _repeats = [
  'every day',
  'every weekday',
  'every weekend',
  'every week',
  'every month',
  'every year',
];

Future<void> openTask(
  BuildContext context,
  Store store,
  String listId,
  String taskId, {
  Color? fill,
}) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  // Opens at 60% so the board stays in view; drag up for the rest.
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .6,
    minChildSize: .4,
    maxChildSize: .94,
    snap: true,
    snapSizes: const [.6, .94],
    builder: (_, scroll) => TaskPanel(
      store: store,
      listId: listId,
      taskId: taskId,
      fill: fill,
      scroll: scroll,
    ),
  ),
);

class TaskPanel extends StatefulWidget {
  const TaskPanel({
    super.key,
    required this.store,
    required this.listId,
    this.scroll,
    required this.taskId,
    this.fill,
  });
  final Store store;
  final String listId, taskId;
  final Color? fill;
  final ScrollController? scroll;
  @override
  State<TaskPanel> createState() => _TaskPanelState();
}

class _TaskPanelState extends State<TaskPanel> {
  Store get store => widget.store;
  late final title = TextEditingController(
    text: _task?['title'] as String? ?? '',
  );
  late final note = TextEditingController(
    text: _task?['note'] as String? ?? '',
  );
  final step = TextEditingController();
  final noteDraft =
      TextEditingController(); // a new dated note (web TaskPanel Notes)
  final stepFocus = FocusNode();
  bool writing = false;

  Task? _find(List<Task> ts) {
    for (final t in ts) {
      if (t['id'] == widget.taskId) return t;
      final s = _find(subOf(t));
      if (s != null) return s;
    }
    return null;
  }

  Task? get _task {
    final l = store.byId(widget.listId);
    return l == null ? null : _find(l.tasks);
  }

  bool get _top =>
      store.byId(widget.listId)?.tasks.any((t) => t['id'] == widget.taskId) ??
      false;

  void set(String key, Object? value) =>
      store.editTask(widget.listId, widget.taskId, (t) {
        final n = {...t};
        if (value == null) {
          n.remove(key);
        } else {
          n[key] = value;
        }
        return n;
      });

  void saveText() {
    final t = _task;
    if (t == null) return;
    final name = title.text.trim();
    final text = note.text.trim();
    if (name.isNotEmpty && name != t['title']) set('title', name);
    if (text != ((t['note'] as String?) ?? '').trim()) {
      set('note', text.isEmpty ? null : text);
    }
  }

  @override
  void dispose() {
    saveText();
    title.dispose();
    note.dispose();
    step.dispose();
    noteDraft.dispose();
    stepFocus.dispose();
    super.dispose();
  }

  // A list of choices in a small sheet; returns the picked value ('' for none), or null if dismissed.
  Future<String?> choose(
    String heading,
    List<(String, String)> options,
    String current,
  ) => showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        children: [
          Text(
            heading.toUpperCase(),
            style: display(26, color: Tone.of(ctx).ink),
          ),
          const SizedBox(height: 10),
          for (final (v, name) in options)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                name,
                style: body(weight: FontWeight.w600, color: Tone.of(ctx).ink),
              ),
              trailing: v == current
                  ? Icon(Icons.check_rounded, color: Fill.lime)
                  : null,
              onTap: () => Navigator.pop(ctx, v),
            ),
        ],
      ),
    ),
  );

  Future<void> pickDay(Task t) async {
    final now = DateTime.now();
    final cur = DateTime.tryParse((t['due'] as String?) ?? '');
    final d = await showDatePicker(
      context: context,
      initialDate: cur ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (d != null) set('due', todayISO(d));
  }

  Future<void> pickLength(Task t) async {
    const picks = [5, 15, 30, 45, 60, 90, 120, 180];
    final pick = await choose('How long', [
      for (final m in picks) ('$m', fmtMinutes(m)),
      ('0', 'None'),
      ('custom', 'Custom…'),
    ], '${t['est'] ?? 0}');
    if (pick == null) return;
    if (pick != 'custom')
      return set('est', pick == '0' ? null : int.parse(pick));
    if (!mounted) return;
    final v = await askText(
      context,
      title: 'How long',
      initial: t['est'] != null ? fmtMinutes(t['est'] as num) : '',
      hint: '45m, 2h or 1h30m',
      max: 10,
    );
    if (v == null) return;
    final m = v.trim().isEmpty ? 0 : parseMinutes(v);
    if (m == null) {
      return mounted ? say(context, 'Like 45m, 2h or 1h30m.') : null;
    }
    set('est', m == 0 ? null : m);
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final t = _task;
        final list = store.byId(widget.listId);
        if (t == null || list == null) {
          return const SizedBox(
            height: 160,
            child: Center(child: Text('This task is gone.')),
          );
        }
        final today = todayISO();
        final due = t['due'] as String?;
        final fill = widget.fill ?? listColor(widget.taskId);
        final goals = store.goals
            .where((g) => g['done'] == null || g['id'] == t['goal'])
            .toList();
        final goal = store.goals.where((g) => g['id'] == t['goal']).firstOrNull;
        final sub = subOf(t);
        Widget field(
          String name,
          Color c,
          String value,
          VoidCallback? onTap, {
          bool empty = false,
        }) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name.toUpperCase(), style: label12(tone.ink2)),
              const SizedBox(height: 6),
              Opacity(
                opacity: onTap == null ? .45 : 1,
                child: InkWell(
                  onTap: onTap,
                  child: Container(
                    height: 50,
                    margin: const EdgeInsets.only(right: 4, bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: c,
                      border: Border.all(color: Fill.black, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: tone.shadow,
                          offset: const Offset(4, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            value,
                            overflow: TextOverflow.ellipsis,
                            style: label(
                              size: 15.5,
                              color: empty
                                  ? Fill.black.withValues(alpha: .55)
                                  : Fill.black,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.expand_more_rounded,
                          color: Fill.black,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
        return Column(
          children: [
            // The task's own sticker colour across the top: box, name, close.
            Container(
              color: fill,
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TickBox(
                    done: isDone(t),
                    onFill: true,
                    locked: waiting(t, today),
                    onTap: () => store.toggle(widget.listId, widget.taskId),
                  ),
                  Expanded(
                    child: TextField(
                      controller: title,
                      maxLines: null,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      style: display(30, color: Fill.black).copyWith(height: 1),
                      cursorColor: Fill.black,
                      decoration: const InputDecoration(
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        counterText: '',
                        contentPadding: EdgeInsets.only(top: 12),
                      ),
                      onEditingComplete: saveText,
                      onTapOutside: (_) => saveText(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    style: IconButton.styleFrom(
                      backgroundColor: Fill.cream,
                      shape: const RoundedRectangleBorder(side: keyline),
                    ),
                    icon: const Icon(Icons.close_rounded, color: Fill.black),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: widget.scroll,
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  28 + bottomInset(context),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: list.plain ? Fill.orange : Fill.lime,
                        border: Border.all(color: Fill.black, width: 2),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            list.plain
                                ? LucideIcons.lockOpen
                                : LucideIcons.lock,
                            size: 14,
                            color: Fill.black,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            list.plain
                                ? 'Not encrypted: integrations can read it'
                                : 'End-to-end encrypted',
                            style: label(size: 13, color: Fill.black),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  // The web's "When" stickers, a tap each.
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (name, day) in [
                        ('Today', today),
                        ('Tomorrow', plusDays(today, 1)),
                        // As on the web: due by the end of the week, month or year.
                        ('This week', plusDays(weekStart(today), 6)),
                        (
                          'This month',
                          plusDays(
                            shiftMonths('${today.substring(0, 7)}-01', 1),
                            -1,
                          ),
                        ),
                        ('This year', '${today.substring(0, 4)}-12-31'),
                      ])
                        Pick(
                          name,
                          fill: Fill.butter,
                          on: due == day,
                          onTap: () => set('due', due == day ? null : day),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      field(
                        'Day',
                        Fill.butter,
                        due == null
                            ? 'Pick a day'
                            : '${relDue(due, today)} · ${shortDay(due)}',
                        () => pickDay(t),
                        empty: due == null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      field(
                        'How long',
                        Fill.cyan,
                        t['est'] is num ? fmtMinutes(t['est'] as num) : 'None',
                        () => pickLength(t),
                        empty: t['est'] == null,
                      ),
                      const SizedBox(width: 12),
                      field(
                        'Effort',
                        Fill.orange,
                        (t['effort'] as String?)?.toUpperCase() ?? 'None',
                        () async {
                          final v = await choose('Effort', [
                            ('', 'None'),
                            for (final e in effortSizes) (e, e.toUpperCase()),
                          ], (t['effort'] as String?) ?? '');
                          if (v != null) set('effort', v.isEmpty ? null : v);
                        },
                        empty: t['effort'] == null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      field(
                        'Priority',
                        Fill.pink,
                        priName[t['pri']] ?? 'None',
                        () async {
                          final v = await choose('Priority', [
                            ('', 'None'),
                            ('1', 'High'),
                            ('2', 'Medium'),
                            ('3', 'Low'),
                          ], '${t['pri'] ?? ''}');
                          if (v != null) {
                            set('pri', v.isEmpty ? null : int.parse(v));
                          }
                        },
                        empty: t['pri'] == null,
                      ),
                      const SizedBox(width: 12),
                      field(
                        'Repeat',
                        Fill.lime,
                        t['rep'] != null
                            ? repeatLabel(t['rep'] as String)
                            : 'Never',
                        () async {
                          final rules = [
                            if (t['rep'] != null &&
                                !_repeats.contains(t['rep']))
                              t['rep'] as String,
                            ..._repeats,
                          ];
                          final v = await choose('Repeat', [
                            ('', 'Never'),
                            for (final r in rules) (r, repeatLabel(r)),
                          ], (t['rep'] as String?) ?? '');
                          if (v == null) return;
                          store.editTask(widget.listId, widget.taskId, (x) {
                            final n = {...x};
                            if (v.isEmpty) {
                              n.remove('rep');
                            } else {
                              n['rep'] = v;
                              n['due'] ??= today; // a repeat counts from a day
                            }
                            return n;
                          });
                        },
                        empty: t['rep'] == null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      field(
                        'Goal',
                        Fill.peri,
                        goal?['title'] as String? ?? 'None',
                        goals.isEmpty && goal == null
                            ? null
                            : () async {
                                final v = await choose('Goal', [
                                  ('', 'None'),
                                  for (final g in goals)
                                    (g['id'] as String, g['title'] as String),
                                ], (t['goal'] as String?) ?? '');
                                if (v != null) {
                                  set('goal', v.isEmpty ? null : v);
                                }
                              },
                        empty: goal == null,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(child: SizedBox()),
                    ],
                  ),
                  if (goal?['plan'] != null &&
                      !isDone(t) &&
                      due != null &&
                      due.compareTo(today) < 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Your plan for ${goal!['title']}: ${goal['obstacle'] != null ? 'if ${(goal['obstacle'] as String).replaceFirst(RegExp(r'^if\s+', caseSensitive: false), '')} → ' : ''}${goal['plan']}',
                        style: body(
                          size: 14.5,
                          weight: FontWeight.w600,
                          color: tone.ink,
                        ),
                      ),
                    ),
                  if (_top) ...[
                    _Rule(),
                    Text('STEPS', style: label12(tone.ink2)),
                    const SizedBox(height: 4),
                    for (final s in sub)
                      Row(
                        children: [
                          TickBox(
                            done: isDone(s),
                            size: 24,
                            onTap: () =>
                                store.toggle(widget.listId, s['id'] as String),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () async {
                                final v = await askText(
                                  context,
                                  title: 'Rename step',
                                  initial: s['title'] as String? ?? '',
                                  max: 500,
                                );
                                if (v != null && v.trim().isNotEmpty) {
                                  store.editTask(
                                    widget.listId,
                                    s['id'] as String,
                                    (x) => {...x, 'title': v.trim()},
                                  );
                                }
                              },
                              child: Text(
                                s['title'] as String? ?? '',
                                style:
                                    body(
                                      color: isDone(s) ? tone.ink2 : tone.ink,
                                    ).copyWith(
                                      decoration: isDone(s)
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Step options',
                            color: tone.raise,
                            shape: const Border.fromBorderSide(keyline),
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              color: tone.ink2,
                            ),
                            onSelected: (v) {
                              final id = s['id'] as String;
                              final i = sub.indexWhere((x) => x['id'] == id);
                              if (v == 'up' && i > 0) {
                                store.setTasks(
                                  widget.listId,
                                  (ts) => moveTasks(
                                    ts,
                                    [id],
                                    sub[i - 1]['id'] as String,
                                    'before',
                                  ),
                                );
                              } else if (v == 'down' && i < sub.length - 1) {
                                store.setTasks(
                                  widget.listId,
                                  (ts) => moveTasks(
                                    ts,
                                    [id],
                                    sub[i + 1]['id'] as String,
                                    'after',
                                  ),
                                );
                              } else if (v == 'own') {
                                store.setTasks(
                                  widget.listId,
                                  (ts) => unnest(ts, id),
                                );
                              } else if (v == 'remove') {
                                store.setTasks(
                                  widget.listId,
                                  (ts) => take(ts, id).$1,
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              if (sub.first != s)
                                const PopupMenuItem(
                                  value: 'up',
                                  child: Text('Move up'),
                                ),
                              if (sub.last != s)
                                const PopupMenuItem(
                                  value: 'down',
                                  child: Text('Move down'),
                                ),
                              const PopupMenuItem(
                                value: 'own',
                                child: Text('Make it a task of its own'),
                              ),
                              PopupMenuItem(
                                value: 'remove',
                                child: Text(
                                  'Remove step',
                                  style: body(
                                    color: Fill.hot,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    TextField(
                      controller: step,
                      focusNode: stepFocus,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      style: body(color: tone.ink),
                      decoration: const InputDecoration(
                        hintText: 'Add a step',
                        prefixIcon: Icon(Icons.add_rounded),
                      ),
                      onSubmitted: (v) {
                        if (v.trim().isEmpty)
                          return stepFocus
                              .unfocus(); // an empty Enter means done
                        store.addStep(widget.listId, widget.taskId, v);
                        step.clear();
                        stepFocus.requestFocus(); // the keyboard stays for the next step
                      },
                    ),
                  ],
                  _Rule(),
                  Text('DESCRIPTION', style: label12(tone.ink2)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: note,
                    minLines: 3,
                    maxLines: 12,
                    maxLength: 20000,
                    textCapitalization: TextCapitalization.sentences,
                    style: body(color: Fill.black),
                    decoration: InputDecoration(
                      hintText: 'Add details, links or a checklist…',
                      hintStyle: body(color: Fill.black.withValues(alpha: .5)),
                      counterText: '',
                      fillColor: Fill.cream,
                      enabledBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.zero,
                        borderSide: BorderSide(color: Fill.black, width: 2.5),
                      ),
                    ),
                    onTapOutside: (_) => saveText(),
                  ),
                  // Notes, as on the web: dated, newest first, the box to add one on top. Files attach on the web.
                  _Rule(),
                  Text('NOTES', style: label12(tone.ink2)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteDraft,
                    minLines: 1,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    style: body(color: tone.ink),
                    decoration: InputDecoration(
                      hintText: 'Add a note',
                      suffixIcon: IconButton(
                        tooltip: 'Add note',
                        icon: const Icon(Icons.send_rounded),
                        onPressed: () {
                          final text = noteDraft.text.trim();
                          if (text.isEmpty) return;
                          final n = {
                            'who': store.me,
                            'at': DateTime.now().millisecondsSinceEpoch,
                            'text': text,
                          };
                          store.editTask(widget.listId, widget.taskId, (x) {
                            final h = [
                              ...((x['history'] as List?) ?? const []),
                              n,
                            ];
                            return {
                              ...x,
                              'history': h.length > 500
                                  ? h.sublist(h.length - 500)
                                  : h,
                            };
                          });
                          noteDraft.clear();
                        },
                      ),
                    ),
                  ),
                  for (final n
                      in ((t['history'] as List?) ?? const [])
                          .cast<Map>()
                          .toList()
                          .reversed)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shortDay(
                              todayISO(
                                DateTime.fromMillisecondsSinceEpoch(
                                  (n['at'] as num).toInt(),
                                ),
                              ),
                            ),
                            style: label(size: 12.5, color: tone.ink2),
                          ),
                          if ((n['text'] as String? ?? '').isNotEmpty)
                            SelectableText(
                              n['text'] as String,
                              style: body(color: tone.ink),
                            ),
                          if ((n['files'] as List?)?.isNotEmpty ?? false)
                            Text(
                              '${(n['files'] as List).length} file${(n['files'] as List).length == 1 ? '' : 's'}: open on the web',
                              style: body(size: 13.5, color: tone.ink2),
                            ),
                        ],
                      ),
                    ),
                  _Rule(),
                  Row(
                    children: [
                      Expanded(
                        child: StickerButton(
                          expand: true,
                          label: 'Move to…',
                          icon: LucideIcons.arrowRightLeft,
                          onTap: () async {
                            final others = store.lists
                                .where((l) => l.id != widget.listId)
                                .toList();
                            final to = await choose('Move to', [
                              for (final l in others) (l.id, l.name),
                              ('ideas', 'Brainstorm (as ideas)'),
                            ], '');
                            if (to == null || to.isEmpty || !context.mounted) {
                              return;
                            }
                            Navigator.pop(context);
                            if (to == 'ideas') {
                              store.taskToIdeas(widget.listId, widget.taskId);
                            } else {
                              store.moveToList(widget.listId, to, [
                                widget.taskId,
                              ]);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StickerButton(
                          expand: true,
                          label: 'Focus',
                          icon: LucideIcons.timer,
                          fill: Fill.lime,
                          onTap: () {
                            final nav = Navigator.of(context);
                            nav.pop();
                            openFocus(
                              nav.context,
                              store,
                              widget.listId,
                              widget.taskId,
                              fill,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  _Rule(),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        foregroundColor: Fill.hot,
                        shape: const RoundedRectangleBorder(
                          side: BorderSide(color: Fill.hot, width: 2),
                        ),
                      ),
                      icon: const Icon(LucideIcons.trash2, size: 18),
                      label: Text('Delete task', style: label(color: Fill.hot)),
                      onPressed: () async {
                        final ctx = context;
                        final name = t['title'];
                        Navigator.pop(ctx);
                        final before = await store.deleteTasks(widget.listId, [
                          widget.taskId,
                        ]);
                        if (before != null && ctx.mounted) {
                          undoBar(
                            ctx,
                            'Deleted “$name”.',
                            () => store.undoDelete(widget.listId, before, [
                              widget.taskId,
                            ]),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Files and sharing by link: on the web for now.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(size: 12.5, color: tone.ink2),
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

class _Rule extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Row(
      children: [
        for (var i = 0; i < 40; i++)
          Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              color: Tone.of(context).hair,
            ),
          ),
      ],
    ),
  );
}
