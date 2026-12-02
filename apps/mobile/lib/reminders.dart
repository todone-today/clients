// Reminders (web lib/remind.ts + sdk/src/reminders.ts), worked out on this phone: lists are end-to-end encrypted, so
// the server can't know what's due. Tasks have a day, not a time (as on the web since 24 Nov), so it's one reminder a
// day: at 08:00 the day's summary (what's due and what's late). The phone itself shows them, scheduled a week ahead and set again whenever the lists change,
// so they come with todone closed. Nothing about your tasks leaves the device.
import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'store.dart';
import 'tasks.dart';

const digestAt = 8 * 60; // the morning summary, 08:00
const _max = 60; // Android keeps a limited number of alarms per app

class Planned {
  Planned(this.key, this.title, this.body, this.at);
  final String key; // d:<day>, as the web's keys
  final String title, body;
  final DateTime at;
}

// What to show over the next `days` days, from now: each morning's summary.
List<Planned> plan(
  List<({String list, Task task})> items,
  DateTime now, {
  int days = 7,
}) {
  final open = items.where((i) => !isDone(i.task)).toList();
  final out = <Planned>[];
  DateTime local(String day, int min) {
    final d = DateTime.parse('${day}T00:00:00');
    return DateTime(d.year, d.month, d.day, min ~/ 60, min % 60);
  }

  final today = todayISO(now);
  for (var k = 0; k < days; k++) {
    final day = plusDays(today, k);
    final when = local(day, digestAt);
    if (!when.isAfter(now)) continue;
    final todays = open.where((i) => i.task['due'] == day).toList();
    final late = open
        .where(
          (i) =>
              (i.task['due'] as String?) != null &&
              (i.task['due'] as String).compareTo(day) < 0,
        )
        .toList();
    if (todays.isEmpty && late.isEmpty) continue;
    out.add(
      Planned(
        'd:$day',
        '${todays.length} due today${late.isNotEmpty ? ', ${late.length} late' : ''}',
        [...late, ...todays].take(4).map((i) => i.task['title']).join(' · '),
        when,
      ),
    );
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(_max).toList();
}

// A stable id for a key, so the same reminder is replaced rather than shown twice.
int idOf(String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7FFFFFFF;
  }
  return h;
}

enum ReminderState { loading, off, on, blocked }

class Reminders extends ChangeNotifier {
  Reminders(this.store) {
    instance = this;
  }
  // The one this app runs (the shell makes it), for the task panel's "Remind me".
  static Reminders? instance;
  final Store store;
  final _n = FlutterLocalNotificationsPlugin();
  ReminderState state = ReminderState.loading;
  void Function(String taskId)? onOpenTask;
  Timer? _again;

  AndroidFlutterLocalNotificationsPlugin? get _android => _n
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  static const _channel = AndroidNotificationDetails(
    'reminders',
    'Reminders',
    channelDescription: "A nudge before a task's time, and the morning summary",
    importance: Importance.high,
    priority: Priority.high,
    color: Color(0xFFD4F04A),
  );

  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(
        tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier),
      );
    } catch (_) {}
    await _n.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_todone'),
      ),
      onDidReceiveNotificationResponse: (r) => _open(r.payload),
    );
    // Opened by tapping a reminder while the app was closed.
    final launch = await _n.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _open(launch!.notificationResponse?.payload);
    }
    final on =
        (await SharedPreferences.getInstance()).getBool('reminders') ?? false;
    final allowed = await _android?.areNotificationsEnabled() ?? false;
    state = on && allowed ? ReminderState.on : ReminderState.off;
    notifyListeners();
    store.addListener(_changed);
    if (state == ReminderState.on) unawaited(schedule());
  }

  void _open(String? payload) {
    if (payload != null && payload.startsWith('t:')) {
      onOpenTask?.call(payload.split(':')[1]);
    }
  }

  // Lists changed: set the week's reminders again, once things settle.
  void _changed() {
    if (state != ReminderState.on) return;
    _again?.cancel();
    _again = Timer(const Duration(seconds: 3), schedule);
  }

  // Asked only when someone turns them on: asking out of the blue mostly gets "Don't allow", for good.
  Future<void> turnOn() async {
    final ok = await _android?.requestNotificationsPermission() ?? false;
    if (!ok) {
      state = ReminderState.blocked;
      notifyListeners();
      return;
    }
    (await SharedPreferences.getInstance()).setBool('reminders', true);
    state = ReminderState.on;
    notifyListeners();
    await schedule();
    await _n.show(
      id: 1,
      title: 'Reminders are on',
      body: "todone will nudge you before a task's time.",
      notificationDetails: const NotificationDetails(android: _channel),
    );
  }

  Future<void> turnOff() async {
    (await SharedPreferences.getInstance()).setBool('reminders', false);
    await _n.cancelAll();
    state = ReminderState.off;
    notifyListeners();
  }

  Future<void> test() => _n.show(
    id: 2,
    title: 'A test from todone',
    body: 'Reminders work on this phone.',
    notificationDetails: const NotificationDetails(android: _channel),
  );

  Future<void> schedule() async {
    if (state != ReminderState.on || store.session.accountKey == null) return;
    final items = [
      for (final l in store.lists)
        for (final t in flatten(l.tasks)) (list: l.name, task: t),
    ];
    final want = plan(items, DateTime.now());
    await _n.cancelAll();
    for (final p in want) {
      await _n.zonedSchedule(
        id: idOf(p.key),
        title: p.title,
        body: p.body,
        scheduledDate: tz.TZDateTime.from(p.at, tz.local),
        notificationDetails: const NotificationDetails(android: _channel),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: p.key,
      );
    }
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    _again?.cancel();
    super.dispose();
  }
}
