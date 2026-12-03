// Ask todone (web AiImport.tsx + lib/askBoard.ts): type or say what you need, and the AI suggests tasks in your
// lists, changes to tasks you have, goals and rewards, to review before anything is added. If it needs to read a list
// first it asks, and nothing is read without a yes. It can ask questions back, once. From Brainstorm, everything it
// finds lands as idea cards. The conversation is kept until its suggestions are added or cleared, so a follow-up
// carries on instead of starting over.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'api.dart';
import 'goals.dart';
import 'icons.dart';
import 'plan.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

enum Phase { idle, recording, sending, transcribing, thinking }

const _says = {
  Phase.recording: 'Listening…',
  Phase.sending: 'Sending…',
  Phase.transcribing: 'Writing down what you said…',
  Phase.thinking: 'Planning it out…',
};
const maxSeconds = 300;

// A suggestion waiting for review. `to`: for a task, the list it goes to (an id you have, or "new:Name").
class Draft {
  Draft.task(this.task, this.to)
    : kind = 'task',
      item = null,
      change = null,
      listId = null;
  Draft.item(this.item, this.kind)
    : task = null,
      to = null,
      change = null,
      listId = null;
  Draft.change(this.change, this.task, this.listId)
    : kind = 'change',
      item = null,
      to = null;
  final String kind; // task | goal | reward | change
  final Task? task;
  final Item? item;
  final Change? change;
  final String? listId; // a change: the list its task is in
  String? to;
  bool off = false;
  String get title => (task?['title'] ?? item?['title'] ?? '') as String;
}

// The conversation, kept by the app while Ask todone is closed.
class Ask extends ChangeNotifier {
  Ask(this.store);
  final Store store;
  Phase phase = Phase.idle;
  bool ideas = false; // asked from Brainstorm
  String? here; // the list open when it was asked: what "this list" means
  String said = ''; // everything asked so far
  List<String> qs = []; // questions it asked back, waiting
  bool answeredOnce = false;
  List<TodoList> needs = []; // lists it asked to read, waiting for a yes
  ({List<Map<String, String>> open, Map<int, String> refs})? shared;
  List<Draft> drafts = [];
  String transcript = '';
  String err = '';
  String lastWords = '';
  int waited = 0;
  int? used, limit; // AI credits this month
  int _turn = 0;
  String? _job;
  final _rec = AudioRecorder();
  Timer? _clock;

  bool get busy => phase != Phase.idle;
  bool get found => drafts.isNotEmpty || qs.isNotEmpty || needs.isNotEmpty;
  int get picked =>
      drafts.where((d) => !d.off && (d.kind != 'task' || d.to != null)).length;

