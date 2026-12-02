// Privacy (web Privacy.tsx): tap what your AI apps, calendar link and integrations may read, then Save. Everything
// else stays end-to-end encrypted. Nothing changes until Save. Account and a list's "⋯" open the same sheet.
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

const _kind = {
  'goals': 'Goals and rewards',
  'ideas': 'Brainstorm',
  'bin': 'Bin',
};

// Everything that can be made readable, in the order people think of it.
List<TodoList> privacyThings(Store store) => [
  ...store.all.where((l) => l.kind == 'goals' || l.kind == 'ideas'),
  ...store.lists,
  ...store.all.where((l) => l.kind == 'bin'),
];

String privacySummary(Store store) {
  final all = privacyThings(store);
  final open = all.where((l) => l.plain).length;
  return open == 0
      ? 'Everything is end-to-end encrypted: only you can read it.'
      : '$open of ${all.length} readable by your AI apps and integrations. The rest only you can read.';
}

Future<void> openPrivacy(BuildContext context, Store store) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Privacy(store: store),
    );

class _Privacy extends StatefulWidget {
  const _Privacy({required this.store});
  final Store store;
  @override
  State<_Privacy> createState() => _PrivacyState();
}

class _PrivacyState extends State<_Privacy> {
  late final all = privacyThings(widget.store);
  late final pick = {
    for (final l in all)
      if (l.plain) l.id,
  };

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final changed = all.any((l) => pick.contains(l.id) != l.plain);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottomInset(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text("WHAT'S READABLE", style: display(32, color: t.ink)),
          const SizedBox(height: 8),
          Text(
            'Ticked ones can be read by your AI apps, calendar link and integrations, and so could our server. The rest stay end-to-end encrypted: only you can read them.',
            style: body(size: 14.5, color: t.ink2),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final l in all)
                  CheckboxListTile(
                    value: pick.contains(l.id),
                    onChanged: (v) => setState(
                      () => v == true ? pick.add(l.id) : pick.remove(l.id),
                    ),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      _kind[l.kind] ?? l.name.toUpperCase(),
                      style: label(size: 15.5, color: t.ink),
                    ),
                    subtitle: l.kind == 'bin'
                        ? Text(
                            'Deleted tasks, kept 7 days. An AI app needs this to delete for you.',
                            style: body(size: 13, color: t.ink2),
                          )
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          StickerButton(
            label: changed ? 'Save' : 'Nothing changed',
            fill: Fill.lime,
            expand: true,
            onTap: !changed
                ? null
                : () {
                    for (final l in all) {
                      if (pick.contains(l.id) != l.plain)
                        widget.store.setPlain(l.id, pick.contains(l.id));
                    }
                    Navigator.pop(context);
                  },
          ),
        ],
      ),
    );
  }
}
