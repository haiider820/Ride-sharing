// Input validation for CO-Ride. Every user-supplied string passes through
// here before it is stored or rendered. Notes and chat messages are
// rendered as plain text only (no HTML/script execution anywhere in the
// app) and length-capped so a pasted payload cannot flood the feed.

/// Emails are normalised to lower case and validated before use.
String normaliseEmail(String raw) => raw.trim().toLowerCase();

String? validateEmail(String raw) {
  final v = normaliseEmail(raw);
  if (v.isEmpty) return 'Email is required.';
  if (v.length < 5 || v.length > 200) return 'Enter a valid email address.';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
    return 'Enter a valid email address.';
  }
  return null;
}

/// Passwords are 8–128 characters. They are never trimmed: whitespace is
/// a valid part of a password.
String? validatePassword(String raw) {
  if (raw.length < 8) return 'Password must be at least 8 characters.';
  if (raw.length > 128) return 'Password must be 128 characters or fewer.';
  return null;
}

/// A departure must be in the future, and at most 30 days out
/// (statuses are for real upcoming trips, not far-future placeholders).
String? validateDeparture(DateTime departure, {DateTime? now}) {
  final at = now ?? DateTime.now();
  if (!departure.isAfter(at)) return 'Departure must be in the future.';
  if (departure.isAfter(at.add(const Duration(days: 30)))) {
    return 'Departure must be within 30 days.';
  }
  return null;
}

/// Companion limit: 1–6 (spec: 1 or more; 6 caps abuse and car capacity).
String? validateCompanionLimit(int limit) {
  if (limit < 1) return 'At least 1 companion.';
  if (limit > 6) return 'At most 6 companions.';
  return null;
}

/// City / area names: letters, spaces, hyphens and apostrophes only,
/// 2–60 chars. Rejects digits, URLs and markup.
String? validatePlaceName(String value, String field) {
  final v = value.trim();
  if (v.length < 2) return '$field is too short.';
  if (v.length > 60) return '$field is too long.';
  if (!RegExp(r"^[A-Za-zÀ-ÿ'’\- ]+$").hasMatch(v)) {
    return '$field can only contain letters, spaces and hyphens.';
  }
  return null;
}

/// Free-text notes / messages: strip control characters and any markup,
/// cap the length. The result is rendered as plain text everywhere.
String sanitiseFreeText(String value, {int maxLength = 300}) {
  var out = value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '');
  // Remove anything that looks like a tag; the remainder is plain text.
  out = out.replaceAll(RegExp(r'<[^>]*>'), '');
  out = out.trim();
  if (out.length > maxLength) out = out.substring(0, maxLength).trimRight();
  return out;
}

String? validateNotes(String value) {
  if (value.trim().isEmpty) return null; // notes are optional
  if (value.trim().length > 300) return 'Notes must be 300 characters or fewer.';
  return null;
}

String? validateRequestMessage(String value) {
  if (value.trim().isEmpty) return null; // message is optional
  if (value.trim().length > 200) {
    return 'Message must be 200 characters or fewer.';
  }
  return null;
}

String? validateChatMessage(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'Message is empty.';
  if (v.length > 1000) return 'Message must be 1000 characters or fewer.';
  return null;
}

String? validateDisplayName(String value) {
  final v = value.trim();
  if (v.length < 2) return 'Name is too short.';
  if (v.length > 50) return 'Name is too long.';
  if (!RegExp(r"^[A-Za-zÀ-ÿ'’\- ]+$").hasMatch(v)) {
    return 'Name can only contain letters, spaces and hyphens.';
  }
  return null;
}

String? validateCity(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'City is required.';
  return validatePlaceName(v, 'City');
}

String? validatePackageDescription(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'Describe what the package is.';
  if (v.length < 3) return 'Description is too short.';
  if (v.length > 120) return 'Description must be 120 characters or fewer.';
  return null;
}

/// Package weight: 0.1–30 kg. Heavier is a courier job, not a car boot.
String? validatePackageWeight(double? kg) {
  if (kg == null) return 'Enter the approximate weight.';
  if (kg < 0.1) return 'Weight must be at least 0.1 kg.';
  if (kg > 30) return 'Packages over 30 kg cannot go in a car boot.';
  return null;
}
