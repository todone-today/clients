// Your lists, decrypted on the phone. Every change is a function of the list, saved encrypted with the version it
// was made on; if the web (or another phone) saved first, the change is re-applied to that newer copy, so nobody's
// edit is lost. Changes need a connection for now: one that can't be saved is undone and you're told.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'crypto.dart' as c;
import 'goals.dart';
import 'session.dart';
import 'tasks.dart';

class TodoList {
  TodoList({
    required this.id,
    required this.version,
    required this.name,
    required this.tasks,
    this.kind,
    this.position,
    this.icon,
    this.plain = false,
    this.updated = 0,
  });
  final String id;
  int version;
  String name;
  List<Task> tasks;
  final String? kind; // null: a list; "ideas": Brainstorm; "bin"; "goals"
  final num? position;
  String? icon;
  final bool plain; // end-to-end encryption switched off on the web
  int updated;

  TodoList copy({bool? plain}) => TodoList(
    id: id,
    version: version,
    name: name,
    tasks: tasks,
    kind: kind,
    position: position,
    icon: icon,
    plain: plain ?? this.plain,
    updated: updated,
  );
}

class Store extends ChangeNotifier {
  Store(this.session);
  final Session session;
  List<TodoList> all = [];
  bool loading = false;
  String? error;
  // No connection right now (the last call couldn't reach the server). Shown as a calm status bar, not an error.
  bool offline = false;
  final _queues = <String, Future<void>>{};
  int _saving = 0;

  Api get _api => session.api;

  // Lists in the web's order: never-dragged ones first, newest first; dragged ones by position.
  List<TodoList> get lists {
    final ls = all.where((l) => l.kind == null).toList();
    ls.sort((a, b) {
      if (a.position == null || b.position == null) {
        final p = (a.position == null ? 0 : 1) - (b.position == null ? 0 : 1);
        return p != 0 ? p : b.updated - a.updated;
      }
      return a.position!.compareTo(b.position!);
    });
    return ls;
  }

  TodoList? byId(String id) => all.where((l) => l.id == id).firstOrNull;
  TodoList? get ideas => all.where((l) => l.kind == 'ideas').firstOrNull;