  void _tick(bool on) {
    _clock?.cancel();
    waited = 0;
    if (on) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        waited++;
        if (phase == Phase.recording && waited >= maxSeconds) stopRecording();
        notifyListeners();
      });
    }
  }

  void _set(Phase p) {
    phase = p;
    _tick(p != Phase.idle);
    notifyListeners();
  }

  Map<String, dynamic> context({bool fresh = false}) {
    final open = shared?.open;
    final now = DateTime.now();
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return {
      'today': todayISO(),
      'weekday': days[now.weekday - 1],
      'lists': [for (final l in store.lists) l.name],
      'here': ?store.byId(here ?? '')?.name,
      'goals': [for (final g in store.goals) g['title']],
      'rewards': [for (final r in store.rewards) r['title']],
      'open': ?open,
      if (ideas) 'mode': 'ideas' else if (open != null) 'mode': 'change',
      if (said.trim().isNotEmpty && !ideas && !fresh)
        'earlier': said.length > 2000
            ? said.substring(said.length - 2000)
            : said,
      if (qs.isNotEmpty && !answeredOnce && !ideas && !fresh) 'asked': qs,
    };
  }

  // Stops whatever is running and clears this turn; the conversation stays.
  Future<void> halt() async {
    _turn++;
    if (phase == Phase.recording) await _rec.cancel();
    if (_job != null) {
      unawaited(
        store.session.api
            .call('DELETE', '/ai/jobs/$_job')
            .catchError((_) => null),
      );
    }
    _job = null;
    transcript = '';
    err = '';
    _set(Phase.idle);
  }

  // Forgets the conversation (after adding, or Clear).
  void forget() {
    answeredOnce = false;
    drafts = [];
    said = '';
    qs = [];
    needs = [];
    shared = null;
    err = '';
    notifyListeners();
  }

  void _usage(Map r) {
    if (r['used'] is num) used = (r['used'] as num).toInt();
    limit = r['limit'] is num ? (r['limit'] as num).toInt() : null;
  }

  Future<void> askText(
    String words, {
    bool replace = false,
    bool fresh = false,
  }) async {
    final w = words.trim();
    if (w.isEmpty) return;
    final mine = ++_turn;
    err = '';
    lastWords = w;
    _set(Phase.thinking);
    try {
      final r = await store.session.api.call('POST', '/ai/text', {
        'text': w,
        'context': context(fresh: fresh),
      }) as Map;
      if (mine != _turn) return;
      _usage(r);
      _set(Phase.idle);
      await _handle(r['result'] as String? ?? '', w, replace: replace);
    } on ApiError catch (e) {
      if (mine != _turn) return;
      err = e.message;
      _set(Phase.idle);
    }
  }

  Future<String?> startRecording() async {
    if (!await _rec.hasPermission()) {
      return 'Allow the microphone to talk to todone.';
    }
    final path =
        '${(await getTemporaryDirectory()).path}/ask-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        numChannels: 1,
        sampleRate: 16000,
        bitRate: 48000,
      ),
      path: path,
    );
    transcript = '';
    err = '';
    _set(Phase.recording);
    return null;
  }

  // The recording goes up as a job; a transcriber writes it down and the AI plans from that. Polled until done.
  Future<void> stopRecording() async {
    if (phase != Phase.recording) return;
    final mine = ++_turn;
    final path = await _rec.stop();
    if (path == null) return _set(Phase.idle);
    final bytes = await File(path).readAsBytes();
    unawaited(File(path).delete().catchError((_) => File(path)));
    _set(Phase.sending);
    try {
      final r = await store.session.api.upload(
        '/ai/voice',
        bytes,
        'audio/mp4',
        {'x-context': Uri.encodeComponent(jsonEncode(context()))},
      ) as Map;
      if (mine != _turn) return;
      _job = r['id'] as String;
      _set(Phase.transcribing);
      while (mine == _turn) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (mine != _turn) return;
        final j = await store.session.api.call('GET', '/ai/jobs/$_job') as Map;
        if (j['transcript'] is String && transcript != j['transcript']) {
          transcript = j['transcript'] as String;
          phase = Phase.thinking;
          notifyListeners();
        }
        if (j['status'] == 'failed' || j['error'] != null) {
          err =
              (j['error'] as String?) ??
              "That didn't work. Try again, or type it.";
          _job = null;
          return _set(Phase.idle);
        }
        if (j['result'] is String) {
          _usage(j);
          _job = null;
          final heard = transcript;
          _set(Phase.idle);
          // Spoken while its questions waited: that was the answer, so the plan is made again.
          final answering = qs.isNotEmpty && !answeredOnce;
          if (answering) answeredOnce = true;
          return await _handle(
            j['result'] as String,
            heard,
            replace: answering,
          );
        }
      }
    } on ApiError catch (e) {
      if (mine != _turn) return;
      err = e.message;
      _set(Phase.idle);
    }
  }

  // What the AI answered, as drafts to review (or, from Brainstorm, straight in as ideas).
  Future<void> _handle(String md, String words, {required bool replace}) async {
    final plan = parsePlan(md, DateTime.now().millisecondsSinceEpoch);
    if (ideas) {
      final titles = [
        for (final l in plan.lists)
          for (final t in flatten(l.tasks)) t['title'] as String,
      ];
      await store.addIdeas(titles);
      ideas = false;
      err = titles.isEmpty
          ? 'No ideas in that. Try saying a few things you want to do.'
          : 'Added ${titles.length} ${titles.length == 1 ? 'idea' : 'ideas'} to Brainstorm.';
      notifyListeners();
      return;
    }
    said = '$said\n$words'.trim();
    // It needs to read lists first: ask, unless they're already shared. Anything else in that answer was a guess.
    final want = store.lists
        .where(
          (l) => plan.needs.any((n) => n.toLowerCase() == l.name.toLowerCase()),
        )
        .toList();
    if (want.isNotEmpty && shared == null) {
      needs = want;
      qs = [];
      notifyListeners();
      return;
    }
    if (plan.needs.isNotEmpty && want.isEmpty) {
      err = 'Couldn’t find a list called “${plan.needs.first}”.';
    }
    // Changing shared lists: only the changes and new tasks; goals and rewards only when asked about; no questions.
    if (shared != null) {
      if (!RegExp(
        'goal|reward|treat|habit',
        caseSensitive: false,
      ).hasMatch('$said\n$words')) {
        plan.goals = [];
        plan.rewards = [];
      }
      plan.questions = [];
    }
    // Goals and rewards you already have (by name) aren't suggested again.
    bool fresh(Item x, List<Item> have) => !have.any(
      (h) =>
          (h['title'] as String).toLowerCase() ==
          (x['title'] as String).toLowerCase(),
    );
    plan.goals = plan.goals.where((g) => fresh(g, store.goals)).toList();
    plan.rewards = plan.rewards.where((r) => fresh(r, store.rewards)).toList();
    final asks = answeredOnce ? <String>[] : plan.questions;
    String? place(String? name) {
      if (name == null) return here ?? store.lists.firstOrNull?.id;
      final have = store.lists
          .where((l) => l.name.toLowerCase() == name.toLowerCase())
          .firstOrNull;
      return have?.id ?? 'new:$name';
    }

    final more = <Draft>[
      for (final l in plan.lists)
        for (final t in l.tasks) Draft.task(t, place(l.name)),
      if (shared != null) ..._fromChanges(plan.changes, shared!.refs),
      for (final g in plan.goals) Draft.item(g, 'goal'),
      for (final r in plan.rewards) Draft.item(r, 'reward'),
    ];
    drafts = replace ? more : [...drafts, ...more];
    qs = asks;
    if (more.isEmpty && asks.isEmpty && err.isEmpty) err = "It didn't find anything to add from that. Try saying it another way.";
    notifyListeners();
  }

  List<Draft> _fromChanges(List<Change> cs, Map<int, String> refs) {
    final out = <Draft>[];
    for (final c in cs) {
      final id = refs[c.ref];
      if (id == null || out.any((d) => d.task?['id'] == id)) continue;
      for (final l in store.lists) {
        final t = flatten(l.tasks).where((t) => t['id'] == id).firstOrNull;
        if (t != null) {
          out.add(Draft.change(c, t, l.id));
          break;
        }
      }
    }
    return out;
  }

  // They said yes: those lists go along, numbered, and the same ask runs again.
  Future<void> share() async {
    final open = <Map<String, String>>[];
    final refs = <int, String>{};
    var n = 1;
    for (final l in needs) {
      final x = numbered(l.tasks, n);
      open.add({'name': l.name, 'md': x.md});
      refs.addAll(x.refs);
      n = x.next;
    }
    shared = (open: open, refs: refs);
    needs = [];
    notifyListeners();
    await askText(lastWords, fresh: true);
  }

  // Answers to its questions go back with everything said so far; the new plan replaces the board.
  Future<void> answer(List<String> answers) async {
    final words = [
      for (final (i, q) in qs.indexed)
        if (i < answers.length && answers[i].trim().isNotEmpty)
          'You asked me: $q My answer: ${answers[i].trim()}',
    ].join('\n');
    final asked = qs;
    answeredOnce = true;
    qs = [];
    // Skipped: plan with what it has, deciding the rest itself.
    await askText(
      words.isEmpty
          ? 'Skip the questions (${asked.join(' ')}): decide yourself and give me the plan.'
          : words,
      replace: true,
    );
  }

  // Adds what's ticked: tasks to their lists (new ones made), changes made, goals and rewards added.
  Future<int> apply() async {
    final keep = drafts.where((d) => !d.off).toList();
    var n = 0;
    // Changes, list by list: done, edited, deleted (to the Bin), moved.
    final byList = <String, List<Draft>>{};
    for (final d in keep.where((d) => d.kind == 'change')) {
      (byList[d.listId!] ??= []).add(d);
    }
    for (final e in byList.entries) {
      final list = store.byId(e.key);
      if (list == null) continue;
      final binned = <Task>[];
      final moved = <(Task, String)>[];
      await store.setTasks(e.key, (ts) {
        binned.clear();
        moved.clear();
        var out = ts;
        for (final d in e.value) {
          final id = d.task!['id'] as String;
          final c = d.change!;
          final now = flatten(out).where((t) => t['id'] == id).firstOrNull;
          if (now == null) continue;
          if (c.op == 'done') {
            if (!isDone(now)) out = tick(out, id, todayISO(), store.me);
          } else if (c.op == 'delete' || c.op == 'move') {
            final (rest, t) = take(out, id);
            out = rest;
            if (t != null) {
              c.op == 'delete' ? binned.add(t) : moved.add((t, c.to!));
            }
          } else {
            out = edit(
              out,
              id,
              (t) => {...t, ...c.set!}..remove('at'),
            ); // no times of day
          }
        }
        return out;
      });
      await store.toBin(binned, list);
      for (final (t, to) in moved) {
        final have = store.lists
            .where((l) => l.name.toLowerCase() == to.toLowerCase())
            .firstOrNull;
        if (have != null) {
          await store.setTasks(have.id, (ts) => [...ts, t]);
        } else {
          await store.addList(to, tasks: [t]);
        }
      }
      n += e.value.length;
    }
    // New tasks, grouped by where they go.
    final groups = <String, List<Task>>{};
    for (final d in keep.where((d) => d.kind == 'task' && d.to != null)) {
      (groups[d.to!] ??= []).add({
        ...d.task!,
        'created': DateTime.now().millisecondsSinceEpoch,
      });
    }
    String? lastList;
    for (final e in groups.entries) {
      if (e.key.startsWith('new:')) {
        lastList = await store.addList(e.key.substring(4), tasks: e.value);
      } else {
        await store.setTasks(e.key, (ts) => [...ts, ...e.value]);
        lastList = e.key;
      }
      n += e.value.length;
    }
    // Goals (linked to a list by name when it exists now) and rewards.
    final extra = <Item>[
      for (final d in keep.where((d) => d.kind == 'goal'))
        () {
          final g = {...d.item!};
          final name = g.remove('listName') as String?;
          final list = name == null
              ? null
              : store.lists
                    .where((l) => l.name.toLowerCase() == name.toLowerCase())
                    .firstOrNull;
          return {
            ...g,
            'id': uid(16),
            'created': DateTime.now().millisecondsSinceEpoch,
            'list': ?list?.id,
          };
        }(),
      for (final d in keep.where((d) => d.kind == 'reward'))
        {...d.item!, 'id': uid(16)},
    ];
    if (extra.isNotEmpty) await store.changeGoals((xs) => [...xs, ...extra]);
    n += extra.length;
    forget();
    lastAdded = lastList;
    return n;
  }

  String? lastAdded; // the list the last added tasks went to, to open it

  @override
  void dispose() {
    _clock?.cancel();
    _rec.dispose();
    super.dispose();
  }
}

