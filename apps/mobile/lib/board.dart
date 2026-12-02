import 'dart:async';

// One list as a board of sticky notes (web TodoApp.tsx ListView), laid out for a phone: the name (tap to rename) and
// a "⋯" for everything about the list, one line of progress, its goals, then filters and sort pinned above the notes,
// so the notes start near the top. Tap a note to open it; tick it (Undo shows); swipe right to finish, left to delete;
// hold to move it, make it a step, or drop it on the Bin. Adding is the bar at the bottom (ask.dart AskBar).
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ask.dart' show AskBar;
import 'goal_widgets.dart';
import 'goals.dart' show xpFor;
import 'icons.dart';
import 'privacy.dart';
import 'store.dart';
import 'task_panel.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

class Board extends StatefulWidget {
  const Board({super.key, required this.store, required this.listId});
  final Store store;
  final String listId;
  @override
  State<Board> createState() => _BoardState();
}

class _BoardState extends State<Board> {
  Store get store => widget.store;
  final draft = TextEditingController();
  final focus = FocusNode();
  Show show = Show.open;
  SortBy sort = SortBy.mine;
  final unfolded =
      <
        String
      >{}; // notes whose steps are open; steps start folded, as on the web
  bool soon = false; // "Coming up" opened
  final scroll = ScrollController();
  String? dragging; // the note being held
  String? nestOn; // held over this note long enough to become its step
  String? _over;
  Timer? _dwell;

  // Resting on a note's for a moment offers to make the held one its step; moving to another note starts again.
  void _hover(String? id) {
    if (id == _over) return;
    _over = id;
    _dwell?.cancel();
    if (nestOn != null) setState(() => nestOn = null);
    if (id != null) {
      _dwell = Timer(const Duration(milliseconds: 600), () {
        if (_over == id && mounted) {
          HapticFeedback.selectionClick();
          setState(() => nestOn = id);
        }
      });
    }
    setState(() {});
  }

