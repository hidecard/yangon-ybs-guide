/// Assistant memory ranking (feature 53): frequent from→to pairs and
/// destinations derived from local trip history. Local only — this
/// data never leaves the phone.
class FrequentPair {
  final String from;
  final String to;
  final int count;
  final int lastTimestamp;

  const FrequentPair({
    required this.from,
    required this.to,
    required this.count,
    required this.lastTimestamp,
  });

  String get promptMm => '$from ကနေ $to ကို';
  String get labelMm => 'အမြဲသွားနေကျ: $from → $to';
}

/// One history record as ranking input (kept decoupled from storage).
typedef HistoryRecord = ({
  String type,
  String label,
  String? subtitle,
  int timestamp,
});

/// Ranks search pairs by count, then recency. Only 'search' records
/// with both endpoints count; names are trimmed and empty/self pairs
/// dropped. Returns at most [limit] pairs seen at least [minCount]
/// times (default 2, so one-off searches are not "frequent").
List<FrequentPair> rankFrequentPairs(
  List<HistoryRecord> history, {
  int limit = 3,
  int minCount = 2,
}) {
  final counts = <String, FrequentPair>{};
  for (final r in history) {
    if (r.type != 'search') continue;
    final from = r.label.trim();
    final to = (r.subtitle ?? '').trim();
    if (from.isEmpty || to.isEmpty || from == to) continue;
    final key = '$from\u0000$to';
    final prev = counts[key];
    counts[key] = FrequentPair(
      from: from,
      to: to,
      count: (prev?.count ?? 0) + 1,
      lastTimestamp: prev == null || r.timestamp > prev.lastTimestamp
          ? r.timestamp
          : prev.lastTimestamp,
    );
  }
  final ranked = counts.values.where((p) => p.count >= minCount).toList()
    ..sort((a, b) {
      final c = b.count.compareTo(a.count);
      if (c != 0) return c;
      return b.lastTimestamp.compareTo(a.lastTimestamp);
    });
  return ranked.take(limit).toList();
}

/// Most frequent destinations (the "to" side), same ranking rules.
List<String> rankFrequentDestinations(
  List<HistoryRecord> history, {
  int limit = 3,
  int minCount = 2,
}) {
  final counts = <String, ({int count, int last})>{};
  for (final r in history) {
    if (r.type != 'search') continue;
    final to = (r.subtitle ?? '').trim();
    if (to.isEmpty) continue;
    final prev = counts[to];
    counts[to] = (
      count: (prev?.count ?? 0) + 1,
      last: prev == null || r.timestamp > prev.last ? r.timestamp : prev.last,
    );
  }
  final ranked = counts.entries.where((e) => e.value.count >= minCount).toList()
    ..sort((a, b) {
      final c = b.value.count.compareTo(a.value.count);
      if (c != 0) return c;
      return b.value.last.compareTo(a.value.last);
    });
  return [for (final e in ranked.take(limit)) e.key];
}
