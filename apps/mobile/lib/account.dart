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

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return ListenableBuilder(
      listenable: widget.store.session,
      builder: (context, _) {
        final user = session.user;
        Widget section(String title, List<Widget> children, {IconData? icon}) =>
            Padding(
              padding: const EdgeInsets.only(top: 26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(color: t.hair),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: t.ink),
                        const SizedBox(width: 8),
                      ],
                      Text(title, style: label(size: 18, color: t.ink)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ...children,
                ],
              ),
            );
        Widget pw(TextEditingController c, String hint) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: c,
            obscureText: true,
            style: body(color: t.ink),
            decoration: InputDecoration(hintText: hint),
          ),
        );
        Widget p(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(text, style: body(size: 15, color: t.ink)),
        );
        final level = (billing?['level'] as String?) ?? 'free';
        final usage = billing?['usage'] as Map?;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            Text('ACCOUNT', style: display(56, color: t.ink)),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Fill.black, width: 2.5),
                    boxShadow: [
                      BoxShadow(color: t.shadow, offset: const Offset(4, 4)),
                    ],
                  ),
                  child: Avatar(user: user, size: 60),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((user['name'] as String?)?.isNotEmpty ?? false)
                        Text(
                          user['name'] as String,
                          style: label(size: 17, color: t.ink),
                        ),
                      Text(
                        session.email ?? '',
                        style: body(size: 15, color: t.ink),
                      ),
                      Text(
                        user['emailVerified'] == true
                            ? 'Email confirmed'
                            : 'Email not confirmed yet',
                        style: body(
                          size: 13.5,
                          color: user['emailVerified'] == true
                              ? t.ink2
                              : Fill.hot,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (err.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  err,
                  style: body(weight: FontWeight.w700, color: Fill.hot),
                ),
              ),
            if (done.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  done,
                  style: body(weight: FontWeight.w700, color: t.ink),
                ),
              ),
            section('Your name', [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: name,
                      maxLength: 80,
                      style: body(color: t.ink),
                      decoration: const InputDecoration(counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 10),
                  StickerButton(
                    label: busy == 'name' ? 'Saving…' : 'Save',
                    busy: busy == 'name',
                    onTap: () => run('name', () async {
                      if (name.text.trim().isEmpty) return;
                      await session.setName(name.text);
                      done = 'Name saved.';
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              p('To change your email, write to us.'),
            ]),
            // How the app looks: the web app's six colour themes, each a little page in its own colours, or the
            // phone's own light or dark setting.
            section('Colours', [
              ValueListenableBuilder<String?>(
                valueListenable: themePick,
                builder: (_, v, _) {
                  Widget swatch(
                    String? id,
                    String name,
                    Color ground,
                    Color ink,
                    List<Color> chips,
                  ) {
                    final on =
                        v == id || (id == null && (v == 'day' || v == 'night'));
                    return Semantics(
                      button: true,
                      selected: on,
                      label: name,
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => themePick.value = id,
                        child: Container(
                          width: 150,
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
                                        border: Border.all(
                                          color: Fill.black,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  const Spacer(),
                                  if (on)
                                    Icon(
                                      Icons.check_rounded,
                                      color: ink,
                                      size: 20,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(name, style: label(size: 14, color: ink)),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      swatch(
                        null,
                        'Follow the phone',
                        Tone.of(context).ground,
                        Tone.of(context).ink,
                        const [
                          Color(0xFFD4F04A),
                          Color(0xFFF8DC85),
                          Color(0xFFF2A7C6),
                        ],
                      ),
                      for (final t in themes)
                        swatch(t.id, t.name, t.tone.ground, t.tone.ink, [
                          for (final c in t.fills.take(3)) Color(c),
                        ]),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              p(
                '“Follow the phone” is dark or light with your phone. Tasks, goals and rewards take each theme’s colours.',
              ),
            ]),
            section('Connect an AI', [
              p(
                'Let Claude, ChatGPT, Cursor or another AI app on your computer read and change your readable lists. The steps for each app are on todone.today in Account; they ask for this code.',
              ),
              const SizedBox(height: 10),
              if (aiCode == null)
                StickerButton(
                  label: 'Show my code',
                  icon: Icons.key_rounded,
                  onTap: loadCode,
                )
              else ...[
                SelectableText(
                  aiCode!,
                  style: label(size: 15, color: Tone.of(context).ink),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    StickerButton(
                      label: 'Copy',
                      icon: Icons.copy_rounded,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: aiCode!));
                        say(context, 'Copied.');
                      },
                    ),
                    StickerButton(
                      label: 'Make a new code',
                      onTap: () async {
                        if (await ask(
                          context,
                          title: 'Make a new code?',
                          text: 'Your AI apps stop working until you paste the new code in.',
                          yes: 'Make a new code',
                        )) {
                          await loadCode(fresh: true);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ]),
            section('Privacy', [
              p(privacySummary(widget.store)),
              const SizedBox(height: 10),
              StickerButton(
                label: "Choose what's readable",
                icon: Icons.lock_outline_rounded,
                onTap: () async {
                  await openPrivacy(context, widget.store);
                  if (mounted) setState(() {});
                },
              ),
            ]),
            if (widget.reminders != null)
              section('Reminders on this phone', [
                ListenableBuilder(
                  listenable: widget.reminders!,
                  builder: (context, _) {
                    final r = widget.reminders!;
                    final on = r.state == ReminderState.on;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        p(
                          on
                              ? "On: a nudge 15 minutes before a task's time, and at 8 the day's summary."
                              : r.state == ReminderState.blocked
                              ? "Blocked in Android settings → Apps → todone → Notifications."
                              : 'Off.',
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            if (on) ...[
                              StickerButton(
                                label: 'Send a test',
                                onTap: r.test,
                              ),
                              StickerButton(
                                label: 'Turn off',
                                fill: Fill.cream,
                                onTap: r.turnOff,
                              ),
                            ] else
                              StickerButton(
                                label: 'Turn on reminders',
                                icon: LucideIcons.bell,
                                fill: Fill.lime,
                                onTap: r.turnOn,
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ]),
            section('Plan & billing', [
              p(level[0].toUpperCase() + level.substring(1)),
              if (usage?['listLimit'] is num) ...[
                p('Lists: ${usage!['lists']} of ${usage['listLimit']}'),
                Container(
                  height: 12,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: t.ink, width: 2),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor:
                        ((usage['lists'] as num) / (usage['listLimit'] as num))
                            .clamp(0, 1)
                            .toDouble(),
                    child: Container(color: Fill.lime),
                  ),
                ),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: StickerButton(
                  label: 'See plans on the web',
                  icon: LucideIcons.gem,
                  fill: Fill.lime,
                  onTap: () => launchUrl(
                    Uri.parse('$site/pricing'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ]),
            section('Password', [
              pw(current, 'Current password'),
              pw(next, 'New password (8 or more characters)'),
              pw(again, 'New password again'),
              Align(
                alignment: Alignment.centerLeft,
                child: StickerButton(
                  label: busy == 'pw' ? 'Saving…' : 'Change password',
                  busy: busy == 'pw',
                  onTap: () => run('pw', () async {
                    if (next.text.length < 8) {
                      throw ApiError(
                        'The new password needs 8 or more characters.',
                      );
                    }
                    if (next.text != again.text) {
                      throw ApiError("The two new passwords don't match.");
                    }
                    await session.changePassword(current.text, next.text);
                    for (final c in [current, next, again]) {
                      c.clear();
                    }
                    done =
                        'Password changed. Other devices have been signed out.';
                  }),
                ),
              ),
              const SizedBox(height: 10),
              p(
                'Forgotten it? Use “Forgot password?” on todone.today, with your recovery key.',
              ),
            ]),
            section('End-to-end encryption', icon: LucideIcons.keyRound, [
              p(
                "Your lists are encrypted on this phone before they're saved; todone's servers only ever hold scrambled data. Only your password or your recovery key can open them. We can't, and can't reset them for you.",
              ),
              if (recovery != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Fill.butter,
                    border: Border.all(color: Fill.black, width: 2.5),
                  ),
                  child: SelectableText(
                    recovery!,
                    style: body(
                      size: 16,
                      weight: FontWeight.w700,
                      color: Fill.black,
                    ).copyWith(fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  children: [
                    StickerButton(
                      label: 'Share',
                      icon: LucideIcons.share2,
                      onTap: () => SharePlus.instance.share(
                        ShareParams(text: recovery!),
                      ),
                    ),
                    StickerButton(
                      label: 'Hide',
                      fill: Fill.cream,
                      onTap: () => setState(() => recovery = null),
                    ),
                  ],
                ),
              ] else ...[
                pw(recoveryPw, 'Your password, to see your recovery key'),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    StickerButton(
                      label: busy == 'show'
                          ? 'Unlocking…'
                          : 'Show recovery key',
                      busy: busy == 'show',
                      onTap: () => run('show', () async {
                        recovery = await session.showRecovery(recoveryPw.text);
                        recoveryPw.clear();
                      }),
                    ),
                    StickerButton(
                      label: busy == 'new' ? 'Making…' : 'Make a new one',
                      fill: Fill.cream,
                      busy: busy == 'new',
                      onTap: () async {
                        if (!await ask(
                          context,
                          title: 'A new recovery key?',
                          text: 'The old key stops working straight away. Save the new one somewhere safe.',
                          yes: 'Make a new one',
                          fill: Fill.lime,
                        )) {
                          return;
                        }
                        run('new', () async {
                          recovery = await session.makeRecovery(
                            recoveryPw.text,
                          );
                          recoveryPw.clear();
                        });
                      },
                    ),
                  ],
                ),
              ],
              if (print != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: p(
                    "Your key's fingerprint: $print. When a teammate confirms you, they see this too; if it matches, the key is really yours.",
                  ),
                ),
            ]),
            section('Export everything', [
              p(
                'Every list on this phone, decrypted here. JSON keeps it all; CSV opens in any spreadsheet.',
              ),
              Wrap(
                spacing: 10,
                children: [
                  StickerButton(
                    label: busy == 'json' ? 'Exporting…' : 'JSON',
                    icon: LucideIcons.download,
                    busy: busy == 'json',
                    onTap: () => export(false),
                  ),
                  StickerButton(
                    label: busy == 'csv' ? 'Exporting…' : 'CSV',
                    icon: LucideIcons.download,
                    busy: busy == 'csv',
                    onTap: () => export(true),
                  ),
                ],
              ),
            ]),
            section('Sign out', [
              p(
                "You'll need your todone password to unlock your lists here again.",
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: StickerButton(
                  label: 'Sign out',
                  icon: LucideIcons.logOut,
                  fill: Fill.cream,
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
              ),
            ]),
            section('Delete account', [
              p(
                'Deletes your account, your lists and your settings, for good. Teams only you are in go too. Export first if you want to keep anything.',
              ),
              if (!confirmDelete)
                Align(
                  alignment: Alignment.centerLeft,
                  child: StickerButton(
                    label: 'Delete my account…',
                    fill: Fill.cream,
                    onTap: () => setState(() => confirmDelete = true),
                  ),
                )
              else ...[
                pw(deletePw, 'Your password'),
                Wrap(
                  spacing: 10,
                  children: [
                    StickerButton(
                      label: busy == 'delete'
                          ? 'Deleting…'
                          : 'Delete everything',
                      fill: Fill.hot,
                      busy: busy == 'delete',
                      onTap: () => run(
                        'delete',
                        () => session.deleteAccount(deletePw.text),
                      ),
                    ),
                    StickerButton(
                      label: 'Keep my account',
                      fill: Fill.cream,
                      onTap: () => setState(() => confirmDelete = false),
                    ),
                  ],
                ),
              ],
            ]),
            const SizedBox(height: 26),
            Text(
              'todone for Android v$appVersion',
              style: body(size: 13, color: t.ink2),
            ),
          ],
        );
      },
    );
  }
}
