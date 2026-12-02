import 'package:flutter_test/flutter_test.dart';
import 'package:todone/reminders.dart';

void main() {
  Map<String, dynamic> t(String id, Map<String, dynamic> o) => {'id': id, 'title': id, 'done': false, 'sub': <Map<String, dynamic>>[], ...o};
  test('a summary at 08:00 of what is due and late, nothing for done tasks or past mornings', () {
    final now = DateTime(2026, 11, 21, 9, 0); // a Saturday, after this morning's summary
    final items = [
      (list: 'Work', task: t('call', {'due': '2026-11-22'})),
      (list: 'Home', task: t('finished', {'due': '2026-11-22', 'done': true})),
      (list: 'Home', task: t('late', {'due': '2026-11-19'})),
      (list: 'Home', task: t('monday', {'due': '2026-11-23'})),
    ];
    final p = plan(items, now);
    final byKey = {for (final x in p) x.key: x};
    expect(byKey.containsKey('d:2026-11-21'), false); // 08:00 already gone
    expect(byKey['d:2026-11-22']!.title, '1 due today, 1 late');
    expect(byKey['d:2026-11-22']!.at, DateTime(2026, 11, 22, 8, 0));
    expect(byKey['d:2026-11-23']!.title, '1 due today, 2 late'); // call is late by then
    expect(p.every((x) => x.key.startsWith('d:')), true);
  });
}
