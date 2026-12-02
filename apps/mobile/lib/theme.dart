// The Sticker Stack (clients/DESIGN.md), on a phone: a near-black ground (cream by day), flat sticker fills with a
// 2.5px black keyline, hard offset shadows with no blur, square corners everywhere, condensed uppercase display
// type over a sturdy grotesk. The app holds still: nothing tilts; the checkbox is the only thing that wobbles.
import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

// The working name, kept in one place so it's easy to change (as brand.ts on the web).
const brand = 'todone';

class Fill {
  static const black = Color(0xFF0B0B0B);
  static const cream = Color(0xFFFFF8EF);
  static const hot = Color(0xFFFF2E63);
  // The sticker fills: each colour theme has its own (web globals.css [data-theme]); applyTheme sets them.
  static Color lime = _lime,
      butter = _butter,
      pink = _pink,
      peri = _peri,
      cyan = _cyan;
  static Color orange = _orange, peach = _peach, aqua = _aqua;
  static const _lime = Color(0xFFD4F04A),
      _butter = Color(0xFFF8DC85),
      _pink = Color(0xFFF2A7C6);
  static const _peri = Color(0xFF8FA2FF),
      _cyan = Color(0xFF46E0EE),
      _orange = Color(0xFFFF6A2B);
  static const _peach = Color(0xFFFFBE86), _aqua = Color(0xFF00AFB9);
  // Note fills, in turn (Today and other mixed views). Lime is left out: it means done.
  static List<Color> get notes => [butter, peri, pink, cyan];
  // The web's note colours (listIcon.tsx NOTES), in its order: a list's and a note's colour come from its id.
  static List<Color> get palette => [
    butter,
    pink,
    cyan,
    lime,
    peri,
    orange,
    peach,
    aqua,
  ];
}

// The web app's six colour themes (ThemeToggle.tsx THEMES, globals.css): ground and ink, and the sticker fills in the
// order lime, butter, pink, peri, cyan, orange, peach, aqua. Night and Day (and following the phone) keep the
// original fills.
class ColourTheme {
  const ColourTheme(
    this.id,
    this.name,
    this.tone,
    this.fills, {
    this.dark = false,
  });
  final String id, name;
  final Tone tone;
  final List<int> fills;
  final bool dark;
}

Tone _t(int ground, int ink, int ink2, int raise, int hair, int shadow) => Tone(
  ground: Color(ground),
  ink: Color(ink),
  ink2: Color(ink2),
  raise: Color(raise),
  hair: Color(hair),
  shadow: Color(shadow),
);

final themes = [
  ColourTheme(
    'light',
    'Minimal Light',
    _t(0xFFF8F8F5, 0xFF202124, 0xFF5F6368, 0xFFFFFFFF, 0xFFE3E3DE, 0xFF6366F1),
    [
      0xFFA5B4FC,
      0xFFFDE68A,
      0xFFFBCFE8,
      0xFFC4B5FD,
      0xFFA5F3FC,
      0xFFFDBA74,
      0xFFFED7AA,
      0xFF5EEAD4,
    ],
  ),
  ColourTheme(
    'midnight',
    'Midnight Dark',
    _t(0xFF111318, 0xFFF3F4F6, 0xFFA3A8B4, 0xFF1C2029, 0xFF2B303B, 0xFFA78BFA),
    [
      0xFFC4B5FD,
      0xFFFDE68A,
      0xFFF9A8D4,
      0xFFA78BFA,
      0xFF67E8F9,
      0xFFFB923C,
      0xFFFDBA74,
      0xFF2DD4BF,
    ],
    dark: true,
  ),
  ColourTheme(
    'pastel',
    'Pastel',
    _t(0xFFFAF7FF, 0xFF2A2438, 0xFF6B6280, 0xFFFFFFFF, 0xFFE6DEF5, 0xFFB49AE8),
    [
      0xFFD9F99D,
      0xFFFEF3C7,
      0xFFFBCFE8,
      0xFFDDD6FE,
      0xFFA8DCCB,
      0xFFFECACA,
      0xFFFED7C3,
      0xFFB9E6F0,
    ],
  ),
  ColourTheme(
    'forest',
    'Forest',
    _t(0xFFF2F5EF, 0xFF26382C, 0xFF5B6E60, 0xFFFFFFFF, 0xFFD8E0D2, 0xFF477A57),
    [
      0xFFB5D99C,
      0xFFE9DFA7,
      0xFFE8C4B8,
      0xFFC3CFE0,
      0xFF9CC5A1,
      0xFFE3A587,
      0xFFECC9A0,
      0xFF8FC1B5,
    ],
  ),
  ColourTheme(
    'swiss',
    'Swiss',
    _t(0xFFF5F3EE, 0xFF171717, 0xFF55524C, 0xFFFFFFFF, 0xFFDEDAD1, 0xFF171717),
    [
      0xFFFF593D,
      0xFFFFD23F,
      0xFFF4A6B8,
      0xFF9FB4FF,
      0xFF8FD3C7,
      0xFFFF8A5B,
      0xFFFFC59E,
      0xFF4CC9C0,
    ],
  ),
  ColourTheme(
    'navy',
    'Midnight Blue',
    _t(0xFF101B2D, 0xFFF1F4F8, 0xFFA7B2C4, 0xFF192941, 0xFF273A57, 0xFFD6B56D),
    [
      0xFFD6B56D,
      0xFFF2DC9B,
      0xFFE6A8B5,
      0xFF9FB3E0,
      0xFF8CC7C2,
      0xFFE39B72,
      0xFFF0C49A,
      0xFF6FB8C9,
    ],
    dark: true,
  ),
];

