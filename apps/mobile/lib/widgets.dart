import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// A flat block of colour with a black keyline and a hard offset shadow (no blur).
class Sticker extends StatelessWidget {
  Sticker({
    super.key,
    required this.child,
    Color? fill,
    this.lift = 6,
    this.padding = const EdgeInsets.all(16),
    this.shadow,
  }) : fill = fill ?? Fill.butter;
  final Widget child;
  final Color fill;
  final double lift;
  final EdgeInsets padding;
  final Color? shadow;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(right: lift, bottom: lift),
    padding: padding,
    decoration: BoxDecoration(
      color: fill,
      border: Border.all(color: Fill.black, width: 2.5),
      boxShadow: lift == 0
          ? null
          : [
              BoxShadow(
                color: shadow ?? Tone.of(context).shadow,
                offset: Offset(lift, lift),
              ),
            ],
    ),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: Fill.black),
      child: child,
    ),
  );
}

// A sticker button: lifts a little and presses flat into its shadow when tapped.
class StickerButton extends StatefulWidget {
  StickerButton({
    super.key,
    required this.label,
    required this.onTap,
    Color? fill,
    this.icon,
    this.busy = false,
    this.expand = false,
    this.shadow,
  }) : fill = fill ?? Fill.butter;
  final String label;
  final VoidCallback? onTap;
  final Color fill;
  final IconData? icon;
  final bool busy;
  final bool expand;
  final Color? shadow;

  @override
  State<StickerButton> createState() => _StickerButtonState();
}

class _StickerButtonState extends State<StickerButton> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    final off = widget.onTap == null && !widget.busy;
    const lift = 3.0;
    final row = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Fill.black,
            ),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 20, color: Fill.black),
        if (widget.busy || widget.icon != null) const SizedBox(width: 8),
        Flexible(
          child: Text(
            widget.label,
            style: label(size: 16, color: Fill.black),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    return Semantics(
      button: true,
      enabled: !off,
      child: GestureDetector(
        onTapDown: off ? null : (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: off
            ? null
            : (_) {
                setState(() => down = false);
                if (!widget.busy) {
                  widget.onTap?.call();
                }
              },
        child: Opacity(
          opacity: off ? .45 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            transform: Matrix4.translationValues(
              down ? lift : 0,
              down ? lift : 0,
              0,
            ),
            margin: const EdgeInsets.only(right: lift, bottom: lift),
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: widget.fill,
              border: Border.all(color: Fill.black, width: 2.5),
              boxShadow: down
                  ? null
                  : [
                      BoxShadow(
                        color: widget.shadow ?? Tone.of(context).shadow,
                        offset: const Offset(lift, lift),
                      ),
                    ],
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: row), // never taller than it needs
          ),
        ),
      ),
    );
  }
}

// The square checkbox: lime when done (black on a sticker fill), with a little wobble as it's ticked.
class TickBox extends StatefulWidget {
  const TickBox({
    super.key,
    required this.done,
    required this.onTap,
    this.onFill = false,
    this.locked = false,
    this.size = 28,
  });
  final bool done;
  final VoidCallback onTap;
  final bool onFill; // sitting on a sticker fill
  final bool locked; // a repeat whose day hasn't come
  final double size;

  @override
  State<TickBox> createState() => _TickBoxState();
}

class _TickBoxState extends State<TickBox> with SingleTickerProviderStateMixin {
  late final _wobble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _wobble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final fill = widget.done
        ? (widget.onFill ? Fill.black : Fill.lime)
        : (widget.onFill ? Fill.cream : t.ground);
    final mark = widget.onFill ? Fill.lime : Fill.black;
    return Semantics(
      checked: widget.done,
      label: widget.done ? 'Done' : 'Not done',
      child: InkResponse(
        radius: 26,
        onTap: widget.locked
            ? null
            : () {
                // Finishing is the moment worth feeling; unticking is a light click.
                widget.done
                    ? HapticFeedback.selectionClick()
                    : HapticFeedback.mediumImpact();
                if (!MediaQuery.disableAnimationsOf(context))
                  _wobble.forward(from: 0);
                widget.onTap();
              },
        // At least 48 x 48 dp to touch, whatever the box's drawn size.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: AnimatedBuilder(
              animation: _wobble,
              builder: (_, child) {
                final v = Curves.easeOut.transform(_wobble.value);
                final k = (v < .5 ? v : 1 - v) * 2; // 0 → 1 → 0
                return Transform.rotate(
                  angle: -0.105 * k,
                  child: Transform.scale(scale: 1 + .12 * k, child: child),
                );
              },
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: fill,
                  border: Border.all(
                    color: widget.onFill ? Fill.black : t.ink,
                    width: 2.5,
                  ),
                ),
                child: widget.done
                    ? Icon(
                        Icons.check_rounded,
                        size: widget.size - 6,
                        color: mark,
                      )
                    : widget.locked
                    ? Icon(
                        Icons.lock_outline_rounded,
                        size: widget.size - 12,
                        color: t.ink2,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// A small square tag: due (butter), late (hot), and other details (cream paper).
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.fill = Fill.cream, this.icon});
  final String text;
  final Color fill;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: fill,
      border: Border.all(color: Fill.black, width: 2),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: Fill.black),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: label(
            size: 12.5,
            color: Fill.black,
          ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    ),
  );
}

