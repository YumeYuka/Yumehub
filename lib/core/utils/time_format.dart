String formatRelativeTime(DateTime? dt, {bool isZh = true}) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return isZh ? '刚刚' : 'Just now';
  if (diff.inHours < 1) {
    return isZh ? '${diff.inMinutes} 分钟前' : '${diff.inMinutes} min ago';
  }
  if (diff.inDays < 1) {
    return isZh ? '${diff.inHours} 小时前' : '${diff.inHours} hr ago';
  }
  return isZh ? '${diff.inDays} 天前' : '${diff.inDays} days ago';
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
