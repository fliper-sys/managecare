final RegExp _emailPattern =
    RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}$');

/// True when [value] looks like a real email address (not just "has an @").
bool isValidEmail(String? value) =>
    value != null && _emailPattern.hasMatch(value.trim());
