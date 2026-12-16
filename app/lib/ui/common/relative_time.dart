import '../../l10n/l10n.dart';

String relativeTime(DateTime? at, {DateTime? now}) {
  if (at == null) return '';
  final current = now ?? DateTime.now();
  final difference = current.difference(at);
  if (difference.inSeconds < 60) return appL10n.commonTimeJustNow;
  if (difference.inMinutes < 60) return appL10n.commonTimeMinutesAgo(difference.inMinutes);
  if (difference.inHours < 24) return appL10n.commonTimeHoursAgo(difference.inHours);
  if (difference.inHours < 48) return appL10n.commonYesterday;
  if (difference.inDays < 30) return appL10n.commonTimeDaysAgo(difference.inDays);
  if (at.year == current.year) return appL10n.monthDay(at);
  return appL10n.commonTimeYearDate(at.year, at.month.toString(), at.day);
}
