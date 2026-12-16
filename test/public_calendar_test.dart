import 'package:flutter_test/flutter_test.dart';
import 'package:yumehub/data/api/public_calendar.dart';

void main() {
  test(
    'Public profile contributions are sorted by date and grouped on Sunday',
    () {
      final value = parsePublicCalendar('''<table><tr>
 <td id="a" data-date="2026-03-01" data-level="1"></td>
 <td id="b" data-date="2026-02-28" data-level="2"></td>
 <td id="c" data-date="2026-03-02" data-level="0"></td></tr></table>
 <tool-tip for="b">2 contributions on February 28th.</tool-tip>
 <tool-tip for="a">1 contribution on March 1st.</tool-tip>''')!;
      expect(value.totalContributions, 3);
      expect(value.weeks.length, 2);
      expect(value.streak, (active: 2, longest: 2));
      expect(value.hasBreakdown, isFalse);
    },
  );
  test('Missing public calendar does not invent zero contributions', () {
    expect(parsePublicCalendar('<html></html>'), isNull);
  });
}
