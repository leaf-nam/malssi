/// 로컬 ISO 값과 Timestamp 호환 값을 모두 읽는다.
DateTime? modelDate(dynamic value) {
  if (value == null || value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  try {
    return value.toDate() as DateTime?;
  } catch (_) {
    return null;
  }
}
