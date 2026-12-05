import 'package:business_manager/presentation/shared/payment_split.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('amount parsing', () {
    expect(parseAmount(' 1,250.50 '), 1250.5);
    expect(parseAmount('x'), 0);
    expect(parseAmount(''), 0);
  });
  test('split must match within a kobo', () {
    expect(splitMatches(100, 100), isTrue);
    expect(splitMatches(100.005, 100), isTrue);
    expect(splitMatches(99.9, 100), isFalse);
    expect(splitMatches(5, null), isTrue);
  });
  test('remaining and label keep the old format', () {
    expect(splitRemaining(40, 100), 60);
    expect(splitRemaining(120, 100), -20);
    expect(splitLabel(1, 2.5, 0), 'Multiple (Cash: 1.00, Card: 2.50, Transfer: 0.00)');
  });
}
