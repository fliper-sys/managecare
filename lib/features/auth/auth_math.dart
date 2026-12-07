/// Pure rules for the v2 login and register screens. They match the rules the
/// old screens used, so nobody who could sign in or register before is turned
/// away now, and nothing here touches Flutter.

final RegExp _email = RegExp(r'^[\w\-\.]+@([\w\-]+\.)+[\w\-]{2,4}$');

/// Login accepts any text with an '@' (as before); register is stricter.
String? loginEmailError(String? v) {
  final t = v?.trim() ?? '';
  if (t.isEmpty) return 'Email required';
  if (!t.contains('@')) return 'Invalid email';
  return null;
}

String? loginPasswordError(String? v) => (v?.length ?? 0) < 6 ? 'Min 6 characters' : null;

String? fullNameError(String? v) {
  if (v == null || v.isEmpty) return 'Please enter your full name';
  if (v.length < 3) return 'Name must be at least 3 characters';
  return null;
}

String? registerEmailError(String? v) {
  if (v == null || v.isEmpty) return 'Please enter your email';
  if (!_email.hasMatch(v)) return 'Please enter a valid email';
  return null;
}

String? phoneError(String? v) {
  if (v == null || v.isEmpty) return 'Please enter your phone number';
  if (v.length < 10) return 'Please enter a valid phone number';
  return null;
}

String? referralError(String? v) {
  if (v == null || v.isEmpty) return null;
  if (!_email.hasMatch(v)) return 'Please enter a valid email';
  return null;
}

String? newPasswordError(String? v) {
  if (v == null || v.isEmpty) return 'Please enter a password';
  if (v.length < 6) return 'Password must be at least 6 characters';
  return null;
}

String? confirmPasswordError(String? v, String password) {
  if (v == null || v.isEmpty) return 'Please confirm your password';
  if (v != password) return 'Passwords do not match';
  return null;
}

/// 0 weak, 1 fair, 2 good, 3 strong: the same scoring the old screen used.
int passwordStrength(String password) {
  if (password.length < 8) return 0;
  var n = 0;
  if (password.contains(RegExp(r'[A-Z]'))) n++;
  if (password.contains(RegExp(r'[a-z]'))) n++;
  if (password.contains(RegExp(r'[0-9]'))) n++;
  if (password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'))) n++;
  if (n == 1) return 1;
  if (n == 2) return 2;
  if (n >= 3) return 3;
  return 0;
}

const strengthLabels = ['Weak', 'Fair', 'Good', 'Strong'];

/// Wide layouts show the brand panel beside the form.
bool authIsWide(double width) => width >= 900;