const priName = {1: 'High', 2: 'Medium', 3: 'Low'};
final priFill = {1: Fill.hot, 2: Fill.orange, 3: Fill.cyan};

String fmtMinutes(num m) {
  final h = m ~/ 60, r = (m % 60).round();
  return h == 0
      ? '${r}m'
      : r == 0
      ? '${h}h'
      : '${h}h ${r}m';
}

// ── More of the web's pieces ──

// The mark: a ticked box as a lime sticker with a hard shadow that follows the theme (web Logo.tsx).
class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 26});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(Tone.of(context).shadow)),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.shadow);
  final Color shadow;
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 32;
    c.drawRect(
      Rect.fromLTWH(6 * k, 6 * k, 24 * k, 24 * k),
      Paint()..color = shadow,
    );
    final box = Rect.fromLTWH(2 * k, 2 * k, 24 * k, 24 * k);
    c.drawRect(box, Paint()..color = Fill.lime);
    c.drawRect(
      box,
      Paint()
        ..color = Fill.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * k,
    );
    final tick = Path()
      ..moveTo(7.5 * k, 14.5 * k)
      ..lineTo(12 * k, 19 * k)
      ..lineTo(20.5 * k, 9.5 * k);
    c.drawPath(
      tick,
      Paint()
        ..color = Fill.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4 * k
        ..strokeCap = StrokeCap.square,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.shadow != shadow;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Mark(size: size),
      const SizedBox(width: 8),
      Text(
        brand.toUpperCase(),
        style: display(size * 1.15, color: Tone.of(context).ink),
      ),
    ],
  );
}

// A square sticker tile for the top bar (search, XP, theme, account), as the web's .tile.
class Tile extends StatelessWidget {
  const Tile({
    super.key,
    required this.fill,
    required this.child,
    required this.onTap,
    required this.label,
    this.width = 48,
  });
  final Color fill;
  final Widget child;
  final VoidCallback onTap;
  final String label;
  final double width;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Tooltip(
      message: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: width < 48 ? 48 : width,
            minHeight: 48,
          ),
          margin: const EdgeInsets.only(right: 3, bottom: 3),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: fill,
            border: Border.all(color: Fill.black, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: Tone.of(context).shadow,
                offset: const Offset(3, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: IconTheme(
            data: const IconThemeData(color: Fill.black, size: 19),
            child: DefaultTextStyle(style: label14Black, child: child),
          ),
        ),
      ),
    ),
  );
}

final label14Black = label(size: 15, color: Fill.black);

