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
  int shownClaims = 8;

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
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final t = Tone.of(ctx);
        return AlertDialog(
          title: Text('EDIT REWARD', style: display(28, color: t.ink)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'A reward'),
              ),
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Costs (XP) · about $perTask XP a task',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: Text('Delete', style: label(color: Fill.hot)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: label(color: t.ink)),
            ),
            StickerButton(
              label: 'Save',
              fill: Fill.lime,
              onTap: () => Navigator.pop(ctx, 'save'),
            ),
          ],
        );
      },
    );
    if (res == 'delete') {
      return store.changeGoals(
        (xs) => xs.where((x) => x['id'] != r['id']).toList(),
      );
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
        final rewards = store.rewards;
        final earned = mine.where((w) => w['spend'] != true).take(30).toList();
        final perTask = earned.isEmpty
            ? 15
            : (earned.fold<num>(0, (n, w) => n + (w['xp'] as num)) /
                      earned.length)
                  .round();
        final ready = rewards.where((r) => xp >= (r['cost'] as num)).toList();
        final saving = rewards.where((r) => xp < (r['cost'] as num)).toList();
        final ideasLeft = _ideas
            .where((i) => !rewards.any((r) => r['title'] == i.$1))
            .toList();
        final price = int.tryParse(cost.text.trim()) ?? 0;
        final spends = mine.where((w) => w['spend'] == true).toList();

        Widget card(Item r) {
          final c = (r['cost'] as num).toInt();
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: GestureDetector(
              onTap: () => edit(r, perTask),
              child: Sticker(
                fill: goalFill(r['id'] as String),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.gift,
                          size: 18,
                          color: Fill.black,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            r['title'] as String,
                            style: body(
                              size: 18,
                              weight: FontWeight.w800,
                              color: Fill.black,
                            ),
                          ),
                        ),
                        Tag('$c', icon: LucideIcons.zap),
                      ],
                    ),
                    if (xp < c) ...[
                      const SizedBox(height: 10),
                      StickBar(xp <= 0 ? 0 : xp / c),
                      const SizedBox(height: 6),
                      Text(
                        '${c - xp} XP to go · about ${((c - xp) / perTask).ceil().clamp(1, 1 << 30)} task${((c - xp) / perTask).ceil() == 1 ? '' : 's'}',
                        style: body(
                          size: 13.5,
                          weight: FontWeight.w600,
                          color: Fill.black.withValues(alpha: .75),
                        ),
                      ),
                    ],
                    if (xp >= c) ...[
                      const SizedBox(height: 10),
                      StickerButton(
                        label: 'Claim',
                        icon: LucideIcons.gift,
                        fill: Fill.cream,
                        shadow: Fill.black,
                        onTap: () => claim(r),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final ideas = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            rewards.isNotEmpty
                ? const SideHead('More ideas')
                : Padding(
                    padding: const EdgeInsets.only(top: 22, bottom: 12),
                    child: Text(
                      'PICK A TREAT.',
                      style: display(36, color: tone.ink),
                    ),
                  ),
            for (final (i, (idea, n, fill)) in ideasLeft.indexed)
              StarterCard(
                title: idea,
                note: 'About $n tasks · ${perTask * n} XP',
                fill: fill,
                tilt: rewards.isEmpty ? (i.isEven ? -1 : 1) : 0,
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
          ],
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Text('REWARDS', style: display(56, color: tone.ink)),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Sticker(
                    fill: Fill.lime,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              LucideIcons.zap,
                              size: 14,
                              color: Fill.black,
                            ),
                            const SizedBox(width: 4),
                            Text('TO SPEND', style: label12(Fill.black)),
                          ],
                        ),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$xp',
                                style: display(46, color: Fill.black),
                              ),
                              TextSpan(
                                text: ' XP',
                                style: label(size: 18, color: Fill.black),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Sticker(
                    fill: Fill.cyan,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('THIS WEEK', style: label12(Fill.black)),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '+${thisWeek.round()}',
                                style: display(46, color: Fill.black),
                              ),
                              TextSpan(
                                text: ' earned',
                                style: label(size: 18, color: Fill.black),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (rewards.isEmpty) ideas,
            if (ready.isNotEmpty) ...[
              const SideHead('Ready to claim'),
              for (final r in ready) card(r),
            ],
            if (saving.isNotEmpty) ...[
              const SideHead('Saving up for'),
              for (final r in saving) card(r),
            ],
            if (rewards.isNotEmpty && ideasLeft.isNotEmpty) ideas,
            const SizedBox(height: 18),
            DashedBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('A REWARD', style: label12(tone.ink)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: title,
                    maxLength: 80,
                    style: body(color: tone.ink),
                    decoration: const InputDecoration(
                      hintText: 'Cheat meal, 20 min Instagram…',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('COSTS (XP)', style: label12(tone.ink)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: cost,
                    keyboardType: TextInputType.number,
                    style: body(color: tone.ink),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (name, n) in [
                        ('Small', 3),
                        ('Medium', 10),
                        ('Big', 30),
                      ])
                        Pick(
                          '$name · ${perTask * n}',
                          fill: Fill.butter,
                          on: price == perTask * n,
                          onTap: () =>
                              setState(() => cost.text = '${perTask * n}'),
                        ),
                    ],
                  ),
                  if (price >= 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'About ${(price / perTask).round().clamp(1, 1 << 30)} task${(price / perTask).round() == 1 ? '' : 's'}'
                        '${thisWeek > 0 ? ' · about ${(price / (thisWeek / 7)).ceil().clamp(1, 1 << 30)} days at this week\'s pace' : ''}'
                        '${earned.isNotEmpty ? ', at $perTask XP a task, your average.' : ', at about 15 XP a task.'}',
                        style: body(size: 14, color: tone.ink2),
                      ),
                    ),
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      iconColor: tone.ink,
                      collapsedIconColor: tone.ink,
                      title: Text(
                        'How a task earns XP',
                        style: label(color: tone.ink),
                      ),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (b, rest) in [
                          ('5', 'for finishing it'),
                          (
                            '+1',
                            'every 5 minutes it\'s estimated to take (up to 4 h)',
                          ),
                          ('+3 / +6 / +10 / +15', 'for S, M, L, XL effort'),
                          ('+6 / +3', 'high or medium priority'),
                          ('+4', 'done on or before its day'),
                          ('+2', 'a step (up to 10)'),
                          ('+5', 'toward a goal'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '$b ',
                                    style: label(color: tone.ink),
                                  ),
                                  TextSpan(
                                    text: rest,
                                    style: body(size: 14.5, color: tone.ink),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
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
                          context,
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
                      title.clear();
                      FocusScope.of(context).unfocus();
                    },
                  ),
                ],
              ),
            ),
            if (mine.isNotEmpty) ...[
              const SideHead('Recent'),
              _Ledger(rows: mine.take(5).toList()),
            ],
            if (spends.isNotEmpty) ...[
              SideHead(
                'Claimed · ${spends.fold<num>(0, (n, w) => n - (w['xp'] as num))} XP',
              ),
              _Ledger(rows: spends.take(shownClaims).toList()),
              if (spends.length > shownClaims)
                TextButton(
                  onPressed: () => setState(() => shownClaims += 10),
                  child: Text(
                    'Show ${(spends.length - shownClaims).clamp(0, 10)} more',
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
