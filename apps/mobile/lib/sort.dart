// Sort (web SortDeck.tsx): your tasks one card at a time, from every list: the late ones first, then the ones with no
// day, then a few others at random. Swipe the card where it goes: right today, up this week, down this month, left
// later (it stays as it is); double-tap if it's already done. Each choice saves at once; Undo takes it back.
// ponytail: no first-time practice card (the web teaches each move on one); the hint line under the card does it here.
import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'icons.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';

typedef SortCard = ({
  TodoList list,
  Task task,
  String why,
}); // why: late, undated, planned

// The deck, made once when it opens (so it doesn't reshuffle as you sort).
List<SortCard> deckOf(
  List<TodoList> lists,
  String today, {
  int others = 8,
  Random? rng,
}) {
  final r = rng ?? Random();
  final open = [
    for (final l in lists.where((l) => l.kind == null))
      for (final t in l.tasks)
        if (!isDone(t) && !waiting(t, today)) (list: l, task: t),
  ];
  String? due(({TodoList list, Task task}) c) => c.task['due'] as String?;
  final late =
      open.where((c) => due(c) != null && due(c)!.compareTo(today) < 0).toList()
        ..sort((a, b) => due(a)!.compareTo(due(b)!));
  final undated = open.where((c) => due(c) == null).toList()..shuffle(r);
  final planned =
      (open
              .where((c) => due(c) != null && due(c)!.compareTo(today) >= 0)
              .toList()
            ..shuffle(r))
          .take(others);
  return [
    for (final c in late) (list: c.list, task: c.task, why: 'late'),
    for (final c in undated) (list: c.list, task: c.task, why: 'undated'),
    for (final c in planned) (list: c.list, task: c.task, why: 'planned'),
  ];
}

// How many are waiting: late and undated (not the random extras).
int toSort(List<TodoList> lists, String today) =>
    deckOf(lists, today, others: 0).length;

enum Choice { today, week, month, later, done }

const _stamp = {
  Choice.today: 'Today',
  Choice.week: 'This week',
  Choice.month: 'This month',
  Choice.later: 'Later',
  Choice.done: 'Done ✓',
};

String? dayFor(Choice c, String today) => switch (c) {
  Choice.today => today,
  Choice.week => plusDays(weekStart(today), 6), // by Sunday
  Choice.month => plusDays(
    shiftMonths('${today.substring(0, 7)}-01', 1),
    -1,
  ), // by its last day
  _ => null,
};

Future<void> openSort(BuildContext context, Store store) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SortPage(store: store),
      ),
    );

class SortPage extends StatefulWidget {
  const SortPage({super.key, required this.store});
  final Store store;
  @override
  State<SortPage> createState() => _SortPageState();
}

// Each place: where it sits, its icon, its colour.
const _places = {
  Choice.today: (
    Alignment.centerRight,
    LucideIcons.sun,
    Icons.arrow_forward_rounded,
  ),
  Choice.week: (
    Alignment.topCenter,
    LucideIcons.calendarRange,
    Icons.arrow_upward_rounded,
  ),
  Choice.month: (
    Alignment.bottomCenter,
    LucideIcons.calendarDays,
    Icons.arrow_downward_rounded,
  ),
  Choice.later: (
    Alignment.centerLeft,
    LucideIcons.clock,
    Icons.arrow_back_rounded,
  ),
};
// The practice, in the web's order: each throw, then done.
const _lessons = [
  Choice.today,
  Choice.week,
  Choice.month,
  Choice.later,
  Choice.done,
];