ColourTheme? themeById(String? id) =>
    themes.where((t) => t.id == id).firstOrNull;

// Sets the sticker fills for a theme id ('day', 'night' or none: the original fills).
void applyFills(String? id) {
  final f =
      themeById(id)?.fills.map(Color.new).toList() ??
      const [
        Fill._lime,
        Fill._butter,
        Fill._pink,
        Fill._peri,
        Fill._cyan,
        Fill._orange,
        Fill._peach,
        Fill._aqua,
      ];
  Fill.lime = f[0];
  Fill.butter = f[1];
  Fill.pink = f[2];
  Fill.peri = f[3];
  Fill.cyan = f[4];
  Fill.orange = f[5];
  Fill.peach = f[6];
  Fill.aqua = f[7];
}

int _imul(int a, int b) {
  a &= 0xFFFFFFFF;
  b &= 0xFFFFFFFF;
  final lo = (a & 0xFFFF) * b;
  final hi = (((a >> 16) * b) & 0xFFFF) << 16;
  return (lo + hi) & 0xFFFFFFFF;
}

// FNV-1a then a final mix, exactly as the web's noteColor, so a list or note is the same colour everywhere.
int noteColor(String id) {
  var h = 2166136261;
  for (final c in id.codeUnits) {
    h = _imul(h ^ c, 16777619);
  }
  h = _imul(h ^ (h >> 16), 0x45d9f3b);
  h ^= h >> 16;
  return (h & 0xFFFFFFFF) % Fill.palette.length;
}

Color listColor(String id) => Fill.palette[noteColor(id)];

// Each note's colour from its id; one that would match either of the two before it takes the next free one.
Map<String, Color> noteColors(List<Map<String, dynamic>> tasks) {
  final out = <String, Color>{};
  final recent = <int>[];
  for (final t in tasks) {
    var c = noteColor(t['id'] as String);
    while (recent.contains(c)) {
      c = (c + 1) % Fill.palette.length;
    }
    out[t['id'] as String] = Fill.palette[c];
    recent.add(c);
    if (recent.length > 2) recent.removeAt(0);
  }
  return out;
}

// Ground, ink and the rest per theme: they trade places between Night and Day; sticker fills never change.
class Tone extends ThemeExtension<Tone> {
  const Tone({
    required this.ground,
    required this.ink,
    required this.ink2,
    required this.raise,
    required this.hair,
    required this.shadow,
  });
  final Color ground, ink, ink2, raise, hair, shadow;

  static const night = Tone(
    ground: Fill.black,
    ink: Fill.cream,
    ink2: Color(0xFFC9C2B8),
    raise: Color(0xFF171717),
    hair: Color(0xFF2C2C2C),
    shadow: Fill.cream,
  );
  static const day = Tone(
    ground: Fill.cream,
    ink: Fill.black,
    ink2: Color(0xFF4A4540),
    raise: Color(0xFFF3EADB),
    hair: Color(0xFFDDD2C0),
    shadow: Fill.black,
  );

  static Tone of(BuildContext context) => Theme.of(context).extension<Tone>()!;

  @override
  Tone copyWith() => this;
  @override
  Tone lerp(Tone? other, double t) => t < .5 ? this : (other ?? this);
}

TextStyle display(double size, {Color? color}) => GoogleFonts.bigShoulders(
  fontSize: size,
  fontWeight: FontWeight.w900,
  height: .86,
  letterSpacing: -.01 * size,
  color: color,
);
TextStyle body({
  double size = 16,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.45,
}) => GoogleFonts.schibstedGrotesk(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
);
TextStyle label({double size = 14, Color? color}) =>
    body(size: size, weight: FontWeight.w700, color: color, height: 1.2);

const square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);
const keyline = BorderSide(color: Fill.black, width: 2.5);

ThemeData themeFor(Tone t, Brightness b) {
  final base = ThemeData(brightness: b, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: t.ground,
    canvasColor: t.ground,
    colorScheme: ColorScheme.fromSeed(seedColor: Fill.lime, brightness: b)
        .copyWith(
          primary: Fill.lime,
          onPrimary: Fill.black,
          surface: t.ground,
          onSurface: t.ink,
          error: Fill.hot,
        ),
    extensions: [t],
    textTheme: GoogleFonts.schibstedGroteskTextTheme(base.textTheme)
        .apply(bodyColor: t.ink, displayColor: t.ink),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.ink,
      selectionColor: Fill.lime.withValues(alpha: .6),
      selectionHandleColor: Fill.lime,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.ground,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dividerTheme: DividerThemeData(color: t.hair, thickness: 2),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.raise,
      shape: const Border(top: BorderSide(color: Fill.black, width: 2.5)),
      showDragHandle: true,
      dragHandleColor: t.ink2,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Fill.butter,
      contentTextStyle: label(color: Fill.black),
      actionTextColor: Fill.black,
      shape: const Border.fromBorderSide(keyline),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.raise,
      shape: const Border.fromBorderSide(keyline),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.raise,
      hintStyle: body(color: t.ink2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: t.hair, width: 2.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: t.hair, width: 2.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: Fill.lime, width: 2.5),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: Fill.hot, width: 2.5),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.ground,
      indicatorColor: Fill.lime,
      indicatorShape: const Border.fromBorderSide(keyline),
      labelTextStyle: WidgetStatePropertyAll(label(size: 12, color: t.ink)),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Fill.black : t.ink,
        ),
      ),
    ),
  );
}

// Day, Night, or the phone's own setting (null), as the web's Day/Night toggle. Chosen in Account → Appearance.
final themePick = ValueNotifier<String?>(
  null,
); // a theme id, 'day', 'night', or null: follow the phone