// ── The add bar at the bottom: one way to add, where the thumb is ──
// Type and send (or "+") adds a task to the open list (an idea in Brainstorm) at once, free, and the keyboard stays
// up for the next one; a pasted list adds one per line. ✨ hands the words to Ask todone (empty: opens it); holding ✨
// asks by voice. As on the web's phones, it comes up from the tab bar's + (focused) and tucks away when you tap
// elsewhere; what you'd typed waits for the next +.
class AskBar extends StatefulWidget {
  const AskBar({
    super.key,
    required this.ask,
    required this.store,
    required this.onOpen,
    this.ai = false,
    this.ideas = false,
    this.here,
    this.onClose,
  });
  final VoidCallback? onClose;
  final Ask ask;
  final Store store;
  final void Function(Ask) onOpen;
  final bool ai;
  final bool ideas;
  final String? here;

  // The board scrolls back to the top so the note just added is in view (set by the open board).
  static VoidCallback? toTop;

  @override
  State<AskBar> createState() => _AskBarState();
}

class _AskBarState extends State<AskBar> {
  static final text =
      TextEditingController(); // kept while the bar is tucked away
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Sending blinks the focus off and back on; only a real tap elsewhere tucks the bar away.
    focus.addListener(() {
      if (focus.hasFocus) return;
      Future<void>.delayed(const Duration(milliseconds: 200), () {
        if (mounted && !focus.hasFocus) widget.onClose?.call();
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  List<String> get lines => text.text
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
      .toList();

  Future<void> add() async {
    final ls = lines;
    if (ls.isEmpty) return;
    final store = widget.store;
    if (widget.ideas || widget.here == null) {
      await store.addIdeas(ls);
    } else {
      // In the order typed: the first line ends up on top.
      for (final l in ls.reversed) {
        await store.addTask(widget.here!, l);
      }
    }
    HapticFeedback.lightImpact();
    text.clear();
    focus.requestFocus(); // the keyboard stays for the next one
    AskBar.toTop?.call();
  }

  void ask({bool voice = false}) {
    final a = widget.ask;
    a.ideas = widget.ideas;
    a.here = widget.here;
    widget.onOpen(a);
    if (voice) {
      a.startRecording().then(
        (e) => e != null && mounted ? say(context, e) : null,
      );
    } else if (text.text.trim().isNotEmpty) {
      a.askText(text.text);
      text.clear();
    }
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final name = widget.ideas || widget.here == null
        ? null
        : widget.store.byId(widget.here!)?.name;
    final offline = widget.store.offline;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: t.raise,
        border: Border.all(color: t.ink, width: 2.5),
        boxShadow: [BoxShadow(color: t.shadow, offset: const Offset(4, 4))],
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: text,
              focusNode: focus,
              maxLength: 50000,
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              style: body(size: 16.5, color: t.ink),
              decoration: InputDecoration(
                hintText: offline
                    ? "Offline: can't add yet"
                    : widget.ideas || name == null
                    ? 'Add an idea…'
                    : 'Add to $name…',
                hintMaxLines: 1,
                filled: false,
                counterText: '',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onSubmitted: (_) => add(),
            ),
          ),
          if (widget.ai)
            Tooltip(
              message: 'Ask todone (hold to speak)',
              child: Semantics(
                button: true,
                label: 'Ask todone',
                hint: 'Hold to speak instead',
                child: GestureDetector(
                  onTap: offline ? null : ask,
                  onLongPress: offline ? null : () => ask(voice: true),
                  child: Container(
                    width: 48,
                    height: 48,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: Fill.butter,
                      border: Border.all(color: Fill.black, width: 2.5),
                    ),
                    child: const Icon(LucideIcons.sparkles, color: Fill.black),
                  ),
                ),
              ),
            ),
          ListenableBuilder(
            listenable: text,
            builder: (_, _) {
              final empty = text.text.trim().isEmpty || offline;
              return Semantics(
                button: true,
                enabled: !empty,
                label: widget.ideas ? 'Add idea' : 'Add task',
                child: GestureDetector(
                  onTap: empty ? null : add,
                  child: Opacity(
                    opacity: empty ? .45 : 1,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Fill.lime,
                        border: Border.all(color: Fill.black, width: 2.5),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        color: Fill.black,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ── Ask todone, opened: what it's doing, then what it found to review ──
Future<void> openAsk(
  BuildContext context,
  Ask ask, {
  required ValueChanged<String> onOpenList,
}) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: .94,
    child: AskSheet(ask: ask, onOpenList: onOpenList),
  ),
);

class AskSheet extends StatefulWidget {
  const AskSheet({super.key, required this.ask, required this.onOpenList});
  final Ask ask;
  final ValueChanged<String> onOpenList;
  @override
  State<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<AskSheet> {
  Ask get a => widget.ask;
  final more = TextEditingController();
  List<TextEditingController> answers = [];

  @override
  void dispose() {
    more.dispose();
    for (final c in answers) {
      c.dispose();
    }
    super.dispose();
  }

  String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Future<void> putIn(List<Draft> group) async {
    final t = Tone.of(context);
    final to = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text('PUT THEM IN…', style: display(26, color: t.ink)),
            for (final l in a.store.lists)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  listIcon(l.id, l.name, l.icon),
                  color: listColor(l.id),
                ),
                title: Text(l.name, style: label(size: 16, color: t.ink)),
                onTap: () => Navigator.pop(ctx, l.id),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.add_rounded, color: t.ink),
              title: Text('A new list…', style: label(size: 16, color: t.ink)),
              onTap: () async {
                final n = await askText(ctx, title: 'New list');
                if (n != null && n.trim().isNotEmpty && ctx.mounted) {
                  Navigator.pop(ctx, 'new:${n.trim()}');
                }
              },
            ),
          ],
        ),
      ),
    );
    if (to == null) return;
    setState(() {
      for (final d in group) {
        d.to = to;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        if (answers.length != a.qs.length) {
          answers = [for (final _ in a.qs) TextEditingController()];
        }
        final tasks = a.drafts.where((d) => d.kind == 'task').toList();
        final groups = <String, List<Draft>>{};
        for (final d in tasks) {
          (groups[d.to ?? ''] ??= []).add(d);
        }
        final changes = a.drafts.where((d) => d.kind == 'change').toList();
        final goals = a.drafts.where((d) => d.kind == 'goal').toList();
        final rewards = a.drafts.where((d) => d.kind == 'reward').toList();
        String nameOf(String to) => to.startsWith('new:')
            ? to.substring(4)
            : a.store.byId(to)?.name ?? 'A list';

        Widget pickRow(Draft d, {String? sub, String? note}) => InkWell(
          onTap: () => setState(() => d.off = !d.off),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TickBox(
                  done: !d.off,
                  size: 24,
                  onTap: () => setState(() => d.off = !d.off),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          style:
                              body(
                                size: 16,
                                weight: FontWeight.w700,
                                color: d.off ? t.ink2 : t.ink,
                              ).copyWith(
                                decoration: d.off
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                        ),
                        if (sub != null && sub.isNotEmpty)
                          Text(sub, style: label(size: 13, color: t.ink2)),
                        if (note != null && note.isNotEmpty)
                          Text(note, style: body(size: 13.5, color: t.ink2)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        String taskSub(Task x) => [
          if (x['due'] != null) relDue(x['due'] as String, todayISO()),
          if (x['pri'] is int) ['High', 'Medium', 'Low'][(x['pri'] as int) - 1],
          if (x['est'] is num) fmtMinutes(x['est'] as num),
          if (x['effort'] != null) (x['effort'] as String).toUpperCase(),
          if (subOf(x).isNotEmpty)
            '${subOf(x).length} step${subOf(x).length == 1 ? '' : 's'}',
        ].join(' · ');

        final body0 = <Widget>[
          Row(
            children: [
              const Icon(LucideIcons.sparkles, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('ASK TODONE', style: display(34, color: t.ink)),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          if (a.limit != null && a.used != null) ...[
            const SizedBox(height: 4),
            Text(
              '${a.used} of ${a.limit} AI credits used this month',
              style: body(
                size: 13.5,
                color: a.used! >= a.limit! * .9 ? Fill.hot : t.ink2,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (a.busy)
            Sticker(
              fill: Fill.lime,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (a.phase == Phase.recording)
                        const Icon(LucideIcons.mic, color: Fill.black)
                      else
                        const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Fill.black,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _says[a.phase]!.toUpperCase(),
                          style: display(28, color: Fill.black),
                        ),
                      ),
                      Text(
                        a.phase == Phase.recording
                            ? '${mmss(a.waited)} / 5:00'
                            : '${a.waited}s',
                        style: label(color: Fill.black),
                      ),
                    ],
                  ),
                  if (a.transcript.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        '“${a.transcript}”',
                        style: body(color: Fill.black),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    children: [
                      if (a.phase == Phase.recording)
                        StickerButton(
                          label: 'Done',
                          icon: Icons.check_rounded,
                          fill: Fill.cream,
                          shadow: Fill.black,
                          onTap: a.stopRecording,
                        ),
                      StickerButton(
                        label: 'Stop',
                        fill: Fill.cream,
                        shadow: Fill.black,
                        onTap: a.halt,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (a.err.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                a.err,
                style: body(
                  weight: FontWeight.w700,
                  color: a.err.startsWith('Added') ? t.ink : Fill.hot,
                ),
              ),
            ),
          // It wants to read lists first.
          if (a.needs.isNotEmpty && !a.busy)
            Sticker(
              fill: Fill.butter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'LET IT READ ${a.needs.map((l) => '“${l.name.toUpperCase()}”').join(', ')}?',
                    style: display(26, color: Fill.black),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'To do that, Ask todone needs what’s in ${a.needs.length == 1 ? 'that list' : 'those lists'} (${a.needs.fold(0, (n, l) => n + flatten(l.tasks).length)} tasks). '
                    'They go to our AI once, readable, to work out the changes; nothing is changed until you add them. Your other lists stay private.',
                    style: body(size: 15, color: Fill.black),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    children: [
                      StickerButton(
                        label: 'I Understand',
                        fill: Fill.lime,
                        shadow: Fill.black,
                        onTap: a.share,
                      ),
                      StickerButton(
                        label: 'No thanks',
                        fill: Fill.cream,
                        shadow: Fill.black,
                        onTap: () => setState(() => a.needs = []),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          // Questions it asked back.
          if (a.qs.isNotEmpty && !a.busy) ...[
            const SideHead('A few questions'),
            for (final (i, q) in a.qs.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(q, style: label(size: 16, color: t.ink)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: answers[i],
                      textCapitalization: TextCapitalization.sentences,
                      style: body(color: t.ink),
                      decoration: const InputDecoration(
                        hintText: 'Your answer',
                      ),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                StickerButton(
                  label: 'Answer',
                  fill: Fill.lime,
                  onTap: () => a.answer([for (final c in answers) c.text]),
                ),
                StickerButton(
                  label: 'Skip, just plan',
                  fill: Fill.cream,
                  onTap: () => a.answer([]),
                ),
              ],
            ),
          ],
          // What it found.
          if (groups.isNotEmpty) const SideHead('To-dos'),
          for (final e in groups.entries) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    e.key.isEmpty
                        ? 'Needs a list'
                        : '${e.key.startsWith('new:') ? 'New list: ' : ''}${nameOf(e.key)}',
                    style: label(
                      size: 16,
                      color: e.key.isEmpty ? Fill.hot : t.ink,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => putIn(e.value),
                  child: Text(
                    'Put in…',
                    style: label(color: t.ink)
                        .copyWith(decoration: TextDecoration.underline),
                  ),
                ),
              ],
            ),
            for (final d in e.value)
              pickRow(
                d,
                sub: taskSub(d.task!),
                note: d.task!['note'] as String?,
              ),
            const SizedBox(height: 10),
          ],
          if (changes.isNotEmpty) ...[
            const SideHead('Changes to your tasks'),
            for (final d in changes)
              pickRow(
                d,
                sub:
                    '${changeLabel(d.change!, d.task!)} · ${a.store.byId(d.listId!)?.name ?? ''}',
                note: d.change!.why,
              ),
          ],
          if (goals.isNotEmpty) ...[
            const SideHead('Goals'),
            for (final d in goals) pickRow(d, sub: kindLabel(d.item!)),
          ],
          if (rewards.isNotEmpty) ...[
            const SideHead('Rewards'),
            for (final d in rewards) pickRow(d, sub: '${d.item!['cost']} XP'),
          ],
          if (!a.found && !a.busy && a.err.isEmpty)
            Text(
              a.ideas
                  ? 'Say or type a brain dump: every idea becomes a card in Brainstorm.'
                  : 'Type or say what’s on your mind, in any language. todone turns it into tasks and shows you before adding anything.',
              style: body(color: t.ink2),
            ),
          // A few things to ask, a tap each: they go in the box to change or send.
          if (!a.found && !a.busy && a.err.isEmpty && more.text.isEmpty) ...[
            const SizedBox(height: 18),
            for (final (icon, ask) in a.ideas
                ? const [
                    (LucideIcons.lightbulb, 'Ideas for a weekend project'),
                    (LucideIcons.gift, 'Birthday gift ideas for my sister'),
                  ]
                : const [
                    (LucideIcons.calendarRange, 'Plan my week: gym 3 times, finish the report, call mom'),
                    (LucideIcons.listTree, 'Break down: launch my side project'),
                    (LucideIcons.shoppingCart, 'What do I need for a pasta dinner for 4?'),
                    (LucideIcons.plane, 'Pack for 3 days in Goa'),
                  ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => setState(() => more.text = ask),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(border: Border.all(color: t.hair, width: 2)),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: t.ink),
                        const SizedBox(width: 12),
                        Expanded(child: Text(ask, style: body(size: 15, weight: FontWeight.w600, color: t.ink))),
                        Icon(Icons.north_west_rounded, size: 18, color: t.ink2),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ];

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: body0,
              ),
            ),
            // Ask more (adds to what's here), and Add.
            Container(
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                12 + bottomInset(context),
              ),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: t.hair, width: 2)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: more,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.send,
                          enabled: !a.busy,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          style: body(color: t.ink),
                          decoration: InputDecoration(
                            hintText: a.found
                                ? 'Ask for more…'
                                : 'What do you need to do?',
                          ),
                          onSubmitted: (_) {
                            a.askText(more.text);
                            more.clear();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Speak',
                        icon: Icon(LucideIcons.mic, color: t.ink),
                        onPressed: a.busy
                            ? null
                            : () => a.startRecording().then(
                                (e) => e != null && context.mounted
                                    ? say(context, e)
                                    : null,
                              ),
                      ),
                      IconButton(
                        tooltip: 'Send',
                        style: IconButton.styleFrom(
                          backgroundColor: Fill.lime,
                          shape: const RoundedRectangleBorder(side: keyline),
                        ),
                        icon: const Icon(
                          LucideIcons.arrowUp,
                          color: Fill.black,
                        ),
                        onPressed: a.busy
                            ? null
                            : () {
                                a.askText(more.text);
                                more.clear();
                              },
                      ),
                    ],
                  ),
                  if (a.drafts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                          onPressed: a.forget,
                          child: Text('Clear', style: label(color: t.ink2)),
                        ),
                        const Spacer(),
                        StickerButton(
                          label:
                              'Add ${a.picked} ${a.picked == 1 ? 'thing' : 'things'}',
                          icon: Icons.check_rounded,
                          fill: Fill.lime,
                          onTap: a.picked == 0 || a.busy
                              ? null
                              : () async {
                                  HapticFeedback.mediumImpact();
                                  final nav = Navigator.of(context);
                                  final m = ScaffoldMessenger.of(context);
                                  final n = await a.apply();
                                  nav.pop();
                                  if (a.lastAdded != null) {
                                    widget.onOpenList(a.lastAdded!);
                                  }
                                  m.showSnackBar(
                                    SnackBar(
                                      persist: false, // with an action it would otherwise stay until dismissed
                                      content: Text(
                                        'Added $n ${n == 1 ? 'thing' : 'things'}.',
                                      ),
                                    ),
                                  );
                                },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// How a change reads: only what actually changes, with dates the way the board says them.
String changeLabel(Change c, Task t) {
  if (c.op != 'edit') return c.label;
  final s = c.set!;
  final today = todayISO();
  return [
    if (s['title'] != null && s['title'] != t['title'])
      'Rename to “${s['title']}”',
    if (s['due'] != null && s['due'] != t['due'])
      'Due ${relDue(s['due'] as String, today)}',
    if (s['pri'] is int && s['pri'] != t['pri'])
      '${['High', 'Medium', 'Low'][(s['pri'] as int) - 1]} priority',
    if (s['est'] is num && s['est'] != t['est']) fmtMinutes(s['est'] as num),
    if (s['effort'] != null && s['effort'] != t['effort'])
      'Effort ${(s['effort'] as String).toUpperCase()}',
  ].join(' · ');
}