  Future<File> _cacheFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/lists-${session.userId}.json',
  );

  // Opens instantly from what was last fetched (still encrypted on disk), then refreshes from the server.
  Future<void> start() async {
    try {
      final f = await _cacheFile();
      if (await f.exists()) {
        all = await _decryptAll(jsonDecode(await f.readAsString()) as List);
      }
      notifyListeners();
    } catch (_) {}
    await refresh();
  }

  // `quiet`: a background sync (every 20 s, on return to the app): no spinner, and a failed one says nothing.
  Future<void> refresh({bool quiet = false}) async {
    if (session.accountKey == null || (quiet && _saving > 0)) {
      return; // never under a change still saving
    }
    if (!quiet) {
      loading = true;
      notifyListeners();
    }
    try {
      final raw = await _api.call('GET', '/lists') as List;
      all = await _decryptAll(raw);
      error = null;
      offline = false;
      // A brand-new account (nothing on the server at all): a ready "My tasks" list to start in, as on the web.
      if (raw.isEmpty) unawaited(addList('My tasks'));
      unawaited(_reconcile());
      unawaited(_cacheFile().then((f) => f.writeAsString(jsonEncode(raw))));
    } on ApiError catch (e) {
      offline = e.status == null; // no status: the server wasn't reached
      if (!quiet && !offline) error = e.message;
      if (e.status == 401) await session.signOut();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<List<TodoList>> _decryptAll(List raw) async {
    final out = <TodoList>[];
    for (final r in raw.cast<Map>()) {
      final l = await _decrypt(r);
      if (l != null) out.add(l);
    }
    return out;
  }

  Future<TodoList?> _decrypt(Map r) async {
    final id = r['id'] as String;
    var name = r['name'] as String? ?? '';
    var tasks = r['tasks'] as List? ?? const [];
    String? icon = r['icon'] as String?;
    final data = r['data'] as String?;
    if (data != null) {
      try {
        final d = await c.decryptList(session.accountKey!, id, data);
        name = d['name'] as String? ?? '';
        tasks = d['tasks'] as List? ?? const [];
        icon = d['icon'] as String?;
      } catch (_) {
        return null; // not openable with this key (e.g. a team list): left out, never overwritten
      }
    }
    return TodoList(
      id: id,
      version: (r['version'] as num).toInt(),
      name: name,
      // Tasks have a day, never a time (web, since 24 Nov): an older task's time is dropped here, and gone once saved.
      // Goals, ideas and the bin keep their items as they are (a goal's log `at` is a timestamp).
      tasks: _deep(tasks, untimed: r['kind'] == null || r['kind'] == 'list'),
      kind: r['kind'] as String?,
      position: r['position'] as num?,
      icon: icon,
      plain: data == null,
      updated: (r['updated'] as num?)?.toInt() ?? 0,
    );
  }

  static List<Task> _deep(List ts, {bool untimed = false}) => [
    for (final t in ts.cast<Map>())
      {
        ...t.cast<String, dynamic>(),
        'sub': _deep((t['sub'] as List?) ?? const [], untimed: untimed),
      }..removeWhere((k, _) => untimed && k == 'at'),
  ];

  Future<Map<String, Object?>> _body(TodoList l) async {
    final content = {
      'name': l.name,
      // Every way in (Ask todone, older data) saves day-only tasks on lists.
      'tasks': l.kind == null ? _deep(l.tasks, untimed: true) : l.tasks,
      if (l.icon != null) 'icon': l.icon,
    };
    return l.plain
        ? content
        : {'data': await c.encryptList(session.accountKey!, l.id, content)};
  }

  // Changes a list. `f` gets a copy and returns the changed copy (or null to leave it).
  Future<void> change(String id, TodoList? Function(TodoList) f) {
    final before = byId(id);
    if (before == null) return Future.value();
    final shown = f(before.copy());
    if (shown == null) return Future.value();
    _replace(shown);
    _saving++;
    final run = (_queues[id] ?? Future.value())
        .then((_) => _save(id, f, before))
        .catchError((_) {})
        .whenComplete(() => _saving--);
    _queues[id] = run;
    return run;
  }

  Future<void> _save(
    String id,
    TodoList? Function(TodoList) f,
    TodoList before,
  ) async {
    var base = before;
    for (var attempt = 0; attempt < 3; attempt++) {
      final next = f(base.copy());
      if (next == null) return;
      try {
        final r = await _api.call('PUT', '/lists/$id', {
          'version': base.version,
          ...await _body(next),
        }) as Map;
        final stored = r['list'] as Map?;
        if (stored == null) {
          all.removeWhere((l) => l.id == id); // deleted elsewhere
          notifyListeners();
          return;
        }
        final server = await _decrypt(stored);
        if (server == null) return;
        offline = false;
        if (r['ok'] == true) {
          _replace(server);
          if (server.kind != 'goals') unawaited(_reconcile());
          return;
        }
        base = server; // someone saved first: apply the change again to theirs
      } on ApiError catch (e) {
        _replace(before);
        offline = e.status == null;
        error = offline
            ? "You're offline, so that wasn't saved. Try again when you're back."
            : "Couldn't save: ${e.message}";
        notifyListeners();
        return;
      }
    }
  }

  void _replace(TodoList l) {
    final i = all.indexWhere((x) => x.id == l.id);
    if (i >= 0) {
      all[i] = l;
    } else {
      all.add(l);
    }
    notifyListeners();
  }

  Future<String?> addList(
    String name, {
    String? kind,
    List<Task> tasks = const [],
  }) async {
    final id = uid(12) + uid(12);
    final l = TodoList(
      id: id,
      version: 0,
      name: name.trim(),
      tasks: tasks,
      kind: kind,
      updated: DateTime.now().millisecondsSinceEpoch,
    );
    _replace(l);
    try {
      final r = await _api.call('POST', '/lists', {
        'id': id,
        'kind': kind ?? 'list',
        ...await _body(l),
      }) as Map;
      final server = await _decrypt(r);
      if (server != null) _replace(server);
      return id;
    } on ApiError catch (e) {
      all.removeWhere((x) => x.id == id);
      error = "Couldn't make the list: ${e.message}";
      notifyListeners();
      return null;
    }
  }

  Future<void> renameList(String id, String name) =>
      change(id, (l) => l..name = name.trim());

  Future<void> deleteList(String id) async {
    final before = byId(id);
    all.removeWhere((l) => l.id == id);
    notifyListeners();
    try {
      await _api.call('DELETE', '/lists/$id');
    } on ApiError catch (e) {
      if (before != null) _replace(before);
      error = "Couldn't delete: ${e.message}";
      notifyListeners();
    }
  }

  // ── Tasks ──
  String? get me => session.userId;

  Future<void> setTasks(String listId, List<Task> Function(List<Task>) f) =>
      change(listId, (l) => l..tasks = f(l.tasks));

  // New tasks go first, as on the web.
  Future<void> addTask(
    String listId,
    String title, {
    Map<String, dynamic> extra = const {},
  }) => title.trim().isEmpty
      ? Future.value()
      : setTasks(
          listId,
          (ts) => [
            {...newTask(title), ...extra},
            ...ts,
          ],
        );
  Future<void> addStep(String listId, String taskId, String title) =>
      title.trim().isEmpty
      ? Future.value()
      : setTasks(
          listId,
          (ts) => edit(
            ts,
            taskId,
            (t) => {
              ...t,
              'sub': [...subOf(t), newTask(title)],
            },
          ),
        );
  Future<void> toggle(String listId, String taskId) =>
      setTasks(listId, (ts) => tick(ts, taskId, todayISO(), me));
  Future<void> editTask(String listId, String taskId, Task Function(Task) f) =>
      setTasks(listId, (ts) => edit(ts, taskId, f));

  // Moves a top-level task before another (or, with no `before`, right after `after`), by id, so it lands right
  // even if the list changed on the web meanwhile.
  Future<void> move(
    String listId,
    String id, {
    String? before,
    String? after,
  }) => change(listId, (l) {
    final ts = [...l.tasks];
    final i = ts.indexWhere((t) => t['id'] == id);
    if (i < 0) return null;
    final t = ts.removeAt(i);
    final b = before == null ? -1 : ts.indexWhere((x) => x['id'] == before);
    final a = after == null ? -1 : ts.indexWhere((x) => x['id'] == after);
    ts.insert(b >= 0 ? b : (a >= 0 ? a + 1 : ts.length), t);
    return l..tasks = ts;
  });

  // Tasks to another list (steps come along), at its end.
  Future<void> moveToList(String fromId, String toId, List<String> ids) async {
    final taken = <Task>[];
    await change(fromId, (l) {
      var rest = l.tasks;
      taken.clear();
      for (final id in ids) {
        final (r, t) = take(rest, id);
        rest = r;
        if (t != null) taken.add(t);
      }
      return taken.isEmpty ? null : (l..tasks = rest);
    });
    if (taken.isNotEmpty) await setTasks(toId, (ts) => [...ts, ...taken]);
  }

  // ── The Bin: deleted tasks wait 7 days in the workspace's "bin" list, with where they came from ──
  static const week = 7 * 86400000;
  TodoList? get bin => all.where((l) => l.kind == 'bin').firstOrNull;
  List<Task> fresh(List<Task> ts) => ts
      .where(
        (t) =>
            ((t['binnedAt'] as num?) ?? 0) >
            DateTime.now().millisecondsSinceEpoch - week,
      )
      .toList();
  List<Task> get binned => fresh(bin?.tasks ?? const []);

  // Deletes tasks (by id, steps too) from a list; they go to the Bin. Returns the list as it was, for Undo.
  Future<List<Task>?> deleteTasks(String listId, List<String> ids) async {
    final from = byId(listId);
    if (from == null) return null;
    final before = from.tasks;
    final gone = flatten(before).where((t) => ids.contains(t['id'])).toList();
    if (gone.isEmpty) return null;
    // A step whose parent goes too travels inside it.
    final inside = {for (final t in gone) ...subOf(t).map((x) => x['id'])};
    final top = gone.where((t) => !inside.contains(t['id'])).toList();
    await setTasks(listId, (ts) {
      var rest = ts;
      for (final id in ids) {
        rest = take(rest, id).$1;
      }
      return rest;
    });
    await toBin(top, from);
    return before;
  }

  Future<void> toBin(List<Task> tasks, TodoList from) async {
    if (tasks.isEmpty) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    final entries = [
      for (final t in tasks)
        {...t, 'binnedAt': at, 'from': from.id, 'fromName': from.name},
    ];
    final b = bin;
    if (b == null) {
      await addList('Bin', kind: 'bin', tasks: entries);
    } else {
      await change(b.id, (l) => l..tasks = [...entries, ...fresh(l.tasks)]);
    }
  }

  // Undo: the list as it was, and those tasks out of the Bin again.
  Future<void> undoDelete(
    String listId,
    List<Task> before,
    List<String> ids,
  ) async {
    await setTasks(listId, (_) => before);
    final b = bin;
    if (b != null) {
      await change(
        b.id,
        (l) => l..tasks = l.tasks.where((t) => !ids.contains(t['id'])).toList(),
      );
    }
  }

  // A binned task back at the end of its list (or `fallback` if that list is gone).
  Future<void> restore(String id, String? fallback) async {
    final b = bin;
    final t = b?.tasks.where((x) => x['id'] == id).firstOrNull;
    if (b == null || t == null) return;
    final to = byId(t['from'] as String? ?? '') != null
        ? t['from'] as String
        : fallback;
    if (to == null) return;
    await change(
      b.id,
      (l) => l..tasks = l.tasks.where((x) => x['id'] != id).toList(),
    );
    final clean = {
      ...t,
    }..removeWhere((k, _) => k == 'binnedAt' || k == 'from' || k == 'fromName');
    await setTasks(to, (ts) => [...ts, clean]);
  }

  Future<void> emptyBin() async {
    final b = bin;
    if (b != null) await change(b.id, (l) => l..tasks = []);
  }

  // ── Brainstorm ──
  Future<void> addIdeas(List<String> titles) async {
    final more = [
      for (final x in titles)
        if (x.trim().isNotEmpty) newTask(x),
    ];
    if (more.isEmpty) return;
    final b = ideas;
    if (b == null) {
      await addList('Brainstorm', kind: 'ideas', tasks: more);
    } else {
      await setTasks(b.id, (ts) => [...more, ...ts]);
    }
  }

  // An idea becomes a task at the end of a list, keeping what it has.
  Future<void> ideaToTask(String ideaId, String listId) async {
    final b = ideas;
    final idea = b?.tasks.where((t) => t['id'] == ideaId).firstOrNull;
    if (b == null || idea == null) return;
    await setTasks(b.id, (ts) => ts.where((t) => t['id'] != ideaId).toList());
    final task = {
      ...idea,
      'id': uid(),
      'done': false,
      'created': DateTime.now().millisecondsSinceEpoch,
      'sub': [
        for (final x in subOf(idea)) {...x, 'id': uid(), 'done': false},
      ],
    };
    await setTasks(listId, (ts) => [...ts, task]);
  }

  // A task (and its steps) back to Brainstorm as ideas.
  Future<void> taskToIdeas(String listId, String taskId) async {
    Task? t;
    await change(listId, (l) {
      final (rest, x) = take(l.tasks, taskId);
      t = x;
      return x == null ? null : (l..tasks = rest);
    });
    if (t != null) {
      await addIdeas([
        for (final x in flatten([t!])) x['title'] as String,
      ]);
    }
  }

  // ── List settings ──
  Future<void> setIcon(String id, String icon) =>
      change(id, (l) => l..icon = icon);
  // Switching end-to-end encryption off stores the list readable (integrations, feeds and links can use it).
  Future<void> setPlain(String id, bool plain) =>
      change(id, (l) => l.copy(plain: plain));

  // ── Goals, rewards and XP: the workspace's one "goals" list ──
  TodoList? get goalsList => all.where((l) => l.kind == 'goals').firstOrNull;
  List<Item> get items => (goalsList?.tasks ?? const []).cast<Item>();
  List<Item> get goals => items.where(isGoal).toList();
  List<Item> get rewards => items.where(isReward).toList();
  int get xp => balance(items, me);
  List<Task> get allTasks => [for (final l in lists) ...l.tasks];

  Future<void> changeGoals(List<Item> Function(List<Item>) f) async {
    final g = goalsList;
    if (g != null) {
      return change(
        g.id,
        (l) => l..tasks = f(l.tasks.cast<Item>()).cast<Task>(),
      );
    }
    final made = f([]);
    if (made.isNotEmpty) {
      await addList('Goals', kind: 'goals', tasks: made.cast<Task>());
    }
  }

  // Finished tasks earn a win in the XP log and unticked ones lose it: one place, after any change, so every way a
  // task gets ticked counts. An unchanged log isn't saved.
  bool _reconciling = false;
  Future<void> _reconcile() async {
    if (_reconciling || session.accountKey == null) return;
    final tasks = allTasks;
    if (identical(reconcile(items, tasks, todayISO(), me), items)) return;
    _reconciling = true;
    try {
      await changeGoals((xs) => fold(reconcile(xs, tasks, todayISO(), me)));
    } finally {
      _reconciling = false;
    }
  }
}
