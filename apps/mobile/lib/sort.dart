// Sort (web SortDeck.tsx): your tasks one card at a time, from every list: the late ones first, then the ones with no
// day, then a few others at random. Swipe the card where it goes: right today, up this week, down this month, left
// later (it stays as it is); double-tap if it's already done. Each choice saves at once; Undo takes it back.
// ponytail: no first-time practice card (the web teaches each move on one); the hint line under the card does it here.
import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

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

class _SortPageState extends State<SortPage> {
  final today = todayISO();
  late final List<SortCard> deck = deckOf(widget.store.lists, today);
  int at = 0;
  final log =
      <
        (SortCard, Choice, Object?)
      >[]; // the card, what was chosen, its day before
  Offset drag = Offset.zero;

  Choice? heading(Offset d) {
    if (d.distance < 40) return null;
    return d.dx.abs() > d.dy.abs()
        ? (d.dx > 0 ? Choice.today : Choice.later)
        : (d.dy < 0 ? Choice.week : Choice.month);
  }

  void choose(Choice c) {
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
    final done = at >= deck.length;
    final towards = heading(drag);
    Widget place(Choice c, IconData icon, Alignment a) {
      final on = towards == c;
      return Align(
        alignment: a,
        child: Semantics(
          button: true,
          label: _stamp[c],
          excludeSemantics: true,
          child: InkWell(
            onTap: done ? null : () => choose(c),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: on ? Fill.lime : t.raise,
                border: Border.all(color: on ? Fill.black : t.hair, width: 2.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: on ? Fill.black : t.ink),
                  const SizedBox(width: 6),
                  Text(
                    _stamp[c]!,
                    style: label(size: 14, color: on ? Fill.black : t.ink),
                  ),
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
        title: Text(
          done ? 'Sort' : 'Sort · ${at + 1} of ${deck.length}',
          style: label(size: 17, color: t.ink),
        ),
        actions: [
          if (log.isNotEmpty)
            TextButton(
              onPressed: undo,
              child: Text('Undo', style: label(color: t.ink)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: done
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_rounded, size: 64, color: Fill.lime),
                      const SizedBox(height: 8),
                      Text(
                        deck.isEmpty ? 'NOTHING TO SORT.' : 'ALL SORTED.',
                        style: display(44, color: t.ink),
                      ),
                      const SizedBox(height: 20),
                      StickerButton(
                        label: 'Back to my lists',
                        fill: Fill.lime,
                        onTap: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                child: Stack(
                  children: [
                    place(
                      Choice.week,
                      Icons.arrow_upward_rounded,
                      Alignment.topCenter,
                    ),
                    place(
                      Choice.month,
                      Icons.arrow_downward_rounded,
                      Alignment.bottomCenter,
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              place(
                                Choice.later,
                                Icons.arrow_back_rounded,
                                Alignment.centerLeft,
                              ),
                              place(
                                Choice.today,
                                Icons.arrow_forward_rounded,
                                Alignment.centerRight,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _card(context, deck[at], towards),
                          const SizedBox(height: 16),
                          Text(
                            'Swipe: → today · ↑ this week · ↓ this month · ← later. Double-tap if it\'s done.',
                            textAlign: TextAlign.center,
                            style: body(size: 13.5, color: t.ink2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _card(BuildContext context, SortCard c, Choice? towards) {
    final title = c.task['title'] as String? ?? '';
    final due = c.task['due'] as String?;
    final why = switch (c.why) {
      'late' => 'Late · was ${relDue(due!, today)}',
      'undated' => 'No day yet',
      _ => 'Due ${relDue(due!, today)}',
    };
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: '$title. ${c.list.name}. $why',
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
          constraints: const BoxConstraints(minHeight: 220),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: listColor(c.list.id),
            border: Border.all(color: Fill.black, width: 3),
            boxShadow: [
              BoxShadow(
                color: Tone.of(context).shadow,
                offset: const Offset(6, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.list.name.toUpperCase(),
                style: label(size: 13, color: Fill.black.withValues(alpha: .7)),
              ),
              const SizedBox(height: 10),
              Text(title, style: display(34, color: Fill.black)),
              const SizedBox(height: 14),
              Tag(why, fill: c.why == 'late' ? Fill.hot : Fill.cream),
              if (towards != null) ...[
                const SizedBox(height: 14),
                Text(
                  _stamp[towards]!.toUpperCase(),
                  style: display(28, color: Fill.black),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
