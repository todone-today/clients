// The icons a list can wear (web listIcon.tsx), by the name stored with the list (inside its encrypted data).
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

const listIcons = <String, IconData>{
  'star': LucideIcons.star,
  'heart': LucideIcons.heart,
  'rocket': LucideIcons.rocket,
  'coffee': LucideIcons.coffee,
  'leaf': LucideIcons.leaf,
  'flame': LucideIcons.flame,
  'zap': LucideIcons.zap,
  'music': LucideIcons.music,
  'sun': LucideIcons.sun,
  'camera': LucideIcons.camera,
  'palette': LucideIcons.palette,
  'anchor': LucideIcons.anchor,
  'bike': LucideIcons.bike,
  'cat': LucideIcons.cat,
  'paw': LucideIcons.pawPrint,
  'sparkles': LucideIcons.sparkles,
  'cart': LucideIcons.shoppingCart,
  'briefcase': LucideIcons.briefcase,
  'home': LucideIcons.house,
  'dumbbell': LucideIcons.dumbbell,
  'plane': LucideIcons.plane,
  'book': LucideIcons.bookOpen,
  'school': LucideIcons.graduationCap,
  'wallet': LucideIcons.wallet,
  'gift': LucideIcons.gift,
};

final _byName = <(RegExp, String)>[
  (RegExp('grocer|shop|buy', caseSensitive: false), 'cart'),
  (RegExp('work|job|office|client', caseSensitive: false), 'briefcase'),
  (RegExp('home|house|chore', caseSensitive: false), 'home'),
  (RegExp('gym|workout|fitness|run', caseSensitive: false), 'dumbbell'),
  (RegExp('trip|travel', caseSensitive: false), 'plane'),
  (RegExp('read|book|study', caseSensitive: false), 'book'),
  (RegExp('money|bill|budget|finance', caseSensitive: false), 'wallet'),
  (RegExp('gift|birthday', caseSensitive: false), 'gift'),
  (RegExp('health|doctor|diet|wellness', caseSensitive: false), 'heart'),
  (RegExp('project|launch|startup', caseSensitive: false), 'rocket'),
  (RegExp('learn|course|class|school', caseSensitive: false), 'school'),
];
const _any = [
  'star',
  'heart',
  'rocket',
  'coffee',
  'leaf',
  'flame',
  'zap',
  'music',
  'sun',
  'camera',
  'palette',
  'anchor',
  'bike',
  'cat',
  'sparkles',
];

// The list's chosen icon; until one is chosen, a fitting one for some names, else one from its id (as the web).
String iconName(String id, String name, String? icon) {
  if (icon != null && listIcons.containsKey(icon)) return icon;
  for (final (re, k) in _byName) {
    if (re.hasMatch(name)) return k;
  }
  var h = 0;
  for (final c in id.codeUnits) {
    h = ((h * 31 + c) & 0xFFFFFFFF).toSigned(32);
  }
  return _any[h.abs() % _any.length];
}

IconData listIcon(String id, String name, String? icon) =>
    listIcons[iconName(id, name, icon)]!;
