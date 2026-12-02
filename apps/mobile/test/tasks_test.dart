import 'package:flutter_test/flutter_test.dart';
import 'package:todone/tasks.dart';

void main() {
  test('finishing a repeat adds the next one after today; unticking takes it back', () {
    final t = {'id': 'aaaaaaaa', 'title': 'Gym', 'done': false, 'rep': 'every day', 'due': '2026-11-20', 'sub': <Task>[]};
    final ticked = tick([t], 'aaaaaaaa', '2026-11-21');
    expect(ticked.length, 2);
    expect(ticked[0]['done'], true);
    expect(ticked[0].containsKey('rep'), false);
    expect(ticked[1]['due'], '2026-11-22');
    expect(ticked[1]['rep'], 'every day');
    final back = tick(ticked, 'aaaaaaaa', '2026-11-21');
    expect(back.length, 1);
    expect(back[0]['done'], false);
    expect(back[0]['rep'], 'every day');
  });

  test('next due days match the web', () {
    expect(nextDue('2026-01-31', 'every month'), '2026-02-28');
    expect(nextDue('2026-11-20', 'every weekday'), '2026-11-23'); // Fri -> Mon
    expect(nextDue('2026-11-20', 'every 2 weeks'), '2026-12-04');
  });

  test('fields the phone does not show survive an edit', () {
    final t = {'id': 'bbbbbbbb', 'title': 'Read', 'done': false, 'files': [{'id': 'f'}], 'goal': 'g1', 'sub': <Task>[]};
    final out = edit([t], 'bbbbbbbb', (x) => {...x, 'title': 'Read more'});
    expect(out[0]['files'], [{'id': 'f'}]);
    expect(out[0]['goal'], 'g1');
  });

  test('relDue reads like the web', () {
    expect(relDue('2026-11-21', '2026-11-21'), 'today');
    expect(relDue('2026-11-22', '2026-11-21'), 'tomorrow');
    expect(relDue('2026-11-19', '2026-11-21'), '2d late');
  });
}
