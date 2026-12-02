// The signed-in app, laid out as the web is on a phone (TodoApp.tsx): a top bar (the menu with where you are, then
// search, XP, Day/Night and your account), a drawer with Brainstorm, your lists, a new list, All lists, the Bin and
// Feedback, and tabs along the bottom for Lists, Calendar, Goals and Rewards.
import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'ask.dart';
import 'bell.dart';
import 'board.dart';
import 'calendar.dart';
import 'goal_widgets.dart';
import 'goals.dart' show shortDay;
import 'icons.dart';
import 'reminders.dart';
import 'rewards.dart';
import 'sort.dart';
import 'store.dart';
import 'task_panel.dart';
import 'tasks.dart';
import 'theme.dart';
import 'views.dart';
import 'widgets.dart';

enum Panel { list, ideas, all, bin, account, calendar, goals, rewards }

class Shell extends StatefulWidget {
  const Shell({super.key, required this.store});
  final Store store;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  Store get store => widget.store;
  Panel panel = Panel.list;
  String? picked;
  final drawer = GlobalKey<ScaffoldState>();
  Timer? timer;
  late final ask = Ask(store);
  late final reminders = Reminders(store);
  bool get hasAi => store.session.config['ai'] == true;
  bool bannerHidden = false; // the email banner, hidden for this session

