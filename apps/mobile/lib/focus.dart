// Focus (web Focus.tsx): one task filling the screen, with a running clock (and a soft tick, if you like). The minutes
// go onto the task's time spent (⏳) when you finish or step out, so you learn how long things really take. The screen
// stays awake while it runs.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

// Whole minutes worth keeping: a quick look (under 15 seconds) adds nothing.
int focusMinutes(int ms) {
  final m = (ms / 60000).round();
  return m > 0 ? m : (ms >= 15000 ? 1 : 0);
}

String clock(int ms) {
  final t = ms ~/ 1000;
  final h = t ~/ 3600;
  final mm = ((t ~/ 60) % 60).toString().padLeft(2, '0');
  final ss = (t % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

Future<void> openFocus(
  BuildContext context,
  Store store,
  String listId,
  String taskId,
  Color fill,
) => Navigator.push(
  context,
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) =>
        FocusScreen(store: store, listId: listId, taskId: taskId, fill: fill),
  ),
);

class FocusScreen extends StatefulWidget {
  const FocusScreen({
    super.key,
    required this.store,
    required this.listId,
    required this.taskId,
    required this.fill,
  });
  final Store store;
  final String listId, taskId;
  final Color fill;
  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> {
  // Elapsed is banked time plus the current run, so time in the background still counts right.
  int banked = 0;
  int? since = DateTime.now().millisecondsSinceEpoch;
  int? finished;
  bool sound = true;
  Timer? timer;
  int lastSecond = -1;
  bool kept = false;
  // As on the web: the clock picks up where you stepped out (saved on this phone per task); `counted` is the minutes
  // of it already added to the task's time spent, so none count twice. Reset starts over.
  int counted = 0;
  String get _saved => 'focus:${widget.taskId}';

  Task? get task {
    final l = widget.store.byId(widget.listId);
    return l == null
        ? null
        : flatten(l.tasks).where((t) => t['id'] == widget.taskId).firstOrNull;
  }

  int get elapsed =>
      finished ??
      banked +
          (since == null ? 0 : DateTime.now().millisecondsSinceEpoch - since!);

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      final v = p.getStringList(_saved);
      setState(() {
        sound = p.getBool('focus-sound') ?? true;
        if (v != null && v.length == 2) {
          banked += int.tryParse(v[0]) ?? 0;
          counted = int.tryParse(v[1]) ?? 0;
        }
      });
    });
    timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (since == null || finished != null) return;
      final s = elapsed ~/ 1000;
      if (s != lastSecond) {
        lastSecond = s;
        if (sound && s > 0) SystemSound.play(SystemSoundType.click);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    WakelockPlus.disable();
    keep(); // stepping out keeps the time
    final e = elapsed;
    SharedPreferences.getInstance().then(
      (p) => finished != null || e < 15000
          ? p.remove(_saved)
          : p.setStringList(_saved, ['$e', '$counted']),
    );
    super.dispose();
  }

  void toggle() {
    if (finished != null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      if (since == null) {
        since = now;
      } else {
        banked += now - since!;
        since = null;
      }
    });
  }

  void keep() {
    if (kept) return;
    kept = true;
    final m = focusMinutes(elapsed) - counted;
    counted += m > 0 ? m : 0;
    if (m > 0) {
      widget.store.editTask(
        widget.listId,
        widget.taskId,
        (t) => {...t, 'spent': ((t['spent'] as num?) ?? 0) + m},
      );
    }
  }

  Future<void> finish() async {
    if (finished != null) return;
    HapticFeedback.heavyImpact();
    setState(() {
      finished = elapsed;
      since = null;
    });
    keep();
    if (!isDone(task ?? const {})) {
      await widget.store.toggle(widget.listId, widget.taskId);
    }
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = task;
    if (t == null) {
      return const Scaffold(body: Center(child: Text('This task is gone.')));
    }
    final goal = t['est'] is num ? (t['est'] as num).toInt() * 60000 : 0;
    final e = elapsed;
    final sub = subOf(t);
    return Scaffold(
      backgroundColor: finished != null ? Fill.lime : widget.fill,
      // Pause and Done where the thumb is.
      bottomNavigationBar: finished != null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: IntrinsicHeight(
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: sound ? 'Tick on' : 'Tick off',
                        style: IconButton.styleFrom(
                          backgroundColor: Fill.cream,
                          shape: const RoundedRectangleBorder(side: keyline),
                        ),
                        icon: Icon(
                          sound ? LucideIcons.volume2 : LucideIcons.volumeX,
                          color: Fill.black,
                        ),
                        onPressed: () {
                          setState(() => sound = !sound);
                          SharedPreferences.getInstance().then(
                            (p) => p.setBool('focus-sound', sound),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StickerButton(
                          label: since == null ? 'Resume' : 'Pause',
                          icon: since == null
                              ? LucideIcons.play
                              : LucideIcons.pause,
                          fill: Fill.cream,
                          shadow: Fill.black,
                          expand: true,
                          onTap: toggle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StickerButton(
                          label: isDone(t) ? 'Finish' : 'Done',
                          icon: Icons.check_rounded,
                          fill: Fill.black == widget.fill
                              ? Fill.cream
                              : Fill.lime,
                          shadow: Fill.black,
                          expand: true,
                          onTap: finish,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      body: SafeArea(
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Fill.black),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              Row(
                children: [
                  Text(
                    'FOCUS',
                    style: label(
                      size: 14,
                      color: Fill.black,
                    ).copyWith(letterSpacing: 1.5),
                  ),
                  const Spacer(),
                  if (finished == null && elapsed >= 1000)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => setState(() {
                        banked = 0;
                        counted = 0; // minutes already added stay on the task
                        since = since == null
                            ? null
                            : DateTime.now().millisecondsSinceEpoch;
                      }),
                      child: Text(
                        'Reset',
                        style: label(color: Fill.black)
                            .copyWith(decoration: TextDecoration.underline),
                      ),
                    ),
                  if (finished == null)
                    IconButton(
                      tooltip: 'Step out (keeps the time)',
                      style: IconButton.styleFrom(
                        backgroundColor: Fill.cream,
                        shape: const RoundedRectangleBorder(side: keyline),
                      ),
                      icon: const Icon(Icons.close_rounded, color: Fill.black),
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                (t['title'] as String).toUpperCase(),
                style: display(44, color: Fill.black),
              ),
              const SizedBox(height: 28),
              Center(
                child: Text(
                  clock(e),
                  style: display(96, color: Fill.black).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (goal > 0 && finished == null) ...[
                const SizedBox(height: 14),
                Container(
                  height: 14,
                  decoration: BoxDecoration(
                    color: Fill.cream,
                    border: Border.all(color: Fill.black, width: 2.5),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (e / goal).clamp(0, 1).toDouble(),
                    child: Container(color: Fill.black),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  e <= goal
                      ? '${clock(goal - e)} left of ${fmtMinutes(t['est'] as num)}'
                      : "${clock(e - goal)} past the ${fmtMinutes(t['est'] as num)} you planned. That's fine.",
                  style: body(
                    size: 15,
                    weight: FontWeight.w600,
                    color: Fill.black,
                  ),
                ),
              ],
              if (finished != null) ...[
                const SizedBox(height: 18),
                Text(
                  'TICKED OFF.${t['spent'] is num ? ' ⏳ ${fmtMinutes(t['spent'] as num)} ON THIS IN ALL.' : ''}',
                  textAlign: TextAlign.center,
                  style: display(32, color: Fill.black),
                ),
              ],
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 22),
                for (final s in sub)
                  Row(
                    children: [
                      TickBox(
                        done: isDone(s),
                        onFill: true,
                        onTap: () => finished == null
                            ? widget.store.toggle(
                                widget.listId,
                                s['id'] as String,
                              )
                            : null,
                      ),
                      Expanded(
                        child: Text(
                          s['title'] as String,
                          style:
                              body(
                                size: 17,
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
              ],
              // The task's notes, a glance away (as the web keeps them beside the clock).
              if ((t['note'] as String?)?.trim().isNotEmpty ?? false) ...[
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Fill.cream,
                    border: Border.all(color: Fill.black, width: 2.5),
                  ),
                  child: Text(
                    t['note'] as String,
                    style: body(size: 15.5, color: Fill.black),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