class _SortPageState extends State<SortPage>
    with SingleTickerProviderStateMixin {
  final today = todayISO();
  late final List<SortCard> deck = deckOf(widget.store.lists, today);
  int at = 0;
  final log =
      <
        (SortCard, Choice, Object?)
      >[]; // the card, what was chosen, its day before
  Offset drag = Offset.zero;
  int? lesson; // the first time: a practice card, one move at a time (null: sorting for real)
  late final hand = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted && deck.isNotEmpty && p.getBool('sortTrained') != true)
        setState(() => lesson = 0);
    });
  }

  @override
  void dispose() {
    hand.dispose();
    super.dispose();
  }

  Choice? heading(Offset d) {
    if (d.distance < 40) return null;
    return d.dx.abs() > d.dy.abs()
        ? (d.dx > 0 ? Choice.today : Choice.later)
        : (d.dy < 0 ? Choice.week : Choice.month);
  }

  void choose(Choice c) {
    if (lesson != null) {
      // Practice: only the move being taught counts, and nothing is saved.
      if (c != _lessons[lesson!]) return setState(() => drag = Offset.zero);
      HapticFeedback.mediumImpact();
      final next = lesson! + 1;
      if (next == _lessons.length)
        SharedPreferences.getInstance().then(
          (p) => p.setBool('sortTrained', true),
        );
      return setState(() {
        lesson = next == _lessons.length ? null : next;
        drag = Offset.zero;
      });
    }
    if (at >= deck.length) return;
    final card = deck[at];
    final id = card.task['id'] as String;
    log.add((card, c, card.task['due']));
    if (c == Choice.done) {
      widget.store.toggle(card.list.id, id);
    } else if (dayFor(c, today) case final day?) {
      widget.store.editTask(card.list.id, id, (x) => {...x, 'due': day});
    }
    HapticFeedback.lightImpact();
    setState(() {
      at++;
      drag = Offset.zero;
    });
  }

  void undo() {
    if (log.isEmpty) return;
    final (card, c, before) = log.removeLast();
    final id = card.task['id'] as String;
    if (c == Choice.done) {
      widget.store.toggle(card.list.id, id);
    } else if (c != Choice.later) {
      widget.store.editTask(
        card.list.id,
        id,
        (x) => before == null ? ({...x}..remove('due')) : {...x, 'due': before},
      );
    }
    setState(() {
      at--;
      drag = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final practising = lesson != null;
    final done = !practising && at >= deck.length;
    final towards = heading(drag);
    final teach = practising ? _lessons[lesson!] : null;

    // A place at the screen's edge: just its icon and arrow, lit as the card heads there (or while it's taught).
    Widget place(Choice c) {
      final (align, icon, arrow) = _places[c]!;
      final on = towards == c || teach == c;
      return Align(
        alignment: align,
        child: Semantics(
          button: true,
          label: _stamp[c],
          excludeSemantics: true,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: done ? null : () => choose(c),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: on ? 76 : 60,
              height: on ? 76 : 60,
              decoration: BoxDecoration(
                color: on ? Fill.lime : t.raise,
                shape: BoxShape.circle,
                border: Border.all(color: on ? Fill.black : t.hair, width: 2.5),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: on ? 26 : 22,
                    color: on ? Fill.black : t.ink,
                  ),
                  Icon(arrow, size: 16, color: on ? Fill.black : t.ink2),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        // How far along: a bar, not words.
        title: practising || done
            ? null
            : Semantics(
                label: '${at + 1} of ${deck.length}',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: deck.isEmpty ? 1 : at / deck.length,
                    minHeight: 10,
                    color: Fill.lime,
                    backgroundColor: t.hair,
                  ),
                ),
              ),
        actions: [
          if (log.isNotEmpty && !practising)
            IconButton(
              tooltip: 'Undo',
              onPressed: undo,
              icon: const Icon(Icons.undo_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: done
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 96,
                      color: Fill.lime,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      deck.isEmpty ? 'NOTHING TO SORT.' : 'ALL SORTED.',
                      style: display(44, color: t.ink),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      button: true,
                      label: 'Back to my lists',
                      excludeSemantics: true,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.pop(context),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: Fill.lime,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Fill.black,
                                  width: 2.5,
                                ),
                              ),
                              child: const Icon(
                                LucideIcons.listChecks,
                                color: Fill.black,
                                size: 30,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'My lists',
                              style: label(size: 14, color: t.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                child: Stack(
                  children: [
                    for (final c in _places.keys) place(c),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 64,
                          vertical: 90,
                        ),
                        child: _card(
                          context,
                          practising ? null : deck[at],
                          towards ?? teach,
                        ),
                      ),
                    ),
                    // The practice: a hand doing the move on the card, over and over, until you copy it.
                    if (teach != null)
                      IgnorePointer(child: Center(child: _hand(teach))),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _hand(Choice c) => AnimatedBuilder(
    animation: hand,
    builder: (context, _) {
      final v = Curves.easeInOut.transform((hand.value * 1.25).clamp(0, 1));
      if (c == Choice.done) {
        // Two taps.
        final tap = (hand.value * 4).floor().isEven && hand.value < .5;
        return Transform.scale(scale: tap ? .8 : 1, child: _handIcon());
      }
      final dir = switch (c) {
        Choice.today => const Offset(1, 0),
        Choice.later => const Offset(-1, 0),
        Choice.week => const Offset(0, -1),
        _ => const Offset(0, 1),
      };
      return Opacity(
        opacity: hand.value > .85 ? 0 : 1,
        child: Transform.translate(offset: dir * 110 * v, child: _handIcon()),
      );
    },
  );

  Widget _handIcon() => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Fill.cream,
      shape: BoxShape.circle,
      border: Border.all(color: Fill.black, width: 2.5),
    ),
    child: const Icon(Icons.touch_app_rounded, size: 40, color: Fill.black),
  );

  Widget _card(BuildContext context, SortCard? c, Choice? towards) {
    final title = c?.task['title'] as String? ?? '';
    final due = c?.task['due'] as String?;
    final why = c == null ? null : c.why;
    final still = MediaQuery.disableAnimationsOf(context);
    final stampIcon = towards == null
        ? null
        : towards == Choice.done
        ? Icons.check_rounded
        : _places[towards]!.$2;
    return Semantics(
      label: c == null
          ? 'Practice card'
          : '$title. ${c.list.name}. ${why == 'late'
                ? 'Late'
                : why == 'undated'
                ? 'No day'
                : 'Due ${relDue(due!, today)}'}',
      customSemanticsActions: {
        for (final ch in Choice.values)
          CustomSemanticsAction(label: _stamp[ch]!): () => choose(ch),
      },
      child: GestureDetector(
        onDoubleTap: () => choose(Choice.done),
        onPanUpdate: (d) => setState(() => drag += d.delta),
        onPanEnd: (_) {
          final c = drag.distance > 110 ? heading(drag) : null;
          c == null ? setState(() => drag = Offset.zero) : choose(c);
        },
        child: AnimatedContainer(
          duration: still || drag != Offset.zero
              ? Duration.zero
              : const Duration(milliseconds: 180),
          transform: Matrix4.translationValues(drag.dx, drag.dy, 0)
            ..rotateZ(drag.dx / 1200),
          transformAlignment: Alignment.center,
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 240, maxHeight: 380),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c == null ? Fill.cream : listColor(c.list.id),
            border: Border.all(color: Fill.black, width: 3),
            boxShadow: [
              BoxShadow(
                color: Tone.of(context).shadow,
                offset: const Offset(6, 6),
              ),
            ],
          ),
          child: Stack(
            children: [
              if (c == null)
                const SizedBox(
                  height: 200,
                  child: Center(
                    child: Icon(
                      LucideIcons.graduationCap,
                      size: 64,
                      color: Fill.black,
                    ),
                  ),
                )
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          listIcon(c.list.id, c.list.name, c.list.icon),
                          size: 18,
                          color: Fill.black,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            c.list.name.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: label(size: 13, color: Fill.black),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(title, style: display(34, color: Fill.black)),
                    const SizedBox(height: 14),
                    // Why it's here, as an icon: late, no day, or its day.
                    Row(
                      children: [
                        Icon(
                          why == 'late'
                              ? LucideIcons.alarmClock
                              : why == 'undated'
                              ? LucideIcons.calendarX
                              : LucideIcons.calendar,
                          size: 20,
                          color: why == 'late' ? Fill.hot : Fill.black,
                        ),
                        if (due != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            relDue(due, today),
                            style: label(size: 14, color: Fill.black),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              if (stampIcon != null)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Icon(stampIcon, size: 44, color: Fill.black),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