  void openAskSheet(Ask a) => openAsk(context, a, onOpenList: open);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.addListener(_errors);
    store.addListener(_sortOnce);
    store.session.refreshUser();
    // A tapped reminder opens its task, wherever it lives.
    reminders.onOpenTask = (id) {
      final l = store.lists
          .where((l) => flatten(l.tasks).any((t) => t['id'] == id))
          .firstOrNull;
      if (l != null) open(l.id, id);
    };
    reminders.init();
    // Changes from other devices show up when you come back, and every 20 s while the app is open.
    timer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => store.refresh(quiet: true),
    );
  }

  // As on the web: the day's first open goes to Sort when tasks are late or have no day. Once a day, at most.
  bool _sortChecked = false;
  Future<void> _sortOnce() async {
    if (_sortChecked || store.loading || store.lists.isEmpty) return;
    _sortChecked = true;
    final today = todayISO();
    final p = await SharedPreferences.getInstance();
    if (p.getString('sortDay') == today ||
        toSort(store.lists, today) == 0 ||
        !mounted)
      return;
    await p.setString('sortDay', today);
    if (mounted) openSort(context, store);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) store.refresh(quiet: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(_errors);
    store.removeListener(_sortOnce);
    timer?.cancel();
    ask.dispose();
    reminders.dispose();
    super.dispose();
  }

  void _errors() {
    final e = store.error;
    if (e == null || !mounted) return;
    store.error = null;
    say(context, e);
  }

  TodoList? get list =>
      store.lists.where((l) => l.id == picked).firstOrNull ??
      store.lists.firstOrNull;

  bool adding = false; // the add bar is up (the tab bar's +)

  // The +: the add bar, on your list (or Brainstorm), ready to type.
  void plus() {
    if (panel != Panel.list && panel != Panel.ideas) show(Panel.list);
    setState(() => adding = true);
  }

  void show(Panel p) {
    setState(() {
      panel = p;
      adding = false; // the add bar goes with the page it was opened on
    });
    drawer.currentState?.closeDrawer();
  }

  void open(String id, [String? task]) {
    if (store.ideas?.id == id) return show(Panel.ideas);
    if (store.bin?.id == id) return show(Panel.bin);
    if (store.goalsList?.id == id)
      return show(task == 'rewards' ? Panel.rewards : Panel.goals);
    setState(() {
      picked = id;
      panel = Panel.list;
    });
    drawer.currentState?.closeDrawer();
    if (task != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => openTask(context, store, id, task),
      );
    }
  }

  String get title => switch (panel) {
    Panel.ideas => 'Brainstorm',
    Panel.bin => 'Bin',
    Panel.all => 'All lists',
    Panel.account => 'Account',
    Panel.calendar => 'Calendar',
    Panel.goals => 'Goals',
    Panel.rewards => 'Rewards',
    Panel.list => list?.name.toUpperCase() ?? 'Lists',
  };

  Future<void> feedback() async {
    drawer.currentState?.closeDrawer();
    var kind = 'bug';
    final text = TextEditingController();
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final t = Tone.of(ctx);
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset(ctx)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('FEEDBACK', style: display(30, color: t.ink)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (k, name) in [
                      ('bug', "Something's broken"),
                      ('idea', 'An idea'),
                      ('other', 'Something else'),
                    ])
                      Pick(
                        name,
                        fill: Fill.lime,
                        on: kind == k,
                        onTap: () => setS(() => kind = k),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: text,
                  autofocus: true,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: 5000,
                  style: body(color: t.ink),
                  decoration: const InputDecoration(
                    hintText: 'What happened, or what would help?',
                  ),
                ),
                const SizedBox(height: 10),
                StickerButton(
                  label: 'Send',
                  fill: Fill.lime,
                  expand: true,
                  onTap: () async {
                    if (text.text.trim().isEmpty) return;
                    try {
                      await store.session.api.call('POST', '/feedback', {
                        'kind': kind,
                        'body': text.text.trim(),
                        'page': 'android',
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } catch (_) {
                      if (ctx.mounted) Navigator.pop(ctx, false);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    if (sent != null && mounted) {
      say(
        context,
        sent
            ? 'Thanks! It went straight to us.'
            : "Couldn't send it. Try again.",
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Account belongs to no tab; Brainstorm, All lists and the Bin hang off Lists.
        final int? tab = switch (panel) {
          Panel.calendar => 1,
          Panel.goals => 2,
          Panel.rewards => 3,
          Panel.account => null,
          _ => 0,
        };
        final user = store.session.user;
        final unconfirmed =
            user['emailVerified'] == false &&
            store.session.config['verifiesEmail'] == true;
        final composer = hasAi || panel == Panel.list || panel == Panel.ideas;
        final showComposer =
            adding && (panel == Panel.list || panel == Panel.ideas);
        snackLift = showComposer && composer ? 72 : 0;
        // Back closes the drawer, then returns to your list from any other page, and only then leaves the app.
        return PopScope(
          canPop:
              panel == Panel.list &&
              !(drawer.currentState?.isDrawerOpen ?? false),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (drawer.currentState?.isDrawerOpen ?? false) {
              drawer.currentState!.closeDrawer();
            } else {
              show(Panel.list);
            }
          },
          child: Scaffold(
            key: drawer,
            onDrawerChanged: (_) => setState(() {}),
            drawer: _Drawer(
              store: store,
              panel: panel,
              current: list?.id,
              onShow: show,
              onOpen: open,
              onFeedback: feedback,
            ),
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // The top bar: where you are (opens the drawer), then search, the bell and your account.
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: tone.hair, width: 2),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: '$title. Open lists and menu',
                            excludeSemantics: true,
                            child: GestureDetector(
                              onTap: () => drawer.currentState?.openDrawer(),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: tone.ink,
                                    width: 2.5,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      LucideIcons.menu,
                                      size: 20,
                                      color: tone.ink,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: MediaQuery.withClampedTextScaling(
                                        maxScaleFactor: 1.4,
                                        child: Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: label(
                                            size: 16,
                                            color: tone.ink,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tile(
                          fill: Fill.butter,
                          label: 'Search',
                          onTap: () => openSearch(context, store, open),
                          child: const Icon(LucideIcons.search),
                        ),
                        const SizedBox(width: 6),
                        BellTile(
                          store: store,
                          reminders: reminders,
                          onOpen: open,
                        ),
                        const SizedBox(width: 6),
                        Semantics(
                          button: true,
                          label: 'Account and settings',
                          child: GestureDetector(
                            onTap: () => show(Panel.account),
                            child: Container(
                              margin: const EdgeInsets.only(
                                right: 3,
                                bottom: 3,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Fill.black,
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: tone.shadow,
                                    offset: const Offset(3, 3),
                                  ),
                                ],
                              ),
                              child: Avatar(user: user, size: 44),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (store.offline) const _OfflineBar(),
                  if (unconfirmed && !bannerHidden)
                    _VerifyBar(
                      store: store,
                      onHide: () => setState(() => bannerHidden = true),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      color: Fill.black,
                      backgroundColor: Fill.lime,
                      onRefresh: () => store.refresh(),
                      child: switch (panel) {
                        Panel.calendar => CalendarPage(store: store),
                        Panel.goals => GoalsPage(
                          store: store,
                          onOpenList: open,
                        ),
                        Panel.rewards => RewardsPage(store: store),
                        Panel.ideas => BrainstormPage(store: store),
                        Panel.all => AllListsPage(store: store, onOpen: open),
                        Panel.bin => BinPage(store: store, fallback: list?.id),
                        Panel.account => AccountPage(
                          store: store,
                          reminders: reminders,
                        ),
                        Panel.list =>
                          store.loading && store.all.isEmpty
                              ? const _Skeleton()
                              : list == null
                              ? BrainstormPage(store: store) // no lists yet: start in Brainstorm, as the web does
                              : Board(
                                  key: ValueKey(list!.id),
                                  store: store,
                                  listId: list!.id,
                                ),
                      },
                    ),
                  ),
                  // One way to add, where the thumb is: type and send adds a task (or an idea in Brainstorm);
                  // sparkles hands it to Ask todone.
                  if (showComposer)
                    AskBar(
                      ask: ask,
                      store: store,
                      ai: hasAi,
                      ideas: panel == Panel.ideas || list == null,
                      here: list?.id,
                      onOpen: openAskSheet,
                      onClose: () => setState(() => adding = false),
                    ),
                ],
              ),
            ),
            // The tabs, as on the web's phones: one rounded floating bar, five evenly spaced: Lists, Calendar, a round
            // + to the add bar, Goals, Rewards. The page you're on sits in a pill of its colour.
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: tone.raise,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: tone.ink, width: 2.5),
                    boxShadow: [
                      BoxShadow(color: tone.shadow, offset: const Offset(4, 4)),
                    ],
                  ),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.2,
                    child: Row(
                      children: [
                        for (final (i, (p, name, icon, fill)) in [
                          (
                            Panel.list,
                            'Lists',
                            LucideIcons.listChecks,
                            Fill.butter,
                          ),
                          (
                            Panel.calendar,
                            'Calendar',
                            LucideIcons.calendarDays,
                            Fill.cyan,
                          ),
                          (Panel.goals, 'Goals', LucideIcons.target, Fill.lime),
                          (
                            Panel.rewards,
                            'Rewards',
                            LucideIcons.gift,
                            Fill.pink,
                          ),
                        ].indexed) ...[
                          if (i == 2)
                            Expanded(
                              child: Center(
                                child: Semantics(
                                  button: true,
                                  label: 'Add a task',
                                  excludeSemantics: true,
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: plus,
                                    child: Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: Fill.lime,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Fill.black,
                                          width: 2.5,
                                        ),
                                      ),
                                      child: const Icon(
                                        LucideIcons.plus,
                                        size: 26,
                                        color: Fill.black,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: tab == i,
                              label: p == Panel.rewards
                                  ? 'Rewards, ${store.xp} XP to spend'
                                  : name,
                              excludeSemantics: true,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(24),
                                onTap: () => show(p),
                                child: Center(
                                  child: AnimatedContainer(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tab == i ? fill : null,
                                      borderRadius: BorderRadius.circular(20),
                                      border: tab == i
                                          ? Border.all(
                                              color: Fill.black,
                                              width: 2,
                                            )
                                          : null,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Icon(
                                              icon,
                                              size: 22,
                                              color: tab == i
                                                  ? Fill.black
                                                  : tone.ink,
                                            ),
                                            // Your XP, where you spend it.
                                            if (p == Panel.rewards &&
                                                store.xp > 0)
                                              Positioned(
                                                left: 14,
                                                top: -8,
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 4,
                                                        vertical: 1,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Fill.lime,
                                                    border: Border.all(
                                                      color: Fill.black,
                                                      width: 1.5,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '${store.xp}',
                                                    style: label(
                                                      size: 10.5,
                                                      color: Fill.black,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            name,
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.visible,
                                            style: label(
                                              size: 11.5,
                                              color: tab == i
                                                  ? Fill.black
                                                  : tone.ink2,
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// No connection: a calm status line (not an error), until a call gets through again.
class _OfflineBar extends StatelessWidget {
  const _OfflineBar();
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: t.raise,
        border: Border(bottom: BorderSide(color: t.hair, width: 2)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.cloudOff, size: 16, color: t.ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "Offline. Showing your saved lists; changes need a connection.",
              style: body(size: 13.5, weight: FontWeight.w600, color: t.ink),
            ),
          ),
        ],
      ),
    );
  }
}

// While the lists load the first time: three quiet note shapes instead of a spinner.
class _Skeleton extends StatelessWidget {
  const _Skeleton();
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Semantics(
      label: 'Loading your lists',
      child: ExcludeSemantics(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          children: [
            Container(height: 40, width: 180, color: t.raise),
            const SizedBox(height: 24),
            for (final h in [72.0, 96.0, 72.0])
              Container(
                height: h,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: t.raise,
                  border: Border.all(color: t.hair, width: 2.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Until the email is confirmed: one line with the date and Resend; tap for the details. Hideable for this session,
// except in the last 48 hours.
class _VerifyBar extends StatefulWidget {
  const _VerifyBar({required this.store, required this.onHide});
  final Store store;
  final VoidCallback onHide;
  @override
  State<_VerifyBar> createState() => _VerifyBarState();
}

class _VerifyBarState extends State<_VerifyBar> {
  String sent = '';

  Future<void> resend() async {
    setState(() => sent = 'sending');
    try {
      await widget.store.session.resendConfirmation();
      setState(() => sent = 'sent');
    } catch (_) {
      setState(() => sent = 'failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store.session;
    final created =
        DateTime.tryParse('${s.user['createdAt']}') ?? DateTime.now();
    final until = created.add(const Duration(days: 7));
    final urgent = until.difference(DateTime.now()) < const Duration(hours: 48);
    final day = shortDay(todayISO(until.toLocal()));
    final link = sent == 'sent'
        ? 'Sent'
        : sent == 'failed'
        ? 'Try again'
        : 'Resend';
    return Semantics(
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
        decoration: BoxDecoration(
          color: Fill.pink,
          border: Border(bottom: BorderSide(color: Fill.black, width: 2)),
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => showModalBottomSheet(
                  context: context,
                  builder: (ctx) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CONFIRM YOUR EMAIL',
                            style: display(28, color: Tone.of(ctx).ink),
                          ),
                          const SizedBox(height: 10),
                          Text.rich(
                            TextSpan(
                              style: body(color: Tone.of(ctx).ink),
                              children: [
                                const TextSpan(text: 'We sent a link to '),
                                TextSpan(
                                  text: s.email ?? '',
                                  style: label(
                                    size: 16,
                                    color: Tone.of(ctx).ink,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      ". Accounts that aren't confirmed are deleted on $day. Wrong address? Write to us.",
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          StickerButton(
                            label: link == 'Resend' ? 'Send it again' : link,
                            fill: Fill.lime,
                            onTap: sent == 'sending' || sent == 'sent'
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    resend();
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    urgent
                        ? 'Confirm today or this account is deleted on $day'
                        : 'Confirm your email by $day',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: label(size: 14, color: Fill.black),
                  ),
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: Fill.black,
              ),
              onPressed: sent == 'sending' || sent == 'sent' ? null : resend,
              child: Text(
                link,
                style: label(
                  size: 14,
                  color: Fill.black,
                ).copyWith(decoration: TextDecoration.underline),
              ),
            ),
            if (!urgent)
              IconButton(
                tooltip: 'Hide for now',
                icon: const Icon(
                  Icons.close_rounded,
                  color: Fill.black,
                  size: 20,
                ),
                onPressed: widget.onHide,
              ),
          ],
        ),
      ),
    );
  }
}

class _Drawer extends StatefulWidget {
  const _Drawer({
    required this.store,
    required this.panel,
    required this.current,
    required this.onShow,
    required this.onOpen,
    required this.onFeedback,
  });
  final Store store;
  final Panel panel;
  final String? current;
  final ValueChanged<Panel> onShow;
  final void Function(String id, [String? task]) onOpen;
  final VoidCallback onFeedback;
  @override
  State<_Drawer> createState() => _DrawerState();
}

class _DrawerState extends State<_Drawer> {
  final name = TextEditingController();
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> make() async {
    final n = name.text.trim();
    if (n.isEmpty) return;
    if (widget.store.lists.any((l) => l.name == n))
      return say(context, 'There is already a list called “$n”.');
    name.clear();
    final id = await widget.store.addList(n);
    if (id != null) widget.onOpen(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final store = widget.store;
    final today = todayISO();
    Widget row({
      required IconData icon,
      required String text,
      required String count,
      required bool on,
      required VoidCallback onTap,
      VoidCallback? onLong,
      Color? fill,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true,
        selected: on,
        label: count.isEmpty ? text : '$text, $count open',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLong,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            margin: const EdgeInsets.only(right: 4, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: on
                ? BoxDecoration(
                    color: Fill.lime,
                    border: Border.all(color: Fill.black, width: 2.5),
                    boxShadow: [
                      BoxShadow(color: t.shadow, offset: const Offset(4, 4)),
                    ],
                  )
                : null,
            child: Row(
              children: [
                Icon(icon, size: 20, color: on ? Fill.black : (fill ?? t.ink)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    overflow: TextOverflow.ellipsis,
                    style: label(size: 17, color: on ? Fill.black : t.ink),
                  ),
                ),
                Text(
                  count,
                  style: label(size: 16, color: on ? Fill.black : t.ink2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Drawer(
      backgroundColor: t.ground,
      shape: Border(right: BorderSide(color: t.shadow, width: 2.5)),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 12, 20),
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 18),
                child: Logo(size: 26),
              ),
              row(
                icon: LucideIcons.lightbulb,
                text: 'Brainstorm',
                count: '${store.ideas?.tasks.length ?? ''}',
                on: widget.panel == Panel.ideas,
                onTap: () => widget.onShow(Panel.ideas),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: SideHead('Lists'),
              ),
              for (final l in store.lists)
                row(
                  icon: listIcon(l.id, l.name, l.icon),
                  fill: listColor(l.id),
                  text: l.name.toUpperCase(),
                  count: '${countOf(l.tasks, today).open}',
                  on: widget.panel == Panel.list && l.id == widget.current,
                  onTap: () => widget.onOpen(l.id),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: name,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                style: body(color: t.ink),
                onSubmitted: (_) => make(),
                decoration: InputDecoration(
                  hintText: 'New list',
                  counterText: '',
                  suffixIcon: IconButton(
                    tooltip: 'Create list',
                    icon: const Icon(Icons.add_rounded),
                    onPressed: make,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              // Late and undated tasks from every list, one card at a time (sort.dart).
              row(
                icon: LucideIcons.layers,
                text: 'Sort',
                count:
                    '${toSort(store.lists, today) == 0 ? '' : toSort(store.lists, today)}',
                on: false,
                onTap: () {
                  final nav = Navigator.of(context)..pop();
                  nav.push(
                    MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => SortPage(store: store),
                    ),
                  );
                },
              ),
              row(
                icon: LucideIcons.layoutGrid,
                text: 'All lists',
                count:
                    '${store.lists.fold(0, (n, l) => n + countOf(l.tasks, today).open)}',
                on: widget.panel == Panel.all,
                onTap: () => widget.onShow(Panel.all),
              ),
              row(
                icon: LucideIcons.trash2,
                text: 'Bin',
                count: store.binned.isEmpty ? '' : '${store.binned.length}',
                on: widget.panel == Panel.bin,
                onTap: () => widget.onShow(Panel.bin),
              ),
              Divider(color: t.hair, height: 28),
              row(
                icon: LucideIcons.user,
                text: 'Account & settings',
                count: '',
                on: widget.panel == Panel.account,
                onTap: () => widget.onShow(Panel.account),
              ),
              row(
                icon: LucideIcons.messageSquare,
                text: 'Send feedback',
                count: '',
                on: false,
                onTap: widget.onFeedback,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
