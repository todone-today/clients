// Your account (web Account.tsx): who you are, your name, your plan, password, the recovery key and your key's
// fingerprint, exporting everything, and deleting the account.
import 'dart:convert';
import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'reminders.dart';
import 'session.dart';
import 'privacy.dart';
import 'goal_widgets.dart' show tileGrid;
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '0.1.0';

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.user, this.size = 40});
  final Map<String, dynamic> user;
  final double size;
  @override
  Widget build(BuildContext context) {
    final name = ((user['name'] as String?)?.trim().isNotEmpty ?? false)
        ? user['name'] as String
        : (user['email'] as String? ?? '?');
    final image = user['image'] as String?;
    final letter = Container(
      color: Fill.peri,
      alignment: Alignment.center,
      child: Text(
        name[0].toUpperCase(),
        style: label(size: size * .45, color: Fill.black),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: image == null
          ? letter
          : Image.network(
              image,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => letter,
            ),
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.store, this.reminders});
  final Store store;
  final Reminders? reminders;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Session get session => widget.store.session;
  // Connect an AI (web Connections.tsx): one code for all your AI apps on a computer.
  String? aiCode;
  Future<void> loadCode({bool fresh = false}) async {
    try {
      final r = await session.api.call(
        fresh ? 'POST' : 'GET',
        '/connectors/code',
        fresh ? {} : null,
      ) as Map;
      if (mounted) setState(() => aiCode = r['code'] as String?);
    } catch (_) {
      if (mounted) say(context, "Couldn't get your code. Try again.");
    }
  }

  final name = TextEditingController();
  final current = TextEditingController(),
      next = TextEditingController(),
      again = TextEditingController();
  final recoveryPw = TextEditingController(),
      deletePw = TextEditingController();
  String busy = '';
  String err = '';
  String done = '';
  String? recovery;
  String? print;
  Map<String, dynamic>? billing;
  bool confirmDelete = false;

  @override
  void initState() {
    super.initState();
    name.text = (session.user['name'] as String?) ?? '';
    session.myFingerprint().then(
      (v) => mounted ? setState(() => print = v) : null,
      onError: (_) {},
    );
    session.api
        .call('GET', '/billing')
        .then(
          (v) => mounted
              ? setState(() => billing = (v as Map).cast<String, dynamic>())
              : null,
          onError: (_) {},
        );
  }

  @override
  void dispose() {
    for (final c in [name, current, next, again, recoveryPw, deletePw]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(String what, Future<void> Function() work) async {
    setState(() {
      busy = what;
      err = '';
      done = '';
    });
    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(
          () => err = e is ApiError || e is FormatException
              ? '$e'.replaceFirst('FormatException: ', '')
              : "That didn't work. Try again.",
        );
      }
    }
    if (mounted) setState(() => busy = '');
  }

  // Every list you can open here, decrypted on this phone, as a file to save or send anywhere.
  Future<void> export(bool csv) => run(csv ? 'csv' : 'json', () async {
    final lists = widget.store.all
        .where((l) => l.kind != 'goals' && l.kind != 'bin')
        .toList();
    final day = DateTime.now().toIso8601String().substring(0, 10);
    String text;
    if (csv) {
      String cell(Object? v) {
        final s = v?.toString() ?? '';
        return RegExp(r'[",\r\n]').hasMatch(s)
            ? '"${s.replaceAll('"', '""')}"'
            : s;
      }

      const pri = ['', 'high', 'medium', 'low'];
      final rows = [
        [
          'workspace',
          'list',
          'task',
          'step of',
          'done',
          'due',
          'estimate (min)',
          'priority',
          'repeat',
        ],
        for (final l in lists)
          for (final t in l.tasks)
            for (final x in [
              t,
              ...((t['sub'] as List?) ?? const []).cast<Map<String, dynamic>>(),
            ])
              [
                'Personal',
                l.kind == 'ideas' ? '${l.name} (ideas)' : l.name,
                x['title'],
                identical(x, t) ? '' : t['title'],
                x['done'] == true ? 'yes' : 'no',
                x['due'],
                x['est'],
                pri[(x['pri'] as int?) ?? 0],
                x['rep'],
              ],
      ];
      text = '${rows.map((r) => r.map(cell).join(',')).join('\r\n')}\r\n';
    } else {
      text = const JsonEncoder.withIndent('  ').convert({
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'workspaces': [
          {
            'name': 'Personal',
            'lists': [
              for (final l in lists)
                {
                  'name': l.name,
                  if (l.kind == 'ideas') 'ideas': true,
                  'tasks': l.tasks,
                },
            ],
            'goals': widget.store.items,
          },
        ],
      });
    }
    final f = File(
      '${(await getTemporaryDirectory()).path}/todone-$day.${csv ? 'csv' : 'json'}',
    );
    await f.writeAsString(text);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], subject: 'todone export, $day'),
    );
  });

  // ── Sheets: each setting opens its own small sheet ──
  Future<void> sheet(
    String title,
    Widget Function(BuildContext, StateSetter) body,
  ) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset(ctx)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title.toUpperCase(),
              style: display(30, color: Tone.of(ctx).ink),
            ),
            const SizedBox(height: 14),
            body(ctx, set),
          ],
        ),
      ),
    ),
  );

  // Runs a sheet's action: busy while it works, the error under it if it fails.
  Future<bool> act(
    StateSetter set,
    String what,
    Future<void> Function() work,
  ) async {
    set(() {
      busy = what;
      err = '';
    });
    try {
      await work();
      set(() => busy = '');
      return true;
    } catch (e) {
      set(() {
        busy = '';
        err = e is ApiError || e is FormatException
            ? '$e'.replaceFirst('FormatException: ', '')
            : "That didn't work. Try again.";
      });
      return false;
    }
  }

  Widget field(
    TextEditingController c,
    String hint, {
    bool secret = true,
    bool auto = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      obscureText: secret,
      autofocus: auto,
      style: body(color: Tone.of(context).ink),
      decoration: InputDecoration(hintText: hint),
    ),
  );

  Widget errLine() => err.isEmpty
      ? const SizedBox()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            err,
            style: body(weight: FontWeight.w700, color: Fill.hot),
          ),
        );

  void editName() {
    err = '';
    sheet(
      'Your name',
      (ctx, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field(name, 'Your name', secret: false, auto: true),
          errLine(),
          StickerButton(
            label: 'Save',
            fill: Fill.lime,
            expand: true,
            busy: busy == 'name',
            onTap: () async {
              if (await act(set, 'name', () => session.setName(name.text)) &&
                  ctx.mounted)
                Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void colours() => sheet('Colours', (ctx, set) {
    Widget swatch(
      String? id,
      String label_,
      Color ground,
      Color ink,
      List<Color> chips,
    ) {
      final v = themePick.value;
      final on = v == id || (id == null && (v == 'day' || v == 'night'));
      return Semantics(
        button: true,
        selected: on,
        label: label_,
        excludeSemantics: true,
        child: InkWell(
          onTap: () {
            themePick.value = id;
            set(() {});
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: ground,
              border: Border.all(
                color: on ? Fill.hot : Fill.black,
                width: on ? 3.5 : 2.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    for (final c in chips)
                      Container(
                        width: 22,
                        height: 22,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: c,
                          border: Border.all(color: Fill.black, width: 2),
                        ),
                      ),
                    const Spacer(),
                    if (on) Icon(Icons.check_rounded, color: ink, size: 20),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  label_,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: label(size: 14, color: ink),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final tone = Tone.of(ctx);
    return tileGrid([
      swatch(null, 'Follow the phone', tone.ground, tone.ink, const [
        Color(0xFFD4F04A),
        Color(0xFFF8DC85),
        Color(0xFFF2A7C6),
      ]),
      for (final th in themes)
        swatch(th.id, th.name, th.tone.ground, th.tone.ink, [
          for (final c in th.fills.take(3)) Color(c),
        ]),
    ]);
  });

  void connectAi() {
    err = '';
    if (aiCode == null) loadCode();
    sheet('Connect an AI', (ctx, set) {
      final t = Tone.of(ctx);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Claude, ChatGPT, Cursor or another AI app on your computer can read and change your readable lists. Each app asks for this code; the steps are on todone.today in Account.',
            style: body(size: 15, color: t.ink2),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Fill.butter,
              border: Border.all(color: Fill.black, width: 2.5),
            ),
            child: SelectableText(
              aiCode ?? 'Getting your code…',
              style: label(size: 15, color: Fill.black),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: StickerButton(
                  label: 'Copy',
                  icon: Icons.copy_rounded,
                  fill: Fill.lime,
                  expand: true,
                  onTap: aiCode == null
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: aiCode!));
                          say(ctx, 'Copied.');
                        },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StickerButton(
                  label: 'New code',
                  icon: Icons.refresh_rounded,
                  fill: Fill.cream,
                  expand: true,
                  onTap: () async {
                    if (await ask(
                      ctx,
                      title: 'Make a new code?',
                      text: 'Your AI apps stop working until you paste the new code in.',
                      yes: 'Make a new code',
                    )) {
                      await loadCode(fresh: true);
                      set(() {});
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => launchUrl(
              Uri.parse('$apiBase/app'),
              mode: LaunchMode.externalApplication,
            ),
            icon: Icon(Icons.open_in_new_rounded, color: t.ink, size: 18),
            label: Text('Steps for each app', style: label(color: t.ink)),
          ),
        ],
      );
    });
  }

  void changePassword() {
    err = '';
    sheet(
      'Change password',
      (ctx, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field(current, 'Current password', auto: true),
          field(next, 'New password (8 or more characters)'),
          field(again, 'New password again'),
          errLine(),
          StickerButton(
            label: busy == 'pw' ? 'Saving…' : 'Change password',
            fill: Fill.lime,
            expand: true,
            busy: busy == 'pw',
            onTap: () async {
              final ok = await act(set, 'pw', () async {
                if (next.text.length < 8)
                  throw ApiError(
                    'The new password needs 8 or more characters.',
                  );
                if (next.text != again.text)
                  throw ApiError("The two new passwords don't match.");
                await session.changePassword(current.text, next.text);
              });
              if (ok && ctx.mounted) {
                for (final c in [current, next, again]) {
                  c.clear();
                }
                Navigator.pop(ctx);
                say(
                  context,
                  'Password changed. Other devices have been signed out.',
                );
              }
            },
          ),
          const SizedBox(height: 10),
          Text(
            'Forgotten it? Sign out, then “Forgot password?”. You need your recovery key to keep your lists.',
            style: body(size: 13.5, color: Tone.of(ctx).ink2),
          ),
        ],
      ),
    );
  }

  void recoveryKey() {
    err = '';
    recovery = null;
    sheet('Recovery key', (ctx, set) {
      final t = Tone.of(ctx);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "Your lists are locked on this phone before they're saved. Only your password or your recovery key opens them; we can't reset them for you.",
            style: body(size: 15, color: t.ink2),
          ),
          const SizedBox(height: 14),
          if (recovery != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Fill.butter,
                border: Border.all(color: Fill.black, width: 2.5),
              ),
              child: SelectableText(
                recovery!,
                style: label(size: 16, color: Fill.black),
              ),
            ),
            const SizedBox(height: 10),
            StickerButton(
              label: 'Copy',
              icon: Icons.copy_rounded,
              fill: Fill.lime,
              expand: true,
              onTap: () {
                Clipboard.setData(ClipboardData(text: recovery!));
                say(ctx, 'Copied. Keep it in your password manager.');
              },
            ),
          ] else ...[
            field(recoveryPw, 'Your password', auto: true),
            errLine(),
            Row(
              children: [
                Expanded(
                  child: StickerButton(
                    label: busy == 'show' ? 'Unlocking…' : 'Show it',
                    fill: Fill.lime,
                    expand: true,
                    busy: busy == 'show',
                    onTap: () async {
                      String? k;
                      if (await act(
                        set,
                        'show',
                        () async =>
                            k = await session.showRecovery(recoveryPw.text),
                      )) {
                        recoveryPw.clear();
                        set(() => recovery = k);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StickerButton(
                    label: busy == 'new' ? 'Making…' : 'Make a new one',
                    fill: Fill.cream,
                    expand: true,
                    busy: busy == 'new',
                    onTap: () async {
                      if (!await ask(
                        ctx,
                        title: 'A new recovery key?',
                        text: 'The old key stops working straight away. Save the new one somewhere safe.',
                        yes: 'Make a new one',
                        fill: Fill.lime,
                      )) {
                        return;
                      }
                      String? k;
                      if (await act(
                        set,
                        'new',
                        () async =>
                            k = await session.makeRecovery(recoveryPw.text),
                      )) {
                        recoveryPw.clear();
                        set(() => recovery = k);
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
          if (print != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(LucideIcons.fingerprint, size: 18, color: t.ink2),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Fingerprint $print: teammates see it too, so they can check the key is yours.',
                    style: body(size: 13.5, color: t.ink2),
                  ),
                ),
              ],
            ),
          ],
        ],
      );
    });
  }

  void exportSheet() {
    err = '';
    sheet(
      'Export',
      (ctx, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Every list, unlocked on this phone, as a file to save or send.',
            style: body(size: 15, color: Tone.of(ctx).ink2),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: StickerButton(
                  label: 'JSON',
                  icon: LucideIcons.fileJson,
                  fill: Fill.butter,
                  expand: true,
                  onTap: () => export(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StickerButton(
                  label: 'Spreadsheet',
                  icon: LucideIcons.sheet,
                  fill: Fill.butter,
                  expand: true,
                  onTap: () => export(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void deleteAccount() {
    err = '';
    sheet(
      'Delete account',
      (ctx, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Deletes your account, your lists and your settings, for good. Teams only you are in go too. Export first if you want to keep anything.',
            style: body(size: 15, color: Tone.of(ctx).ink2),
          ),
          const SizedBox(height: 14),
          field(deletePw, 'Your password', auto: true),
          errLine(),
          StickerButton(
            label: busy == 'delete' ? 'Deleting…' : 'Delete everything',
            fill: Fill.hot,
            expand: true,
            busy: busy == 'delete',
            onTap: () async {
              if (await act(
                    set,
                    'delete',
                    () => session.deleteAccount(deletePw.text),
                  ) &&
                  ctx.mounted)
                Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.store.session,
        widget.store,
        themePick,
        if (widget.reminders != null) widget.reminders!,
      ]),
      builder: (context, _) {
        final user = session.user;
        final level = (billing?['level'] as String?) ?? 'free';
        final usage = billing?['usage'] as Map?;
        final readable = privacyThings(widget.store)
            .where((l) => l.plain)
            .length;
        final r = widget.reminders;

        // One setting: an icon, its name, what it's set to, and a chevron (or a switch).
        Widget row(
          IconData icon,
          String title, {
          String? value,
          VoidCallback? onTap,
          Widget? trailing,
          Color? color,
        }) => Semantics(
          button: onTap != null,
          label: value == null ? title : '$title, $value',
          excludeSemantics: trailing == null,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: color ?? t.ink),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: label(size: 16, color: color ?? t.ink),
                    ),
                  ),
                  if (value != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: body(size: 14.5, color: t.ink2),
                      ),
                    ),
                  if (trailing != null)
                    trailing
                  else if (onTap != null)
                    Icon(Icons.chevron_right_rounded, color: t.ink2),
                ],
              ),
            ),
          ),
        );
        // A group of rows on one card, its name above.
        Widget group(String title, List<Widget> rows) => Padding(
          padding: const EdgeInsets.only(top: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  title.toUpperCase(),
                  style: label(
                    size: 12.5,
                    color: t.ink2,
                  ).copyWith(letterSpacing: 1),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: t.raise,
                  border: Border.all(color: t.hair, width: 2),
                ),
                child: Column(
                  children: [
                    for (final (i, w) in rows.indexed) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: t.hair,
                          indent: 50,
                        ),
                      w,
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
        final theme = themeById(themePick.value)?.name ?? 'Follow the phone';

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            // Who you are; tap to change your name.
            InkWell(
              onTap: editName,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: t.raise,
                  border: Border.all(color: t.hair, width: 2),
                ),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Fill.black, width: 2.5),
                      ),
                      child: Avatar(user: user, size: 58),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ((user['name'] as String?)?.isNotEmpty ?? false)
                                ? user['name'] as String
                                : 'Add your name',
                            style: label(size: 18, color: t.ink),
                          ),
                          Text(
                            session.email ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: body(size: 14.5, color: t.ink2),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                user['emailVerified'] == true
                                    ? LucideIcons.badgeCheck
                                    : LucideIcons.mailWarning,
                                size: 16,
                                color: user['emailVerified'] == true
                                    ? t.ink2
                                    : Fill.hot,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                user['emailVerified'] == true
                                    ? 'Email confirmed'
                                    : 'Email not confirmed',
                                style: body(
                                  size: 13,
                                  weight: FontWeight.w600,
                                  color: user['emailVerified'] == true
                                      ? t.ink2
                                      : Fill.hot,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Icon(LucideIcons.pencil, size: 18, color: t.ink2),
                  ],
                ),
              ),
            ),
            group('Look', [
              row(LucideIcons.palette, 'Colours', value: theme, onTap: colours),
            ]),
            if (r != null)
              group('Reminders', [
                row(
                  LucideIcons.bell,
                  'Daily summary at 8',
                  value: r.state == ReminderState.blocked
                      ? 'Blocked in Android settings'
                      : null,
                  trailing: Switch(
                    value: r.state == ReminderState.on,
                    activeTrackColor: Fill.lime,
                    onChanged: (v) => v ? r.turnOn() : r.turnOff(),
                  ),
                ),
                if (r.state == ReminderState.on)
                  row(LucideIcons.bellRing, 'Send a test', onTap: r.test),
              ]),
            group('Your data', [
              row(
                LucideIcons.lock,
                'Privacy',
                value: readable == 0 ? 'All encrypted' : '$readable readable',
                onTap: () async {
                  await openPrivacy(context, widget.store);
                  if (mounted) setState(() {});
                },
              ),
              row(LucideIcons.bot, 'Connect an AI', onTap: connectAi),
              row(
                LucideIcons.download,
                'Export',
                value: 'JSON or spreadsheet',
                onTap: exportSheet,
              ),
            ]),
            group('Security', [
              row(
                LucideIcons.keyRound,
                'Change password',
                onTap: changePassword,
              ),
              row(LucideIcons.lifeBuoy, 'Recovery key', onTap: recoveryKey),
            ]),
            group('Plan', [
              row(
                LucideIcons.gem,
                level[0].toUpperCase() + level.substring(1),
                value: usage?['listLimit'] is num
                    ? '${usage!['lists']} of ${usage['listLimit']} lists'
                    : null,
                onTap: () => launchUrl(
                  Uri.parse('$site/pricing'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ]),
            group('Account', [
              row(
                LucideIcons.logOut,
                'Sign out',
                onTap: () async {
                  if (await ask(
                    context,
                    title: 'Sign out?',
                    text: "You'll need your todone password to unlock your lists here again.",
                    yes: 'Sign out',
                    fill: Fill.butter,
                  )) {
                    session.signOut();
                  }
                },
              ),
              row(
                LucideIcons.trash2,
                'Delete account',
                color: Fill.hot,
                onTap: deleteAccount,
              ),
            ]),
            const SizedBox(height: 22),
            Center(
              child: Text(
                'todone for Android v$appVersion',
                style: body(size: 13, color: t.ink2),
              ),
            ),
          ],
        );
      },
    );
  }
}
