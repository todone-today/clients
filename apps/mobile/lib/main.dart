import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge to edge: the app's own ground and tab bar run under the status and gesture bars.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const TodoneApp());
}

class TodoneApp extends StatefulWidget {
  const TodoneApp({super.key});
  @override
  State<TodoneApp> createState() => _TodoneAppState();
}

class _TodoneAppState extends State<TodoneApp> with WidgetsBindingObserver {
  final session = Session();
  late final store = Store(session);
  String? started; // the user the store was started for

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session.addListener(_sessionChanged);
    session.restore();
    // As on the web (ThemeToggle.tsx): the phone's own setting until you pick Day or Night, then your pick.
    SharedPreferences.getInstance().then((p) {
      final v = p.getString('theme');
      themePick.value = v == 'day' || v == 'night' || themeById(v) != null
          ? v
          : null;
      applyFills(themePick.value);
      themePick.addListener(_themeChanged);
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  // Account → Appearance changed it: show it, and remember it.
  void _themeChanged() {
    applyFills(themePick.value);
    setState(() {});
    final v = themePick.value;
    SharedPreferences.getInstance().then(
      (p) => v == null ? p.remove('theme') : p.setString('theme', v),
    );
  }

  void _sessionChanged() {
    if (session.signedIn && started != session.userId) {
      started = session.userId;
      store.start();
    } else if (!session.signedIn) {
      started = null;
      store.all = [];
    }
    setState(() {});
  }

  ColourTheme? get picked => themeById(themePick.value);
  bool get dark =>
      picked?.dark ??
      (themePick.value == null
          ? WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark
          : themePick.value == 'night');

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    // Status and gesture bars: light icons on Night, dark on Day, over the app's own colours.
    value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
        ),
    child: MaterialApp(
      title: brand,
      debugShowCheckedModeBanner: false,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      // A colour theme sets the fills (applyFills) and its own ground and ink; otherwise Day or Night.
      theme: themeFor(picked?.tone ?? Tone.day, Brightness.light),
      darkTheme: themeFor(picked?.tone ?? Tone.night, Brightness.dark),
      home: !session.ready
          ? const Scaffold(
              body: Center(child: Logo(size: 40)),
            ) // never a blank screen
          : session.signedIn
          ? Shell(store: store)
          : SignInScreen(session: session),
    ),
  );
}
