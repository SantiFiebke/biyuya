import 'package:biyuya/src/core/presentation/utils/date_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatHumanDate', () {
    test('today', () {
      expect(formatHumanDate(DateTime.now()), 'Hoy');
    });

    test('yesterday', () {
      final y = DateTime.now().subtract(const Duration(days: 1));
      expect(formatHumanDate(y), 'Ayer');
    });

    test('older date uses day + month name', () {
      expect(formatHumanDate(DateTime(2025, 5, 14)), '14 de mayo');
    });
  });

  group('formatMonthYear', () {
    test('long month name + year', () {
      expect(formatMonthYear(DateTime(2027, 1, 15)), 'enero 2027');
      expect(formatMonthYear(DateTime(2026, 12)), 'diciembre 2026');
    });
  });

  group('formatShortDate', () {
    test('day + abbreviated month + year', () {
      expect(formatShortDate(DateTime(2026, 12, 12)), '12 dic 2026');
      expect(formatShortDate(DateTime(2026, 9)), '1 sept 2026');
    });
  });
}
