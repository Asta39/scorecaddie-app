import 'package:intl/intl.dart';

import 'whs_engine.dart';

// Every "since (month)" line (Stats, the handicap page's year card and its
// trend pill) measures from the same baseline, [indexGoingInto], so they
// never disagree.

/// The index going into [month]: the last one worked out before it began,
/// or, when the record started during that month, the first one. Null when
/// there was no index by the end of that month.
double? indexGoingInto(List<IndexPoint> history, DateTime month) {
  final start = DateTime(month.year, month.month);
  final before = history.where((p) => p.at.isBefore(start)).lastOrNull;
  if (before != null) return before.index;
  final first = history.firstOrNull;
  if (first != null && first.at.isBefore(DateTime(month.year, month.month + 1))) return first.index;
  return null;
}

/// The baseline for every "since (last month)": the index going into last
/// month. You's note and the handicap record's pill both use it.
double? lastMonthBaseline(List<IndexPoint> history, DateTime now) => indexGoingInto(history, DateTime(now.year, now.month - 1));

/// Last month's short name, "Nov", for those notes.
String lastMonthLabel(DateTime now) => DateFormat('MMM').format(DateTime(now.year, now.month - 1));

/// The index at the end of each month of [now]'s year: (month 1–12, index).
/// Months before the first index are left out.
List<(int, double)> indexByMonth(List<IndexPoint> history, DateTime now) {
  final out = <(int, double)>[];
  for (var m = 1; m <= now.month; m++) {
    final end = DateTime(now.year, m + 1);
    final last = history.where((p) => p.at.isBefore(end)).lastOrNull;
    if (last != null) out.add((m, last.index));
  }
  return out;
}

/// The year card's line, e.g. "Down 1.2 since August": the latest index
/// against the index going into the first month of the year with one.
/// Null before there are two months to compare.
String? yearChangeLine(List<IndexPoint> history, DateTime now) {
  final points = indexByMonth(history, now);
  if (points.length < 2) return null;
  final base = indexGoingInto(history, DateTime(now.year, points.first.$1))!;
  final change = double.parse((history.last.index - base).toStringAsFixed(1));
  final from = DateFormat('MMMM').format(DateTime(2000, points.first.$1));
  return change == 0 ? 'Level since $from' : '${change < 0 ? 'Down' : 'Up'} ${change.abs().toStringAsFixed(1)} since $from';
}

/// True when the latest index is at or below every index before it. (Not the
/// WHS Low Index, which only counts indexes from 20 scores on: an index can be
/// the Low Index and still be above one the player had earlier.)
bool isLowestYet(List<IndexPoint> history) {
  if (history.isEmpty) return false;
  final latest = history.last.index;
  return history.every((p) => latest <= p.index + .001);
}
