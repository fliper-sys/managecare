import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/auth/auth_math.dart';

void main() {
  test('login email', () {
    expect(loginEmailError(''), 'Email required');
    expect(loginEmailError('  '), 'Email required');
    expect(loginEmailError('abc'), 'Invalid email');
    expect(loginEmailError(' a@b '), isNull);
  });
  test('login password', () {
    expect(loginPasswordError('12345'), 'Min 6 characters');
    expect(loginPasswordError(null), 'Min 6 characters');
    expect(loginPasswordError('123456'), isNull);
  });
  test('register fields', () {
    expect(fullNameError('Al'), isNotNull);
    expect(fullNameError('Ali'), isNull);
    expect(registerEmailError('a@b'), 'Please enter a valid email');
    expect(registerEmailError('a@b.com'), isNull);
    expect(phoneError('0803'), 'Please enter a valid phone number');
    expect(phoneError('08030000000'), isNull);
    expect(referralError(''), isNull);
    expect(referralError('x'), isNotNull);
    expect(referralError('a@b.co'), isNull);
    expect(newPasswordError('12345'), isNotNull);
    expect(newPasswordError('123456'), isNull);
  });
  test('confirm password', () {
    expect(confirmPasswordError('', 'abc123'), 'Please confirm your password');
    expect(confirmPasswordError('abc124', 'abc123'), 'Passwords do not match');
    expect(confirmPasswordError('abc123', 'abc123'), isNull);
  });
  test('strength matches the old scoring', () {
    expect(passwordStrength('Ab1!'), 0);
    expect(passwordStrength('abcdefgh'), 1);
    expect(passwordStrength('abcdefG1'), 3);
    expect(passwordStrength('abcdefgH'), 2);
    expect(passwordStrength('abcDef1!'), 3);
    expect(strengthLabels.length, 4);
  });
  test('wide breakpoint', () {
    expect(authIsWide(899), isFalse);
    expect(authIsWide(900), isTrue);
  });
}