// The web's segmented buttons (All / Open / Done…): one row, the picked one lime.
class Seg<T> extends StatelessWidget {
  const Seg({
    super.key,
    required this.value,
    required this.options,
    required this.onPick,
  });
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(border: Border.all(color: t.ink, width: 2.5)),
        child: IntrinsicHeight(
          child: Row(
            children: [
              for (final (i, e) in options.entries.indexed) ...[
                if (i > 0)
                  VerticalDivider(width: 2, thickness: 2, color: t.ink),
                Semantics(
                  selected: e.key == value,
                  button: true,
                  child: InkWell(
                    onTap: () => onPick(e.key),
                    child: Container(
                      color: e.key == value ? Fill.lime : null,
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text(
                        e.value,
                        style: label(
                          size: 14.5,
                          color: e.key == value ? Fill.black : t.ink,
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
    );
  }
}

// A sticker you tap to stick a detail on (filled) or take it off.
class Pick extends StatelessWidget {
  const Pick(
    this.text, {
    super.key,
    required this.fill,
    required this.on,
    required this.onTap,
    this.icon,
  });
  final String text;
  final Color fill;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          margin: const EdgeInsets.only(right: 3, bottom: 3),
          decoration: BoxDecoration(
            color: on ? fill : t.ground,
            border: Border.all(color: on ? Fill.black : t.hair, width: 2.5),
            boxShadow: on
                ? [BoxShadow(color: t.shadow, offset: const Offset(3, 3))]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: on ? Fill.black : t.ink),
                const SizedBox(width: 6),
              ],
              Text(text, style: label(color: on ? Fill.black : t.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

// The dashed Bin box in a page header: a place things go, not a thing (DESIGN.md's dashed holder rule).
class BinBox extends StatelessWidget {
  const BinBox({
    super.key,
    required this.label,
    required this.onTap,
    this.armed = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool armed;
  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final c = armed ? Fill.hot : t.ink2;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: _Dashed(c),
          child: Container(
            constraints: const BoxConstraints(minWidth: 84, minHeight: 78),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.delete_outline_rounded, size: 30, color: c),
                const SizedBox(height: 2),
                Text(
                  label.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: label12(c),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle label12(Color c) =>
    label(size: 11.5, color: c).copyWith(letterSpacing: .8);

class _Dashed extends CustomPainter {
  _Dashed(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.5;
    void dash(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (double d = 0; d < len; d += 10) {
        canvas.drawLine(a + dir * d, a + dir * (d + 5).clamp(0, len), p);
      }
    }

    dash(Offset.zero, Offset(s.width, 0));
    dash(Offset(s.width, 0), Offset(s.width, s.height));
    dash(Offset(s.width, s.height), Offset(0, s.height));
    dash(Offset(0, s.height), Offset.zero);
  }

  @override
  bool shouldRepaint(_Dashed o) => o.color != color;
}

// A dashed holder around anything (the add-a-goal button, the reward form).
class DashedBox extends StatelessWidget {
  const DashedBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Dashed(color ?? Tone.of(context).ink2),
    child: Padding(padding: padding, child: child),
  );
}

// Small caps headings, as the web's .sideHead.
class SideHead extends StatelessWidget {
  const SideHead(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: label(
        size: 13,
        color: color ?? Tone.of(context).ink2,
      ).copyWith(letterSpacing: 1.2),
    ),
  );
}

// A yes/no question in a sticker dialog. Returns true for the action.
Future<bool> ask(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  String no = 'Cancel',
  Color fill = Fill.hot,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title.toUpperCase(),
        style: display(28, color: Tone.of(ctx).ink),
      ),
      content: Text(text, style: body(color: Tone.of(ctx).ink)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(no, style: label(color: Tone.of(ctx).ink)),
        ),
        StickerButton(
          label: yes,
          fill: fill,
          onTap: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  return r == true;
}

// One line of text from a dialog (a name, a reflection).
Future<String?> askText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String yes = 'Save',
  int max = 60,
  int lines = 1,
}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title.toUpperCase(),
        style: display(28, color: Tone.of(ctx).ink),
      ),
      content: TextField(
        controller: c,
        autofocus: true,
        maxLength: max,
        minLines: lines,
        maxLines: lines == 1 ? 1 : 6,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: lines == 1 ? (v) => Navigator.pop(ctx, v) : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text('Cancel', style: label(color: Tone.of(ctx).ink)),
        ),
        StickerButton(
          label: yes,
          fill: Fill.lime,
          onTap: () => Navigator.pop(ctx, c.text),
        ),
      ],
    ),
  );
}

// The undo bar after a delete, as the web's: what went, "In the Bin for 7 days", Undo.
// Lifts snackbars above the add bar when one is showing (set by the shell).
double snackLift = 0;

void undoBar(
  BuildContext context,
  String text,
  VoidCallback undo, {
  bool binned = true,
}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      persist: false, // with an action it would otherwise stay until dismissed
      duration: const Duration(seconds: 6),
      margin: EdgeInsets.fromLTRB(12, 0, 12, 8 + snackLift),
      content: Text(binned ? '$text In the Bin for 7 days.' : text),
      action: SnackBarAction(label: 'Undo', onPressed: undo),
    ),
  );
}

void say(BuildContext context, String text) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      persist: false, // with an action it would otherwise stay until dismissed
      margin: EdgeInsets.fromLTRB(12, 0, 12, 8 + snackLift),
      content: Text(text),
    ),
  );
}

// Space to leave at the bottom of a sheet or page: the keyboard when it's up, else the gesture bar.
double bottomInset(BuildContext context) {
  final k = MediaQuery.viewInsetsOf(context).bottom;
  final g = MediaQuery.viewPaddingOf(context).bottom;
  return k > g ? k : g;
}

// A list's icon on a small tile of its colour, drawn in black: readable in every theme (drawer, search, menus).
class ListBadge extends StatelessWidget {
  const ListBadge({super.key, required this.icon, required this.fill, this.size = 32});
  final IconData icon;
  final Color fill;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: fill, border: Border.all(color: Fill.black, width: 2)),
    child: Icon(icon, size: size * .56, color: Fill.black),
  );
}