  // Dragging near the top or bottom edge scrolls the board.
  void _edgeScroll(double y) {
    if (!scroll.hasClients) return;
    final h = MediaQuery.sizeOf(context).height;
    final step = y < 220
        ? -14.0
        : y > h - 260
        ? 14.0
        : 0.0;
    if (step == 0) return;
    scroll.jumpTo(
      (scroll.offset + step).clamp(0, scroll.position.maxScrollExtent),
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    _dwell?.cancel();
    draft.dispose();
    focus.dispose();
    super.dispose();
  }

  int get nowMin {
    final n = DateTime.now();
    return n.hour * 60 + n.minute;
  }

  Future<void> rename(TodoList l) async {
    final v = await askText(context, title: 'Rename list', initial: l.name);
    if (v == null || v.trim().isEmpty || v.trim() == l.name) return;
    if (store.lists.any((x) => x.id != l.id && x.name == v.trim())) {
      return mounted
          ? say(context, 'There is already a list called “${v.trim()}”.')
          : null;
    }
    store.renameList(l.id, v);
  }

  Future<void> deleteList(TodoList l) async {
    final linked = store.goals.where((g) => g['list'] == l.id).toList();
    final c = countOf(l.tasks);
    final yes = await ask(
      context,
      title: 'Delete “${l.name}”?',
      text:
          'The list and its ${c.all} task${c.all == 1 ? '' : 's'} are deleted everywhere, for good.'
          '${linked.isEmpty ? '' : ' Its goal${linked.length == 1 ? '' : 's'} (${linked.map((g) => g['title']).join(', ')}) stay, unlinked.'}',
      yes: 'Delete list',
      no: 'Keep it',
    );
    if (!yes) return;
    if (linked.isNotEmpty) {
      await store.changeGoals(
        (xs) => [
          for (final x in xs)
            x['t'] == 'goal' && x['list'] == l.id
                ? ({...x}..remove('list'))
                : x,
        ],
      );
    }
    store.deleteList(l.id);
  }

  Future<void> pickIcon(TodoList l) async {
    final now = iconName(l.id, l.name, l.icon);
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('LIST ICON', style: display(26, color: Tone.of(ctx).ink)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in listIcons.entries)
                    Semantics(
                      button: true,
                      selected: e.key == now,
                      label: e.key,
                      child: InkWell(
                      onTap: () => Navigator.pop(ctx, e.key),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: e.key == now
                              ? listColor(l.id)
                              : Tone.of(ctx).ground,
                          border: Border.all(
                            color: e.key == now
                                ? Fill.black
                                : Tone.of(ctx).hair,
                            width: 2.5,
                          ),
                        ),
                        child: Icon(
                          e.value,
                          color: e.key == now ? Fill.black : Tone.of(ctx).ink,
                        ),
                      ),
                    ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (v != null) store.setIcon(l.id, v);
  }

  Future<void> clearDone(TodoList l) async {
    final ids = [
      for (final t in l.tasks)
        if (isDone(t)) t['id'] as String,
    ];
    final before = await store.deleteTasks(l.id, ids);
    if (before != null && mounted) {
      undoBar(
        context,
        'Cleared ${ids.length} done task${ids.length == 1 ? '' : 's'}.',
        () => store.undoDelete(l.id, before, ids),
      );
    }
  }

  Future<void> deleteTask(Task t) async {
    final before = await store.deleteTasks(widget.listId, [t['id'] as String]);
    if (before != null && mounted) {
      undoBar(
        context,
        'Deleted “${t['title']}”.',
        () => store.undoDelete(widget.listId, before, [t['id'] as String]),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // The add bar brings a just-added note into view.
    AskBar.toTop = () {
      if (scroll.hasClients)
        scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
    };
  }

  // Ticked notes stay in sight a moment, struck through, before leaving a filter they no longer match.
  final leaving = <String>{};

  // Ticking from the board: a feel, the XP it earned, and Undo. Unticking is quiet.
  void tickTask(TodoList l, Task t) {
    final id = t['id'] as String;
    final wasDone = isDone(t);
    store.toggle(l.id, id);
    if (wasDone) return;
    setState(() => leaving.add(id));
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => leaving.remove(id));
    });
    final xp = xpFor(t, todayISO());
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(
        persist:
            false, // with an action it would otherwise stay until dismissed
        duration: const Duration(seconds: 4),
        margin: EdgeInsets.fromLTRB(12, 0, 12, 8 + snackLift),
        content: Text('Done: ${t['title']} · +$xp XP'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => store.toggle(l.id, id),
        ),
      ),
    );
  }

  // Everything about the list itself, out of the way until wanted: rename, icon, encryption, a goal, clear done, delete.
  Future<void> options(TodoList l) async {
    final t = Tone.of(context);
    final done = l.tasks.where(isDone).length;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        Widget row(
          String key,
          IconData icon,
          String text, {
          Color? color,
          String? sub,
        }) => ListTile(
          minVerticalPadding: 12,
          leading: Icon(icon, color: color ?? t.ink),
          title: Text(text, style: label(size: 16, color: color ?? t.ink)),
          subtitle: sub == null
              ? null
              : Text(sub, style: body(size: 13, color: t.ink2)),
          onTap: () => Navigator.pop(ctx, key),
        );
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  l.name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: display(28, color: t.ink),
                ),
              ),
              row('rename', LucideIcons.pencil, 'Rename'),
              row('icon', listIcon(l.id, l.name, l.icon), 'Icon'),
              row(
                'privacy',
                l.plain ? LucideIcons.lockOpen : LucideIcons.lock,
                l.plain ? 'Not encrypted' : 'End-to-end encrypted',
                sub: l.plain
                    ? 'Integrations and calendar links can read it'
                    : 'Only you can read it',
              ),
              row('goal', LucideIcons.target, 'Add a goal'),
              if (done > 0)
                row(
                  'clear',
                  LucideIcons.brushCleaning,
                  'Clear done ($done)',
                  sub: 'They wait in the Bin for 7 days',
                ),
              Divider(color: t.hair),
              row(
                'delete',
                LucideIcons.trash2,
                'Delete list…',
                color: Fill.hot,
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    switch (v) {
      case 'rename':
        rename(l);
      case 'icon':
        pickIcon(l);
      case 'privacy':
        openPrivacy(
          context,
          store,
        ); // one place for what's readable, as on the web
      case 'goal':
        openGoalDialog(context, store, list: l.id);
      case 'clear':
        clearDone(l);
      case 'delete':
        deleteList(l);
    }
  }

  Future<void> pickSort() async {
    final t = Tone.of(context);
    final v = await showModalBottomSheet<SortBy>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('SORT BY', style: display(28, color: t.ink)),
            ),
            for (final e in sortNames.entries)
              ListTile(
                minVerticalPadding: 12,
                title: Text(e.value, style: label(size: 16, color: t.ink)),
                trailing: e.key == sort
                    ? Icon(Icons.check_rounded, color: Fill.lime)
                    : null,
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ],
        ),
      ),
    );
    if (v != null) setState(() => sort = v);
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final l = store.byId(widget.listId);
        if (l == null) return const Center(child: Text('This list is gone.'));
        final today = todayISO();
        final c = countOf(l.tasks);
        final matched = board(l.tasks, show, sort, today, nowMin);
        // Keep just-ticked notes in place for a moment.
        final ids = {for (final t in matched) t['id']};
        final shown = leaving.isEmpty
            ? matched
            : sort == SortBy.mine
            ? l.tasks
                  .where(
                    (t) => ids.contains(t['id']) || leaving.contains(t['id']),
                  )
                  .toList()
            : [
                ...matched,
                ...l.tasks.where(
                  (t) => leaving.contains(t['id']) && !ids.contains(t['id']),
                ),
              ];
        // As on the web: today's work first, then what's done, then what's dated later, folded into "Coming up".
        // Filters that pick their own days (Today, Late…) show as they are.
        final grouped = show == Show.open || show == Show.all;
        final later = grouped
            ? shown
                  .where(
                    (t) =>
                        !isDone(t) &&
                        (t['due'] as String?) != null &&
                        (t['due'] as String).compareTo(today) > 0,
                  )
                  .toList()
            : <Task>[];
        final now = grouped
            ? [
                ...shown.where((t) => !isDone(t) && !later.contains(t)),
                ...shown.where(isDone),
              ]
            : shown;
        final rows = [...now, if (soon) ...later];
        final colors = noteColors(l.tasks);
        final waitingN = l.tasks
            .where((t) => waiting(t, today) && !upcoming(t, today))
            .length;
        final canDrag = sort == SortBy.mine;
        int n(Show f) => board(l.tasks, f, SortBy.mine, today, nowMin).length;
        const order = [
          Show.open,
          Show.today,
          Show.late,
          Show.done,
          Show.undated,
          Show.all,
        ];
        return Stack(
          children: [
            CustomScrollView(
              controller: scroll,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                  sliver: SliverList.list(
                    children: [
                      // Title (tap to rename) and the list's options.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Semantics(
                              button: true,
                              hint: 'Rename',
                              child: GestureDetector(
                                onTap: () => rename(l),
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.6,
                                  child: Text(
                                    l.name.toUpperCase(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: display(40, color: tone.ink),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Tile(
                            fill: Fill.butter,
                            label: 'List options',
                            onTap: () => options(l),
                            child: const Icon(LucideIcons.ellipsis),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // How much is done, and whether it's private.
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 13,
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: tone.ink,
                                    width: 2.5,
                                  ),
                                ),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: c.all == 0 ? 0 : c.done / c.all,
                                  child: Container(color: Fill.lime),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              c.all > 0
                                  ? '${c.done} of ${c.all} done'
                                  : 'Empty',
                              style: label(size: 14, color: tone.ink),
                            ),
                            const SizedBox(width: 10),
                            if (l.plain)
                              Tag('Not encrypted', fill: Fill.orange)
                            else
                              Semantics(
                                label: 'End-to-end encrypted',
                                child: Icon(
                                  LucideIcons.lock,
                                  size: 16,
                                  color: tone.ink2,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      ListGoals(store: store, list: l),
                    ],
                  ),
                ),
                if (l.tasks.isNotEmpty)
                  // The filters and sort stay at the top while you scroll.
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _Pinned(
                      height: 64,
                      child: Container(
                        color: tone.ground,
                        padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              // Icons, the chosen one in a pill with its name; today's and late counts as badges.
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final f in order)
                                      _FilterChip(
                                        icon: _showIcon[f]!,
                                        name: showNames[f]!,
                                        on: show == f,
                                        count: f == Show.today || f == Show.late
                                            ? n(f)
                                            : 0,
                                        hot: f == Show.late,
                                        onTap: () => setState(() => show = f),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Tile(
                              fill: sort == SortBy.mine
                                  ? tone.ground
                                  : Fill.lime,
                              label: 'Sort: ${sortNames[sort]}',
                              onTap: pickSort,
                              child: Icon(
                                LucideIcons.arrowUpDown,
                                color: sort == SortBy.mine
                                    ? tone.ink
                                    : Fill.black,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (l.tasks.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    sliver: SliverList.list(
                      children: [
                        Text(
                          'NOTHING HERE.',
                          style: display(44, color: tone.ink),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Tap + below to add the first task. Enjoy the quiet while it lasts.',
                          style: body(color: tone.ink2),
                        ),
                      ],
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  sliver: SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final t = rows[i];
                      final id = t['id'] as String;
                      final going = leaving.contains(id);
                      final mainIndex = l.tasks.indexWhere(
                        (x) => x['id'] == id,
                      );
                      void moveBy(int d) {
                        final j = mainIndex + d;
                        if (j < 0 || j >= l.tasks.length) return;
                        store.setTasks(
                          l.id,
                          (ts) => moveTasks(
                            ts,
                            [id],
                            ts[j]['id'] as String,
                            d < 0 ? 'before' : 'after',
                          ),
                        );
                      }

                      final note = Note(
                        task: t,
                        fill: colors[id]!,
                        tilt: i.isEven ? -1 : 1,
                        today: today,
                        nowMin: nowMin,
                        folded: !unfolded.contains(id),
                        onFold: () => setState(
                          () => unfolded.contains(id)
                              ? unfolded.remove(id)
                              : unfolded.add(id),
                        ),
                        onTick: (x) =>
                            x == id ? tickTask(l, t) : store.toggle(l.id, x),
                        onOpen: (x) =>
                            openTask(context, store, l.id, x, fill: colors[id]),
                        // Single-pointer and TalkBack alternatives to swiping and dragging.
                        actions: {
                          CustomSemanticsAction(
                            label: isDone(t) ? 'Mark not done' : 'Mark done',
                          ): () =>
                              tickTask(l, t),
                          const CustomSemanticsAction(label: 'Delete'): () =>
                              deleteTask(t),
                          if (canDrag && mainIndex > 0)
                            const CustomSemanticsAction(label: 'Move up'): () =>
                                moveBy(-1),
                          if (canDrag && mainIndex < l.tasks.length - 1)
                            const CustomSemanticsAction(
                              label: 'Move down',
                            ): () =>
                                moveBy(1),
                        },
                      );
                      final swipe = Dismissible(
                        key: ValueKey('swipe-$id'),
                        direction: waiting(t, today)
                            ? DismissDirection.endToStart
                            : DismissDirection.horizontal,
                        // Delete takes a more deliberate swipe than done.
                        dismissThresholds: const {
                          DismissDirection.endToStart: .5,
                          DismissDirection.startToEnd: .35,
                        },
                        background: _swipeBg(
                          Fill.lime,
                          Icons.check_rounded,
                          isDone(t) ? 'Not done' : 'Done',
                          Alignment.centerLeft,
                        ),
                        secondaryBackground: _swipeBg(
                          Fill.hot,
                          Icons.delete_outline_rounded,
                          'Delete',
                          Alignment.centerRight,
                        ),
                        confirmDismiss: (d) async {
                          if (d == DismissDirection.startToEnd) {
                            tickTask(l, t);
                            return false;
                          }
                          HapticFeedback.heavyImpact();
                          deleteTask(t);
                          return true;
                        },
                        child: note,
                      );
                      // Hold to pick a note up. Dropped on another note it goes before that one (in "My order"), or
                      // held there a moment it becomes a step of it, as on the web. The Bin takes it too.
                      return AnimatedOpacity(
                        key: ValueKey(id),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 500),
                        opacity: going && !matched.contains(t) ? .4 : 1,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: DragTarget<String>(
                            onWillAcceptWithDetails: (d) => d.data != id,
                            onMove: (d) => _hover(id),
                            onLeave: (_) => _hover(null),
                            onAcceptWithDetails: (d) {
                              final inside = nestOn == id;
                              _hover(null);
                              if (inside) {
                                store.setTasks(
                                  l.id,
                                  (ts) => moveTasks(ts, [d.data], id, 'inside'),
                                );
                              } else if (canDrag) {
                                store.setTasks(
                                  l.id,
                                  (ts) => moveTasks(ts, [d.data], id, 'before'),
                                );
                              }
                            },
                            builder: (context, over, _) {
                              final hovering = over.isNotEmpty;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Where it lands: a lime slot before this note, or "make it a step" on the note itself.
                                  if (hovering && nestOn != id && canDrag)
                                    Container(
                                      height: 10,
                                      margin: const EdgeInsets.only(bottom: 8),
                                      color: Fill.lime,
                                    ),
                                  Stack(
                                    children: [
                                      LongPressDraggable<String>(
                                        data: id,
                                        hapticFeedbackOnStart: true,
                                        onDragStarted: () =>
                                            setState(() => dragging = id),
                                        onDragUpdate: (d) =>
                                            _edgeScroll(d.globalPosition.dy),
                                        onDragEnd: (_) => setState(() {
                                          dragging = null;
                                          nestOn = null;
                                        }),
                                        feedback: Material(
                                          color: Colors.transparent,
                                          child: SizedBox(
                                            width:
                                                MediaQuery.sizeOf(context)
                                                    .width -
                                                40,
                                            child: Transform.rotate(
                                              angle: .04,
                                              child: note,
                                            ),
                                          ),
                                        ),
                                        childWhenDragging: Opacity(
                                          opacity: .25,
                                          child: note,
                                        ),
                                        child: swipe,
                                      ),
                                      if (hovering && nestOn == id)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: Container(
                                              margin: const EdgeInsets.only(
                                                right: 6,
                                                bottom: 6,
                                              ),
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                border: Border.all(
                                                  color: tone.ink,
                                                  width: 3,
                                                ),
                                              ),
                                              child: Container(
                                                color: Fill.black,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                child: Text(
                                                  'Make it a step',
                                                  style: label(
                                                    color: Fill.lime,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (later.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    sliver: SliverToBoxAdapter(
                      child: InkWell(
                        onTap: () => setState(() => soon = !soon),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            border: Border.all(color: tone.hair, width: 2.5),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                soon
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                color: tone.ink,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Coming up · ${later.length}',
                                style: label(size: 15, color: tone.ink),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                // Dropped below the last note: it goes to the end.
                if (dragging != null && canDrag)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverToBoxAdapter(
                      child: DragTarget<String>(
                        onAcceptWithDetails: (d) => store.move(
                          l.id,
                          d.data,
                          after: shown.lastOrNull?['id'] as String?,
                        ),
                        builder: (context, over, _) => Container(
                          height: 56,
                          decoration: BoxDecoration(
                            color: over.isNotEmpty ? Fill.lime : null,
                            border: Border.all(color: tone.ink2, width: 2),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Move to the end',
                            style: label(
                              color: over.isNotEmpty ? Fill.black : tone.ink2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                  sliver: SliverList.list(
                    children: [
                      if (show == Show.open && waitingN > 0)
                        _NoMatch(
                          text:
                              '$waitingN repeating task${waitingN == 1 ? ' comes' : 's come'} back on ${waitingN == 1 ? 'its' : 'their'} day.',
                          action: 'Show',
                          onTap: () => setState(() => show = Show.all),
                        ),
                      if (l.tasks.isNotEmpty && shown.isEmpty && waitingN == 0)
                        _NoMatch(
                          text: 'No tasks here.',
                          action: 'Show all',
                          onTap: () => setState(() => show = Show.all),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            // While a note is held, the Bin is always within reach at the bottom (as the web keeps it in view).
            if (dragging != null)
              Positioned(
                left: 20,
                right: 20,
                bottom: 12,
                child: DragTarget<String>(
                  onAcceptWithDetails: (d) {
                    final t = flatten(l.tasks)
                        .where((x) => x['id'] == d.data)
                        .firstOrNull;
                    if (t != null) {
                      HapticFeedback.heavyImpact();
                      deleteTask(t);
                    }
                  },
                  builder: (context, over, _) => AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    height: over.isNotEmpty ? 92 : 76,
                    decoration: BoxDecoration(
                      color: over.isNotEmpty ? Fill.hot : tone.raise,
                      border: Border.all(
                        color: over.isNotEmpty ? Fill.black : tone.ink,
                        width: 2.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: tone.shadow,
                          offset: const Offset(5, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 30,
                          color: over.isNotEmpty ? Fill.black : tone.ink,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          over.isNotEmpty
                              ? 'Let go to delete'
                              : 'Drop here to delete',
                          style: label(
                            size: 17,
                            color: over.isNotEmpty ? Fill.black : tone.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// A fixed-height header that stays pinned at the top of the board.
class _Pinned extends SliverPersistentHeaderDelegate {
  _Pinned({required this.height, required this.child});
  final double height;
  final Widget child;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;
  @override
  bool shouldRebuild(_Pinned old) => true;
}

Widget _swipeBg(Color fill, IconData icon, String text, Alignment a) =>
    Container(
      margin: const EdgeInsets.only(right: 6, bottom: 6),
      color: fill,
      alignment: a,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Fill.black),
          const SizedBox(width: 8),
          Text(text, style: label(color: Fill.black)),
        ],
      ),
    );

class _NoMatch extends StatelessWidget {
  const _NoMatch({
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String text, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$text ', style: body(color: Tone.of(context).ink2)),
        GestureDetector(
          onTap: onTap,
          child: Text(
            action,
            style: label(color: Tone.of(context).ink)
                .copyWith(decoration: TextDecoration.underline),
          ),
        ),
      ],
    ),
  );
}

const _showIcon = {
  Show.open: LucideIcons.circle,
  Show.today: LucideIcons.sun,
  Show.late: LucideIcons.alarmClock,
  Show.done: LucideIcons.circleCheck,
  Show.undated: LucideIcons.calendarX,
  Show.all: LucideIcons.layers,
};

// One filter: an icon (its name for TalkBack), or a pill with the name when chosen.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.icon,
    required this.name,
    required this.on,
    required this.count,
    required this.onTap,
    this.hot = false,
  });
  final IconData icon;
  final String name;
  final bool on, hot;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Semantics(
      button: true,
      selected: on,
      label: count > 0 ? '$name, $count' : name,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 48,
            constraints: const BoxConstraints(minWidth: 48),
            padding: EdgeInsets.symmetric(horizontal: on ? 14 : 0),
            decoration: BoxDecoration(
              color: on ? Fill.lime : null,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: on ? Fill.black : t.hair, width: 2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  backgroundColor: hot ? Fill.hot : t.ink,
                  textColor: hot ? Fill.cream : t.ground,
                  child: Icon(icon, size: 20, color: on ? Fill.black : t.ink),
                ),
                if (on) ...[
                  const SizedBox(width: 8),
                  Text(name, style: label(size: 14.5, color: Fill.black)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _priName = {1: 'High', 2: 'Medium', 3: 'Low'};

// A main task as a sticky note: its id colour, a slight tilt, the box, the title, chips for what's stuck on (display
// only on a phone: tap the note to change them) and its steps, ticked right on the note.
class Note extends StatelessWidget {
  const Note({
    super.key,
    required this.task,
    required this.fill,
    required this.today,
    required this.nowMin,
    required this.onTick,
    required this.onOpen,
    this.onChip,
    this.tilt = 0,
    this.folded = false,
    this.onFold,
    this.listName,
    this.actions = const {},
  });
  final Task task;
  final Color fill;
  final String today;
  final int nowMin;
  final ValueChanged<String> onTick;
  final ValueChanged<String> onOpen;
  final ValueChanged<String>? onChip; // takes that detail off
  final int tilt;
  final bool folded;
  final VoidCallback? onFold;
  final String? listName; // where it lives, on views that mix lists
  final Map<CustomSemanticsAction, VoidCallback>
  actions; // TalkBack's actions menu

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final t = task;
    final done = isDone(t);
    final wait = waiting(t, today);
    final sub = subOf(t);
    final late = lateBy(t, today, nowMin);
    final due = t['due'] as String?;
    Widget chip(
      String text, {
      Color fill = Fill.cream,
      String? off,
      IconData? icon,
      bool dashed = false,
    }) => GestureDetector(
      onTap: off == null || onChip == null ? null : () => onChip!(off),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(
            color: Fill.black.withValues(alpha: dashed ? .5 : 1),
            width: 2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: Fill.black),
              const SizedBox(width: 4),
            ],
            Text(
              text,
              style: label(
                size: 13,
                color: Fill.black,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
    final chips = <Widget>[
      if (upcoming(t, today))
        chip(
          'Up next · ${relDue(due!, today)}',
          fill: Fill.cream.withValues(alpha: .7),
          dashed: true,
        ),
      if (doneToday(t, today))
        chip(
          'Done for today',
          fill: Fill.cream.withValues(alpha: .7),
          dashed: true,
        ),
      if (sub.isNotEmpty)
        GestureDetector(
          onTap: onFold,
          child: chip(
            '${sub.where(isDone).length}/${sub.length}',
            icon: folded
                ? Icons.chevron_right_rounded
                : Icons.expand_more_rounded,
          ),
        ),
      if (t['rep'] != null)
        chip(
          repeatLabel(t['rep'] as String),
          icon: LucideIcons.repeat,
          off: 'rep',
        ),
      if (t['pri'] is int && _priName[t['pri']] != null)
        chip(_priName[t['pri']]!, fill: priFill[t['pri']]!, off: 'pri'),
      if (t['effort'] != null)
        chip(
          (t['effort'] as String).toUpperCase(),
          icon: LucideIcons.dumbbell,
          off: 'effort',
        ),
      if (t['est'] is num)
        chip(fmtMinutes(t['est'] as num), icon: LucideIcons.timer, off: 'est'),
      if (due != null && !upcoming(t, today))
        chip(
          '${late != null && due == today ? lateLabel(late) : relDue(due, today)}',
          fill: !done && late != null ? Fill.hot : Fill.butter,
          icon: Icons.event_rounded,
          off: 'due',
        ),
      if (((t['note'] as String?) ?? '').trim().isNotEmpty)
        chip('', icon: LucideIcons.alignLeft),
    ];
    final card = Container(
      margin: const EdgeInsets.only(right: 6, bottom: 6),
      decoration: BoxDecoration(
        color: done ? Color.lerp(fill, tone.ground, .55) : fill,
        border: Border.all(color: Fill.black, width: 2.5),
        boxShadow: [BoxShadow(color: tone.shadow, offset: const Offset(6, 6))],
      ),
      child: Opacity(
        opacity: wait ? .55 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => onOpen(t['id'] as String),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TickBox(
                      done: done,
                      onFill: true,
                      locked: wait,
                      onTap: () => onTick(t['id'] as String),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (listName != null)
                              Text(
                                listName!,
                                style: label(
                                  size: 12.5,
                                  color: Fill.black.withValues(alpha: .6),
                                ),
                              ),
                            Text(
                              t['title'] as String? ?? '',
                              style:
                                  body(
                                    size: 18,
                                    weight: FontWeight.w700,
                                    color: Fill.black,
                                    height: 1.25,
                                  ).copyWith(
                                    decoration: done
                                        ? TextDecoration.lineThrough
                                        : null,
                                    decorationThickness: 2.5,
                                    decorationColor: Fill.black,
                                  ),
                            ),
                            if (chips.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(spacing: 6, runSpacing: 6, children: chips),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (sub.isNotEmpty && !folded)
                Padding(
                  padding: const EdgeInsets.only(left: 44, top: 4),
                  child: Column(
                    children: [
                      for (final s in sub)
                        InkWell(
                          onTap: () => onOpen(s['id'] as String),
                          child: Row(
                            children: [
                              TickBox(
                                done: isDone(s),
                                onFill: true,
                                size: 22,
                                onTap: () => onTick(s['id'] as String),
                              ),
                              Expanded(
                                child: Text(
                                  s['title'] as String? ?? '',
                                  style:
                                      body(
                                        size: 15.5,
                                        weight: FontWeight.w600,
                                        color: Fill.black,
                                      ).copyWith(
                                        decoration: isDone(s)
                                            ? TextDecoration.lineThrough
                                            : null,
                                        decorationColor: Fill.black,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    // One sentence for TalkBack: the title, whether it's done, and what's stuck on it.
    final said = [
      t['title'],
      done ? 'Done' : (wait ? 'Comes back ${relDue(due!, today)}' : 'Not done'),
      if (due != null)
        late != null && !done
            ? relDue(due, today)
            : 'Due ${relDue(due, today)}',
      if (t['pri'] is int && _priName[t['pri']] != null)
        '${_priName[t['pri']]} priority',
      if (t['est'] is num) fmtMinutes(t['est'] as num),
      if (t['rep'] != null) repeatLabel(t['rep'] as String),
      if (sub.isNotEmpty)
        '${sub.length} steps, ${sub.where(isDone).length} done',
      if (listName != null) 'in $listName',
    ].join('. ');
    // Notes sit slightly askew, alternating, as on the web's board.
    return Semantics(
      label: said,
      button: true,
      onTap: () => onOpen(t['id'] as String),
      customSemanticsActions: actions,
      child: Transform.rotate(angle: tilt * 0.012, child: card),
    );
  }
}
