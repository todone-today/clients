import 'package:flutter_test/flutter_test.dart';
import 'package:todone/theme.dart';

void main() {
  test('list and note colours come out as on the web (listIcon.tsx noteColor)', () {
    // Expected values from the web's own function.
    expect(['w1aaaaaa', 'h2aaaaaa', 'abc', '8f1e2d3c-1111-4222-8333-944455556666', 'x'].map(noteColor).toList(), [2, 0, 1, 7, 5]);
  });
}
