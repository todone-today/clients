// The other places from the web's sidebar: Brainstorm, All lists and the Bin; and Search.
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'goals.dart' show isGoal, isReward;
import 'icons.dart';
import 'store.dart';
import 'task_panel.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

// ── Brainstorm: loose ideas, until one is ready to be a task in a list ──
class BrainstormPage extends StatefulWidget {
  const BrainstormPage({super.key, required this.store});
  final Store store;
  @override
  State<BrainstormPage> createState() => _BrainstormPageState();
}

class _BrainstormPageState extends State<BrainstormPage> {
  Store get store => widget.store;
  final draft = TextEditingController();
  bool armed = false;

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  // Pasted lines become one idea each, without list marks ("- ", "* ", "1. ", "- [ ] ").
  void add() {
    final lines = draft.text
        .split(RegExp(r'\r?\n'))
        .map(
          (l) => l
              .replaceFirst(
                RegExp(r'^\s*(?:[-*•]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+)'),
                '',
              )
              .trim(),
        )
        .where((l) => l.isNotEmpty)
        .map((l) => l.length > 500 ? l.substring(0, 500) : l)
        .toList();
    store.addIdeas(lines);
    draft.clear();
  }

  Future<void> toList(Task idea) async {
    final lists = store.lists;
    if (lists.isEmpty) {
      return say(context, 'Make a list first: ideas become tasks in a list.');
    }
    final id = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text(
              'MAKE IT A TASK IN…',
              style: display(26, color: Tone.of(ctx).ink),
            ),
            const SizedBox(height: 10),
            for (final l in lists)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ListBadge(icon: listIcon(l.id, l.name, l.icon), fill: listColor(l.id)),
                title: Text(
                  l.name.toUpperCase(),
                  style: label(size: 16, color: Tone.of(ctx).ink),
                ),
                onTap: () => Navigator.pop(ctx, l.id),
              ),
          ],
        ),
      ),
    );
    if (id == null) return;
    await store.ideaToTask(idea['id'] as String, id);
    if (mounted) {
      say(context, '“${idea['title']}” is a task in ${store.byId(id)?.name}.');
    }
  }

  Future<void> remove(List<Task> ideas, List<String> ids) async {
    final b = store.ideas;
    if (b == null) return;
    final before = b.tasks;
    await store.setTasks(
      b.id,
      (ts) => ts.where((t) => !ids.contains(t['id'])).toList(),
    );
    if (mounted) {
      undoBar(
        context,
        ids.length > 1
            ? 'Deleted ${ids.length} ideas.'
            : 'Deleted “${ideas.firstWhere((t) => t['id'] == ids.first)['title']}”.',
        () => store.setTasks(b.id, (_) => before),
        binned: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final b = store.ideas;
        final ideas = b?.tasks ?? const <Task>[];
        final sorted = [...ideas.map((t) => t['id'] as String)]..sort();
        Color fill(String id) =>
            Fill.palette[sorted.indexOf(id) % Fill.palette.length];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('BRAINSTORM', style: display(50, color: tone.ink)),
                      const SizedBox(height: 8),
                      Text(
                        'Dump anything here, half-formed is fine. When one is ready, make it a task in a list.',
                        style: body(color: tone.ink2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (ideas.isNotEmpty)
                  Tile(
                    fill: Fill.butter,
                    label: 'Brainstorm options',
                    onTap: () async {
                      final v = await showModalBottomSheet<bool>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child: ListTile(
                            minVerticalPadding: 16,
                            leading: const Icon(
                              LucideIcons.trash2,
                              color: Fill.hot,
                            ),
                            title: Text(
                              'Clear all ${ideas.length} ideas…',
                              style: label(size: 16, color: Fill.hot),
                            ),
                            subtitle: Text(
                              'Undo brings them back',
                              style: body(size: 13, color: tone.ink2),
                            ),
                            onTap: () => Navigator.pop(ctx, true),
                          ),
                        ),
                      );
                      if (v == true)
                        remove(ideas, [
                          for (final t in ideas) t['id'] as String,
                        ]);
                    },
                    child: const Icon(LucideIcons.ellipsis),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (ideas.isEmpty) ...[
              Text('NO IDEAS YET.', style: display(40, color: tone.ink)),
              const SizedBox(height: 8),
              Text(
                'Tap + below to add one, or paste a few lines: each becomes a card.',
                style: body(color: tone.ink2),
              ),
            ] else
              for (final (i, t) in ideas.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Dismissible(
                    key: ValueKey('idea-${t['id']}'),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: Fill.hot,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: Fill.black,
                      ),
                    ),
                    onDismissed: (_) => remove(ideas, [t['id'] as String]),
                    child: Transform.rotate(
                      angle: (i.isEven ? -1 : 1) * .012,
                      child: GestureDetector(
                        onTap: () => openTask(
                          context,
                          store,
                          b!.id,
                          t['id'] as String,
                          fill: fill(t['id'] as String),
                        ),
                        child: Sticker(
                          fill: fill(t['id'] as String),
                          padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t['title'] as String,
                                style: body(
                                  size: 17.5,
                                  weight: FontWeight.w700,
                                  color: Fill.black,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    backgroundColor: Fill.black,
                                    foregroundColor: Fill.cream,
                                    shape: const RoundedRectangleBorder(),
                                  ),
                                  onPressed: () => toList(t),
                                  icon: const Icon(
                                    LucideIcons.arrowRight,
                                    size: 16,
                                  ),
                                  label: Text(
                                    'Make it a task',
                                    style: label(size: 13.5, color: Fill.cream),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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

// ── All lists: a sticker per list with its open tasks, to tick off or open where they live ──
class AllListsPage extends StatelessWidget {
  const AllListsPage({super.key, required this.store, required this.onOpen});
  final Store store;
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final today = todayISO();
        int left(TodoList l) =>
            l.tasks.where((t) => !isDone(t) && !waiting(t, today)).length;
        final lists = store.lists;
        final open = lists.fold(0, (n, l) => n + left(l));
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Text('ALL LISTS', style: display(52, color: tone.ink)),
            const SizedBox(height: 8),
            Text(
              '$open open across ${lists.length} list${lists.length == 1 ? '' : 's'}',
              style: body(size: 17, weight: FontWeight.w700, color: tone.ink),
            ),
            const SizedBox(height: 16),
            for (final l in lists)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Sticker(
                  fill: listColor(l.id),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () => onOpen(l.id),
                        child: Row(
                          children: [
                            Icon(
                              listIcon(l.id, l.name, l.icon),
                              size: 18,
                              color: Fill.black,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l.name.toUpperCase(),
                                style: label(size: 17, color: Fill.black),
                              ),
                            ),
                            Text(
                              '${left(l)}',
                              style: label(size: 17, color: Fill.black),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: Fill.black,
                            ),
                          ],
                        ),
                      ),
                      for (final t in l.tasks.where((t) => !isDone(t)))
                        InkWell(
                          onTap: () => openTask(
                            context,
                            store,
                            l.id,
                            t['id'] as String,
                            fill: listColor(l.id),
                          ),
                          child: Row(
                            children: [
                              TickBox(
                                done: false,
                                onFill: true,
                                size: 20,
                                locked: waiting(t, today),
                                onTap: () =>
                                    store.toggle(l.id, t['id'] as String),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t['title'] as String,
                                      style: body(
                                        size: 15,
                                        weight: FontWeight.w600,
                                        color: Fill.black,
                                      ),
                                    ),
                                    if (t['due'] != null || subOf(t).isNotEmpty)
                                      Text(
                                        [
                                          if (t['due'] != null)
                                            relDue(t['due'] as String, today),
                                          if (subOf(t).isNotEmpty)
                                            '${subOf(t).where(isDone).length}/${subOf(t).length} steps',
                                        ].join(' · '),
                                        style: body(
                                          size: 12.5,
                                          weight: FontWeight.w600,
                                          color:
                                              (t['due'] as String?)?.compareTo(
                                                    today,
                                                  ) ==
                                                  -1
                                              ? Fill.hot
                                              : Fill.black.withValues(
                                                  alpha: .65,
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
          ],
        );
      },
    );
  }
}

// ── The Bin: deleted tasks wait 7 days, each with Restore; empty it for good (asked twice) ──
class BinPage extends StatefulWidget {
  const BinPage({super.key, required this.store, this.fallback});
  final Store store;
  final String? fallback;
  @override
  State<BinPage> createState() => _BinPageState();
}

class _BinPageState extends State<BinPage> {
  bool armed = false;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = store.binned;
        final now = DateTime.now().millisecondsSinceEpoch;
        String left(Task t) {
          final d = (((t['binnedAt'] as num) + Store.week - now) / 86400000)
              .ceil()
              .clamp(0, 7);
          return d <= 1 ? 'goes today' : '$d days left';
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('BIN', style: display(56, color: tone.ink)),
                      const SizedBox(height: 8),
                      Text(
                        items.isEmpty
                            ? 'Empty.'
                            : '${items.length} deleted task${items.length == 1 ? '' : 's'}, kept 7 days.',
                        style: body(
                          size: 17,
                          weight: FontWeight.w700,
                          color: tone.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty)
                  Tile(
                    fill: Fill.butter,
                    label: 'Bin options',
                    onTap: () async {
                      final v = await showModalBottomSheet<bool>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child: ListTile(
                            minVerticalPadding: 16,
                            leading: const Icon(
                              LucideIcons.trash2,
                              color: Fill.hot,
                            ),
                            title: Text(
                              'Empty the Bin…',
                              style: label(size: 16, color: Fill.hot),
                            ),
                            onTap: () => Navigator.pop(ctx, true),
                          ),
                        ),
                      );
                      // It can't be undone, so this is the one place that asks.
                      if (v == true &&
                          context.mounted &&
                          await ask(
                            context,
                            title:
                                'Delete ${items.length} task${items.length == 1 ? '' : 's'} for good?',
                            text: "Nothing comes back after this.",
                            yes: 'Delete for good',
                          )) {
                        store.emptyBin();
                      }
                    },
                    child: const Icon(LucideIcons.ellipsis),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Column(
                  children: [
                    Icon(LucideIcons.trash2, size: 48, color: tone.ink2),
                    const SizedBox(height: 12),
                    Text(
                      "Swipe a task left to delete it. It waits here for 7 days in case you change your mind.",
                      textAlign: TextAlign.center,
                      style: body(color: tone.ink2),
                    ),
                  ],
                ),
              )
            else
              for (final (i, t) in items.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Transform.rotate(
                    angle: (i.isEven ? -1 : 1) * .012,
                    child: Sticker(
                      fill: Fill.palette[i % 5],
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t['title'] as String,
                                  style: body(
                                    size: 17,
                                    weight: FontWeight.w700,
                                    color: Fill.black,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    Tag('${t['fromName'] ?? 'A list'}'),
                                    Tag(left(t)),
                                    if (subOf(t).isNotEmpty)
                                      Tag(
                                        '${subOf(t).length} step${subOf(t).length == 1 ? '' : 's'}',
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Restore to ${t['fromName']}',
                            style: IconButton.styleFrom(
                              backgroundColor: Fill.cream,
                              shape: const RoundedRectangleBorder(
                                side: keyline,
                              ),
                            ),
                            icon: const Icon(
                              LucideIcons.rotateCcw,
                              color: Fill.black,
                            ),
                            onPressed: () => store.restore(
                              t['id'] as String,
                              widget.fallback ?? store.lists.firstOrNull?.id,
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

// ── Search: every task and idea, by words in its title, steps or description ──
Future<void> openSearch(
  BuildContext context,
  Store store,
  void Function(String listId, String? taskId) onOpen,
) => showSearch(context: context, delegate: _Search(store, onOpen));

class _Search extends SearchDelegate<void> {
  _Search(this.store, this.onOpen)
    : super(searchFieldLabel: 'Search all tasks');
  final Store store;
  final void Function(String listId, String? taskId) onOpen;

  @override
  ThemeData appBarTheme(BuildContext context) {
    // The app's own look: its ground, ink and a hairline under the search field.
    final t = Theme.of(context);
    final tone = Tone.of(context);
    return t.copyWith(
      appBarTheme: t.appBarTheme.copyWith(
        backgroundColor: tone.ground,
        foregroundColor: tone.ink,
        shape: Border(bottom: BorderSide(color: tone.hair, width: 2)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: InputBorder.none,
        filled: false,
        hintStyle: body(color: tone.ink2),
      ),
      textTheme: t.textTheme.copyWith(
        titleLarge: body(size: 18, color: tone.ink),
      ),
    );
  }

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        icon: const Icon(Icons.close_rounded),
        onPressed: () => query = '',
      ),
  ];
  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back_rounded),
    onPressed: () => close(context, null),
  );
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final tone = Tone.of(context);
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          'Type to find tasks, lists, ideas, goals, rewards and the Bin.',
          style: body(color: tone.ink2),
        ),
      );
    }
    final hits = <(TodoList, Task, Task?)>[];
    bool has(String text) => words.every(text.toLowerCase().contains);
    // Lists by name, then goals (and their why) and rewards: picking one opens its page.
    final named = store.lists.where((l) => has(l.name)).toList();
    final g = store.goalsList;
    final kept = [
      for (final i in store.items)
        if ((isGoal(i) || isReward(i)) &&
            has('${i['title']} ${i['why'] ?? ''}'))
          i,
    ];
    for (final l in [
      ...store.lists,
      if (store.ideas != null) store.ideas!,
      if (store.bin != null) store.bin!,
    ]) {
      for (final t in l.tasks) {
        for (final x in [t, ...subOf(t)]) {
          final text = '${x['title']} ${x['note'] ?? ''}'.toLowerCase();
          if (words.every(text.contains)) {
            hits.add((l, x, identical(x, t) ? null : t));
          }
        }
      }
    }
    if (hits.isEmpty && named.isEmpty && kept.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text('Nothing matches “$query”.', style: body(color: tone.ink2)),
      );
    }
    final today = todayISO();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final l in named)
          ListTile(
            leading: ListBadge(icon: listIcon(l.id, l.name, l.icon), fill: listColor(l.id)),
            title: Text(
              l.name.toUpperCase(),
              style: label(size: 15, color: tone.ink),
            ),
            subtitle: Text(
              'List · ${countOf(l.tasks, today).open} open',
              style: body(size: 13, color: tone.ink2),
            ),
            onTap: () {
              close(context, null);
              onOpen(l.id, null);
            },
          ),
        for (final i in kept)
          ListTile(
            leading: Icon(
              isGoal(i) ? LucideIcons.target : LucideIcons.gift,
              color: isGoal(i) ? Fill.lime : Fill.pink,
            ),
            title: Text(
              i['title'] as String? ?? '',
              style: body(weight: FontWeight.w600, color: tone.ink),
            ),
            subtitle: Text(
              isGoal(i) ? 'Goal' : 'Reward',
              style: body(size: 13, color: tone.ink2),
            ),
            onTap: () {
              close(context, null);
              onOpen(g!.id, isGoal(i) ? 'goals' : 'rewards');
            },
          ),
        for (final (l, t, parent) in hits.take(100))
          ListTile(
            leading: ListBadge(
              icon: l.kind == 'ideas'
                  ? LucideIcons.lightbulb
                  : l.kind == 'bin'
                  ? LucideIcons.trash2
                  : listIcon(l.id, l.name, l.icon),
              fill: l.kind == 'ideas' ? Fill.pink : l.kind == 'bin' ? Fill.cream : listColor(l.id),
            ),
            title: Text(
              t['title'] as String,
              style: body(weight: FontWeight.w600, color: tone.ink).copyWith(
                decoration: isDone(t) ? TextDecoration.lineThrough : null,
              ),
            ),
            subtitle: Text(
              [
                l.kind == 'ideas'
                    ? 'Brainstorm'
                    : l.kind == 'bin'
                    ? 'In the Bin'
                    : l.name.toUpperCase(),
                if (parent != null) 'step of ${parent['title']}',
                if (t['due'] != null) relDue(t['due'] as String, today),
              ].join(' · '),
              style: body(size: 13, color: tone.ink2),
            ),
            onTap: () {
              close(context, null);
              onOpen(l.id, t['id'] as String);
            },
          ),
      ],
    );
  }
}
