// Rewards you set for yourself, bought with the XP your finished tasks earn (web Goals.tsx Rewards). Priced in
// "tasks like yours": what one of your tasks usually earns.
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'goal_widgets.dart';
import 'goals.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

final _ideas = <(String, int, Color)>[
  ('20 min of Instagram', 3, Fill.cyan),
  ('Dessert after dinner', 4, Fill.peach),
  ('Coffee out', 5, Fill.peri),
  ('An hour of gaming', 6, Fill.orange),
  ('A lazy morning', 8, Fill.aqua),
  ('Cheat meal', 10, Fill.pink),
  ('Movie night', 10, Fill.lime),
  ('A new book', 30, Fill.butter),
  ('A weekend away', 100, Fill.cyan),
];

class RewardsPage extends StatefulWidget {
  const RewardsPage({super.key, required this.store});
  final Store store;
  @override
  State<RewardsPage> createState() => _RewardsPageState();
}

class _RewardsPageState extends State<RewardsPage> {
  Store get store => widget.store;
  final title = TextEditingController();
  final cost = TextEditingController(text: '100');

  @override
  void dispose() {
    title.dispose();
    cost.dispose();
    super.dispose();
  }

  Future<void> claim(Item r) async {
    await store.changeGoals(
      (xs) => balance(xs, store.me) < (r['cost'] as num)
          ? xs
          : [
              ...xs,
              {
                't': 'win',
                'id': uid(16),
                'title': r['title'],
                'at': DateTime.now().millisecondsSinceEpoch,
                'xp': -(r['cost'] as num),
                'spend': true,
                if (store.me != null) 'by': store.me,
              },
            ],
    );
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Fill.lime,
        title: const Icon(LucideIcons.gift, size: 48, color: Fill.black),
        content: Text(
          'ENJOY: ${(r['title'] as String).toUpperCase()}.\nYOU EARNED IT.',
          textAlign: TextAlign.center,
          style: display(34, color: Fill.black),
        ),
        actions: [
          Center(
            child: StickerButton(
              label: 'Thanks',
              fill: Fill.cream,
              shadow: Fill.black,
              onTap: () => Navigator.pop(ctx),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> edit(Item r, int perTask) async {
    final name = TextEditingController(text: r['title'] as String);
    final price = TextEditingController(text: '${r['cost']}');
    final res = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final t = Tone.of(ctx);
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset(ctx)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('CHANGE REWARD', style: display(30, color: t.ink)),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                maxLength: 80,
                style: body(color: t.ink),
                decoration: const InputDecoration(counterText: '', prefixIcon: Icon(LucideIcons.gift)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
                style: body(color: t.ink),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.zap),
                  suffixText: 'XP · about $perTask a task',
                ),
              ),
              const SizedBox(height: 14),
              StickerButton(label: 'Save', fill: Fill.lime, expand: true, onTap: () => Navigator.pop(ctx, 'save')),
              const SizedBox(height: 6),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.pop(ctx, 'delete'),
                icon: const Icon(LucideIcons.trash2, color: Fill.hot, size: 18),
                label: Text('Delete reward', style: label(color: Fill.hot)),
              ),
            ],
          ),
        );
      },
    );
    if (res == 'delete') {
      final before = store.items;
      await store.changeGoals((xs) => xs.where((x) => x['id'] != r['id']).toList());
      if (mounted) undoBar(context, 'Deleted “${r['title']}”.', () => store.changeGoals((_) => before), binned: false);
      return;
    }
    final c = int.tryParse(price.text.trim());
    if (res == 'save' &&
        name.text.trim().isNotEmpty &&
        c != null &&
        c >= 1 &&
        c <= 100000) {
      await store.changeGoals(
        (xs) => [
          for (final x in xs)
            x['id'] == r['id']
                ? {...x, 'title': name.text.trim(), 'cost': c}
                : x,
        ],
      );
    }
  }

  // A new reward: a name and a price (small, medium, big, in tasks like yours), in a sheet.
  Future<void> add(int perTask) async {
    title.clear();
    cost.text = '${perTask * 10}';
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final t = Tone.of(ctx);
          final price = int.tryParse(cost.text.trim()) ?? 0;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset(ctx)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('NEW REWARD', style: display(30, color: t.ink)),
                const SizedBox(height: 12),
                TextField(
                  controller: title,
                  autofocus: true,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  style: body(color: t.ink),
                  decoration: const InputDecoration(
                    hintText: 'Cheat meal, 20 min Instagram…',
                    counterText: '',
                    prefixIcon: Icon(LucideIcons.gift),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (name, n) in [
                      ('Small', 3),
                      ('Medium', 10),
                      ('Big', 30),
                    ]) ...[
                      Expanded(
                        child: Pick(
                          '$name · ${perTask * n}',
                          fill: Fill.butter,
                          on: price == perTask * n,
                          onTap: () => set(() => cost.text = '${perTask * n}'),
                        ),
                      ),
                      if (n != 30) const SizedBox(width: 6),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  style: body(color: t.ink),
                  onChanged: (_) => set(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.zap),
                    suffixText:
                        'XP · about ${(price / perTask).round().clamp(1, 1 << 30)} tasks',
                  ),
                ),
                const SizedBox(height: 14),
                StickerButton(
                  label: 'Add reward',
                  icon: Icons.add_rounded,
                  fill: Fill.lime,
                  expand: true,
                  onTap: () {
                    if (title.text.trim().isEmpty ||
                        price < 1 ||
                        price > 100000) {
                      return say(
                        ctx,
                        'Give it a name and a price from 1 to 100,000 XP.',
                      );
                    }
                    store.changeGoals(
                      (xs) => [
                        ...xs,
                        {
                          't': 'reward',
                          'id': uid(16),
                          'title': title.text.trim(),
                          'cost': price,
                        },
                      ],
                    );
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // A reward tapped: claim it (when there's enough), change it, or see how far off it is.
  Future<void> open(Item r, int xp, int perTask) async {
    final c = (r['cost'] as num).toInt();
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final t = Tone.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.gift, color: t.ink),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        (r['title'] as String).toUpperCase(),
                        style: display(30, color: t.ink),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  xp >= c
                      ? 'Costs $c XP. You have $xp.'
                      : '${c - xp} XP to go: about ${((c - xp) / perTask).ceil().clamp(1, 1 << 30)} more tasks.',
                  style: body(size: 15.5, color: t.ink2),
                ),
                const SizedBox(height: 16),
                if (xp >= c)
                  StickerButton(
                    label: 'Claim it',
                    icon: LucideIcons.gift,
                    fill: Fill.lime,
                    expand: true,
                    onTap: () => Navigator.pop(ctx, 'claim'),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => Navigator.pop(ctx, 'edit'),
                  icon: Icon(LucideIcons.pencil, color: t.ink, size: 18),
                  label: Text('Change or delete', style: label(color: t.ink)),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (v == 'claim') claim(r);
    if (v == 'edit') edit(r, perTask);
  }

  Future<void> history(List<Item> mine) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      builder: (ctx, sc) => ListView(
        controller: sc,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('HISTORY', style: display(30, color: Tone.of(ctx).ink)),
          const SizedBox(height: 10),
          _Ledger(rows: mine.take(200).toList()),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = store.items;
        final me = store.me;
        final xp = balance(items, me);
        final mine =
            items.where((i) => i['t'] == 'win' && i['by'] == me).toList()
              ..sort((a, b) => (b['at'] as num).compareTo(a['at'] as num));
        final weekAgo = DateTime.now().millisecondsSinceEpoch - 7 * 86400000;
        final thisWeek = mine
            .where((w) => w['spend'] != true && (w['at'] as num) > weekAgo)
            .fold<num>(0, (n, w) => n + (w['xp'] as num));
        final rewards = [...store.rewards]
          ..sort((a, b) => (a['cost'] as num).compareTo(b['cost'] as num));
        final earned = mine.where((w) => w['spend'] != true).take(30).toList();
        final perTask = earned.isEmpty
            ? 15
            : (earned.fold<num>(0, (n, w) => n + (w['xp'] as num)) /
                      earned.length)
                  .round()
                  .clamp(1, 1 << 30);
        final ideasLeft = _ideas
            .where((i) => !rewards.any((r) => r['title'] == i.$1))
            .toList();

        // A reward as a tile: its name, a bar toward its price, the price; lime-ringed when it's ready.
        Widget tile(Item r) {
          final c = (r['cost'] as num).toInt();
          final ready = xp >= c;
          return Semantics(
            button: true,
            label:
                '${r['title']}, $c XP${ready ? ', ready to claim' : ', ${c - xp} to go'}',
            excludeSemantics: true,
            child: Material(
              color: goalFill(r['id'] as String),
              child: InkWell(
                onTap: () => open(r, xp, perTask),
                child: Container(
                  height: 132,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Fill.black,
                      width: ready ? 4 : 2.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            ready ? LucideIcons.gift : LucideIcons.lock,
                            size: 20,
                            color: Fill.black,
                          ),
                          const Spacer(),
                          const Icon(
                            LucideIcons.zap,
                            size: 14,
                            color: Fill.black,
                          ),
                          Text('$c', style: label(size: 14, color: Fill.black)),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        r['title'] as String,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: label(size: 15, color: Fill.black),
                      ),
                      const SizedBox(height: 8),
                      // Ready: say so. Saving up: how far along.
                      if (ready)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: Fill.black, borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Claim', style: label(size: 13.5, color: Fill.cream)),
                              const Icon(Icons.chevron_right_rounded, size: 18, color: Fill.cream),
                            ],
                          ),
                        )
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: c <= 0 ? 1 : (xp / c).clamp(0, 1).toDouble(),
                            minHeight: 7,
                            color: Fill.black,
                            backgroundColor: Fill.black.withValues(alpha: .15),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
          children: [
            pageHead(
              context,
              'REWARDS',
              addLabel: 'New reward',
              onAdd: () => add(perTask),
              onInfo: () => infoSheet(context, 'How a task earns XP', const [
                (LucideIcons.circleCheck, '5 for finishing it'),
                (LucideIcons.timer, '+1 every 5 minutes it takes (up to 4 h)'),
                (
                  LucideIcons.dumbbell,
                  '+3 / +6 / +10 / +15 for S, M, L, XL effort',
                ),
                (LucideIcons.flag, '+6 / +3 for high or medium priority'),
                (LucideIcons.calendarCheck, '+4 done on or before its day'),
                (LucideIcons.listChecks, '+2 a step (up to 10)'),
                (LucideIcons.target, '+5 toward a goal'),
              ]),
              extra: [
                if (mine.isNotEmpty) ...[
                  Semantics(
                    button: true,
                    label: 'History',
                    excludeSemantics: true,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => history(mine),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: tone.ground,
                          shape: BoxShape.circle,
                          border: Border.all(color: Fill.black, width: 2.5),
                        ),
                        child: Icon(LucideIcons.history, color: tone.ink),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 14),
            // What you have to spend, and this week's gain.
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Fill.lime,
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Fill.black, width: 2.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.zap, color: Fill.black),
                      const SizedBox(width: 6),
                      Semantics(
                        label: '$xp XP to spend',
                        child: Text(
                          '$xp',
                          style: display(40, color: Fill.black),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(LucideIcons.trendingUp, color: tone.ink2, size: 20),
                const SizedBox(width: 6),
                Text(
                  '+${thisWeek.round()} this week',
                  style: label(size: 15, color: tone.ink2),
                ),
              ],
            ),
            if (rewards.isNotEmpty) ...[
              iconHead(
                context,
                LucideIcons.gift,
                'Yours',
                count: rewards.length,
              ),
              tileGrid([for (final r in rewards) tile(r)]),
            ],
            if (ideasLeft.isNotEmpty) ...[
              iconHead(
                context,
                LucideIcons.sparkles,
                rewards.isEmpty ? 'Pick a treat' : 'Ideas',
              ),
              tileGrid([
                for (final (idea, n, fill) in ideasLeft)
                  StarterTile(
                    icon: LucideIcons.gift,
                    title: idea,
                    note: '≈ $n tasks · ${perTask * n} XP',
                    fill: fill,
                    onTap: () => store.changeGoals(
                      (xs) => [
                        ...xs,
                        {
                          't': 'reward',
                          'id': uid(16),
                          'title': idea,
                          'cost': perTask * n,
                        },
                      ],
                    ),
                  ),
              ]),
            ],
          ],
        );
      },
    );
  }
}

class _Ledger extends StatelessWidget {
  const _Ledger({required this.rows});
  final List<Item> rows;
  @override
  Widget build(BuildContext context) {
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
    return Sticker(
      fill: Fill.cream,
      lift: 4,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          for (final (i, w) in rows.indexed) ...[
            if (i > 0)
              Container(height: 1.5, color: Fill.black.withValues(alpha: .2)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      w['spend'] == true
                          ? 'Claimed ${w['title']}'
                          : '${w['title']}',
                      style: body(
                        size: 14.5,
                        weight: FontWeight.w600,
                        color: Fill.black,
                      ),
                    ),
                  ),
                  Text(
                    () {
                      final d = DateTime.fromMillisecondsSinceEpoch(
                        (w['at'] as num).toInt(),
                      );
                      return '${mo[d.month - 1]} ${d.day}';
                    }(),
                    style: body(
                      size: 13,
                      color: Fill.black.withValues(alpha: .6),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: (w['xp'] as num) > 0 ? Fill.lime : Fill.pink,
                      border: Border.all(color: Fill.black, width: 2),
                    ),
                    child: Text(
                      '${(w['xp'] as num) > 0 ? '+' : ''}${w['xp']}',
                      style: label(size: 13, color: Fill.black),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
