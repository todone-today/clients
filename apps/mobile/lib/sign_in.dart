import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'session.dart';
import 'theme.dart';
import 'widgets.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.session});
  final Session session;
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  bool hidden = true;
  String? error;
  String mode =
      'in'; // 'in', 'up' (make an account) or 'reset' (forgot password)
  bool agree = false, sent = false;
  String? recovery; // shown once, right after making an account

  Future<void> go() async {
    if (busy) return;
    if (!email.text.contains('@') ||
        (mode != 'reset' && password.text.isEmpty)) {
      setState(
        () => error = mode == 'reset'
            ? 'Type your email.'
            : 'Type your email and password.',
      );
      return;
    }
    if (mode == 'up' && password.text.length < 8) {
      setState(() => error = 'At least 8 characters.');
      return;
    }
    if (mode == 'up' && !agree) {
      setState(() => error = 'Tick the box to agree first.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (mode == 'reset') {
        await widget.session.requestReset(email.text);
        if (mounted) setState(() => sent = true);
      } else if (mode == 'up') {
        final k = await widget.session.signUp(email.text, password.text);
        if (mounted) setState(() => recovery = k);
      } else {
        await widget.session.signIn(email.text, password.text);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiError || e is FormatException
              ? e.toString().replaceFirst('FormatException: ', '')
              : 'Something went wrong. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void switchTo(String m) => setState(() {
    mode = m;
    error = null;
    sent = false;
  });

  // The recovery key, once: the only way back into encrypted lists if the password is forgotten.
  Widget recoveryScreen(Tone t) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
        children: [
          Text('SAVE YOUR\nRECOVERY KEY', style: display(48, color: t.ink)),
          const SizedBox(height: 12),
          Text(
            "Your lists are locked so only you can read them. If you ever forget your password, this key is the only way back in. We can't reset it for you.",
            style: body(color: t.ink2),
          ),
          const SizedBox(height: 18),
          Sticker(
            fill: Fill.butter,
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              recovery!,
              style: label(size: 18, color: Fill.black).copyWith(height: 1.5),
            ),
          ),
          const SizedBox(height: 14),
          StickerButton(
            label: 'Copy',
            icon: Icons.copy_rounded,
            expand: true,
            onTap: () {
              Clipboard.setData(ClipboardData(text: recovery!));
              say(context, 'Copied. Keep it in your password manager.');
            },
          ),
          const SizedBox(height: 10),
          StickerButton(
            label: "I've saved it",
            fill: Fill.lime,
            expand: true,
            onTap: widget.session.enter,
          ),
          const SizedBox(height: 12),
          Text(
            'You can see it again in Account, with your password.',
            style: body(size: 13.5, color: t.ink2),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    if (recovery != null) return recoveryScreen(t);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Text(brand, style: display(34, color: t.ink)),
            const SizedBox(height: 28),
            // The lead note: the one lime sticker on the screen, holding the headline.
            Sticker(
              fill: Fill.lime,
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200),
                    style: display(
                      MediaQuery.viewInsetsOf(context).bottom > 0 ? 36 : 58,
                      color: Fill.black,
                    ),
                    child: const Text('TODOS.\nDONE RIGHT.'),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Your lists, on your phone. Locked so only you can read them.',
                    style: body(
                      size: 16,
                      weight: FontWeight.w600,
                      color: Fill.black,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text(
              mode == 'up'
                  ? 'MAKE AN ACCOUNT'
                  : mode == 'reset'
                  ? 'RESET PASSWORD'
                  : 'WELCOME BACK',
              style: display(32, color: t.ink),
            ),
            const SizedBox(height: 14),
            AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Email', style: label(color: t.ink)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    style: body(color: t.ink),
                  ),
                  if (mode == 'reset' && error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: body(
                        size: 14,
                        weight: FontWeight.w600,
                        color: Fill.hot,
                      ),
                    ),
                  ],
                  if (mode != 'reset') ...[
                    const SizedBox(height: 18),
                    Text('Password', style: label(color: t.ink)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: password,
                      obscureText: hidden,
                      autofillHints: [
                        mode == 'up'
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => go(),
                      style: body(color: t.ink),
                      decoration: InputDecoration(
                        errorText: error,
                        errorMaxLines: 3,
                        errorStyle: body(
                          size: 14,
                          weight: FontWeight.w600,
                          color: Fill.hot,
                        ),
                        suffixIcon: IconButton(
                          tooltip: hidden ? 'Show password' : 'Hide password',
                          icon: Icon(
                            hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: t.ink2,
                          ),
                          onPressed: () => setState(() => hidden = !hidden),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => switchTo(mode == 'reset' ? 'in' : 'reset'),
                child: Text(
                  mode == 'reset' ? 'Back to sign in' : 'Forgot password?',
                  style: label(color: t.ink)
                      .copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
            if (mode == 'up') ...[
              Text(
                "This password locks your lists so only you can read them. We never see it, so pick one you'll remember. You'll get a recovery key next, just in case.",
                style: body(size: 13.5, color: t.ink2),
              ),
              CheckboxListTile(
                value: agree,
                onChanged: (v) => setState(() => agree = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text.rich(
                  TextSpan(
                    style: body(size: 14, color: t.ink),
                    children: [
                      const TextSpan(
                        text: "I'm 13 or older (with a parent's OK if under 18) and agree to the ",
                      ),
                      TextSpan(
                        text: 'Terms',
                        style: const TextStyle(
                          decoration: TextDecoration.underline,
                        ),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () => launchUrl(Uri.parse('$site/terms')),
                      ),
                      const TextSpan(text: ' and '),
                      TextSpan(
                        text: 'Privacy Policy',
                        style: const TextStyle(
                          decoration: TextDecoration.underline,
                        ),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () => launchUrl(Uri.parse('$site/privacy')),
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
              ),
            ],
            if (mode == 'reset')
              Text(
                sent
                    ? "If that email has an account, a link is on its way. It works for an hour. You'll need your recovery key to keep your lists."
                    : "We'll email you a link. Your lists are end-to-end encrypted, so keeping them needs the recovery key you saved when you signed up.",
                style: body(size: 14, color: t.ink2),
              ),
            const SizedBox(height: 8),
            if (!(mode == 'reset' && sent))
              StickerButton(
                label: busy
                    ? (mode == 'up'
                          ? 'Making your account…'
                          : mode == 'reset'
                          ? 'Sending…'
                          : 'Unlocking your lists…')
                    : (mode == 'up'
                          ? 'Make my account'
                          : mode == 'reset'
                          ? 'Send the link'
                          : 'Sign in'),
                fill: Fill.lime,
                busy: busy,
                expand: true,
                onTap: go,
              ),
            const SizedBox(height: 14),
            if (mode == 'in') ...[
              Text(
                'Your password never leaves this phone. It unlocks your lists here.',
                style: body(size: 13.5, color: t.ink2),
              ),
              const SizedBox(height: 8),
              Text(
                'Signed up with Google or Discord? Set a password on todone.today first.',
                style: body(size: 13.5, color: t.ink2),
              ),
            ],
            const SizedBox(height: 24),
            Divider(color: t.hair),
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => switchTo(mode == 'up' ? 'in' : 'up'),
              child: Text(
                mode == 'up'
                    ? 'Have an account? Sign in'
                    : 'New here? Make an account',
                style: label(
                  size: 16,
                  color: t.ink,
                ).copyWith(decoration: TextDecoration.underline),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
