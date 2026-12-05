import 'package:business_manager/services/notification_and_email_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('can be constructed when Firebase is unavailable', () {
    expect(() => NotificationAndEmailService(), returnsNormally);
  });
}
