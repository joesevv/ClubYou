import 'package:intl/intl.dart';

/// Short relative stamp for a message: "now", "5m", "3h", "2d", then a date.
/// [now] is injectable so tests do not race the clock.
String relativeTime(DateTime timestamp, {DateTime? now}) {
  final DateTime reference = (now ?? DateTime.now()).toLocal();
  final DateTime local = timestamp.toLocal();
  final Duration delta = reference.difference(local);

  if (delta.isNegative || delta.inSeconds < 45) {
    return 'now';
  }
  if (delta.inMinutes < 60) {
    return '${delta.inMinutes}m';
  }
  if (delta.inHours < 24) {
    return '${delta.inHours}h';
  }
  if (delta.inDays < 7) {
    return '${delta.inDays}d';
  }
  final bool sameYear = local.year == reference.year;
  return DateFormat(sameYear ? 'MMM d' : 'MMM d, y').format(local);
}

/// Full stamp for tooltips and the members drawer.
String absoluteTime(DateTime timestamp) =>
    DateFormat('MMM d, y · h:mm a').format(timestamp.toLocal());
