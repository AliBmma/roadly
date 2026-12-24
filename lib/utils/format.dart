import '../l10n.dart';

String formatDistance(double meters) {
  if (meters >= 1000) {
    final km = meters / 1000;
    final unit = tr('كم', 'km');
    return km >= 10 ? '${km.round()} $unit' : '${km.toStringAsFixed(1)} $unit';
  }
  final m = tr('م', 'm');
  if (meters >= 100) return '${(meters / 50).round() * 50} $m';
  return '${(meters / 10).round() * 10} $m';
}

String formatDuration(double seconds) {
  final mins = (seconds / 60).round();
  if (mins < 60) return tr('$mins دقيقة', '$mins min');
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0
      ? tr('$h ساعة', '$h h')
      : tr('$h ساعة و$m دقيقة', '$h h $m min');
}

String formatClock(DateTime t) {
  final h = t.hour.toString().padLeft(2, '0');
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String timeAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('الآن', 'just now');
  if (d.inMinutes < 60) {
    return tr('قبل ${d.inMinutes} دقيقة', '${d.inMinutes} min ago');
  }
  if (d.inHours < 24) {
    return tr('قبل ${d.inHours} ساعة', '${d.inHours} h ago');
  }
  return tr('قبل ${d.inDays} يوم', '${d.inDays} d ago');
}
