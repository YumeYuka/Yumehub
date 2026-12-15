String formatRelativeTime(DateTime? dt, {bool isZh = true}) {
  if (dt == null) return '';
  final diff = DateTime.now().toUtc().difference(dt.toUtc());
  if (diff.inSeconds < 60) return isZh ? '刚刚' : 'just now';
  if (diff.inMinutes < 60) {
    return isZh ? '${diff.inMinutes}分钟前' : '${diff.inMinutes}m ago';
  }
  if (diff.inHours < 24) {
    return isZh ? '${diff.inHours}小时前' : '${diff.inHours}h ago';
  }
  if (diff.inDays < 30) {
    return isZh ? '${diff.inDays}天前' : '${diff.inDays}d ago';
  }
  if (diff.inDays < 365) {
    final months = (diff.inDays / 30).floor();
    return isZh ? '$months个月前' : '${months}mo ago';
  }
  final years = (diff.inDays / 365).floor();
  return isZh ? '$years年前' : '${years}y ago';
}

String formatCompactCount(int count) {
  if (count >= 1000000) {
    return '${(count / 1000000).toStringAsFixed(1)}M';
  }
  if (count >= 1000) {
    return '${(count / 1000).toStringAsFixed(1)}k';
  }
  return count.toString();
}
