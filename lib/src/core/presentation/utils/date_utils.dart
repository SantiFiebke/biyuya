const _monthNames = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const _monthAbbreviations = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sept',
  'oct',
  'nov',
  'dic',
];

/// Fecha humanizada: 'Hoy', 'Ayer' o '14 de mayo'.
String formatHumanDate(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(date.year, date.month, date.day);
  final diff = today.difference(target).inDays;
  if (diff == 0) {
    return 'Hoy';
  }
  if (diff == 1) {
    return 'Ayer';
  }
  return '${target.day} de ${_monthNames[target.month - 1]}';
}

/// Mes y año: 'diciembre 2027' (chips y ETA).
String formatMonthYear(DateTime date) =>
    '${_monthNames[date.month - 1]} ${date.year}';

/// Fecha corta: '12 dic 2026'.
String formatShortDate(DateTime date) =>
    '${date.day} ${_monthAbbreviations[date.month - 1]} ${date.year}';
