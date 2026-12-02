// The bell in the top bar (web Bell.tsx): what's due today and what's late, worked out on the phone from the
// decrypted lists, and this phone's reminders: on, off, or a test.
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'reminders.dart';
import 'store.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

class BellTile extends StatelessWidget {
  const BellTile({
    super.key,
    required this.store,
    required this.reminders,
    required this.onOpen,
  });
  final Store store;
  final Reminders reminders;
  final void Function(String listId, [String? taskId]) onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reminders,
    builder: (context, _) => Tile(
      fill: Fill.pink,
      label: 'Notifications',
      onTap: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) =>
            _BellSheet(store: store, reminders: reminders, onOpen: onOpen),
      ),
      child: Icon(
        reminders.state == ReminderState.on ||
                reminders.state == ReminderState.loading
            ? LucideIcons.bell
            : LucideIcons.bellOff,
      ),
    ),
  );
}

class _BellSheet extends StatelessWidget {
  const _BellSheet({
    required this.store,
    required this.reminders,
    required this.onOpen,
  });
  final Store store;
  final Reminders reminders;
  final void Function(String listId, [String? taskId]) onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final today = todayISO();
    final items = [
      for (final l in store.lists)
        for (final x in flatten(l.tasks)) (l: l, t: x),
    ];
    final due = items.where((i) => !isDone(i.t) && i.t['due'] == today).toList()
      ..sort(
        (a, b) => ((a.t['at'] as String?) ?? '99').compareTo(
          (b.t['at'] as String?) ?? '99',
        ),
      );
    final late = items
        .where(
          (i) =>
              !isDone(i.t) &&
              (i.t['due'] as String?) != null &&
              (i.t['due'] as String).compareTo(today) < 0,
        )
        .length;
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('NOTIFICATIONS', style: display(30, color: t.ink)),
            SideHead('Due today${late > 0 ? ' · $late late' : ''}'),
            if (due.isEmpty)
              Text(
                late > 0
                    ? 'Nothing due today. $late late from before.'
                    : 'Nothing due today.',
                style: body(color: t.ink2),
              ),
            for (final i in due)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  LucideIcons.circle,
                  color: listColor(i.l.id),
                  size: 18,
                ),
                title: Text(
                  i.t['title'] as String,
                  style: body(weight: FontWeight.w600, color: t.ink),
                ),
                subtitle: Text(
                  i.l.name.toUpperCase(),
                  style: body(size: 13, color: t.ink2),
                ),
                onTap: () {
                  Navigator.pop(context);
                  onOpen(i.l.id, i.t['id'] as String);
                },
              ),
            const SideHead('Reminders on this phone'),
            Text(switch (reminders.state) {
              ReminderState.on => "On: a nudge 15 minutes before a task's time, and at 8 the day's summary. Worked out here; nothing about your tasks leaves the phone.",
              ReminderState.blocked => "Notifications are blocked for todone. Turn them on in the phone's Settings → Apps → todone → Notifications.",
              _ => "Off. Turn them on for a nudge before a task's time and a summary each morning.",
            }, style: body(size: 15, color: t.ink)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (reminders.state == ReminderState.on) ...[
                  StickerButton(
                    label: 'Send a test',
                    fill: Fill.butter,
                    onTap: reminders.test,
                  ),
                  StickerButton(
                    label: 'Turn off',
                    fill: Fill.cream,
                    onTap: reminders.turnOff,
                  ),
                ] else
                  StickerButton(
                    label: 'Turn on reminders',
                    icon: LucideIcons.bell,
                    fill: Fill.lime,
                    onTap: reminders.turnOn,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
