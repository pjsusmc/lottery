import 'games.dart';

class Draw {
  final DateTime date;
  final List<int> whites; // sorted ascending
  final int bonus;
  final bool isDoubleDraw;
  final double? jackpot;

  const Draw({
    required this.date,
    required this.whites,
    required this.bonus,
    this.isDoubleDraw = false,
    this.jackpot,
  });

  String get comboKey => whites.join('-');
}

/// Minimal RFC-4180 CSV parser (quoted fields, "" escapes, CRLF).
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == ',') {
      row.add(field.toString());
      field.clear();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else {
      field.write(c);
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

final _dateRe = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$');

/// Turns an NC Lottery download into draws, newest first.
/// Rows that are malformed or outside the game's number ranges are skipped.
List<Draw> parseDraws(String csv, GameConfig g) {
  final rows = parseCsv(csv);
  final headerIdx = rows.indexWhere((r) => r.isNotEmpty && r.first.trim() == 'Date');
  if (headerIdx < 0) {
    throw const FormatException('Results file has no "Date" header row.');
  }
  final header = rows[headerIdx].map((h) => h.trim()).toList();
  int col(String name) {
    final i = header.indexOf(name);
    if (i < 0) throw FormatException('Results file is missing the "$name" column.');
    return i;
  }

  final whiteIdx = g.whiteColumns.map(col).toList();
  final bonusIdx = col(g.bonusColumn);
  final subIdx = g.subNameColumn == null ? -1 : header.indexOf(g.subNameColumn!);
  final jackpotIdx = g.jackpotColumn == null ? -1 : header.indexOf(g.jackpotColumn!);

  final draws = <Draw>[];
  for (final r in rows.skip(headerIdx + 1)) {
    if (r.isEmpty) continue;
    final m = _dateRe.firstMatch(r.first.trim());
    if (m == null || r.length <= bonusIdx) continue;
    final date = DateTime(int.parse(m[3]!), int.parse(m[1]!), int.parse(m[2]!));
    final whites = <int>[];
    var ok = true;
    for (final i in whiteIdx) {
      final v = int.tryParse(r[i].trim());
      if (v == null || v < 1 || v > g.whiteMax) {
        ok = false;
        break;
      }
      whites.add(v);
    }
    final bonus = int.tryParse(r[bonusIdx].trim());
    if (!ok || bonus == null || bonus < 1 || bonus > g.bonusMax) continue;
    if (whites.toSet().length != whites.length) continue;
    whites.sort();
    final sub = subIdx >= 0 && subIdx < r.length ? r[subIdx].trim() : '';
    final jackpot = jackpotIdx >= 0 && jackpotIdx < r.length
        ? double.tryParse(r[jackpotIdx].trim())
        : null;
    draws.add(Draw(
      date: date,
      whites: whites,
      bonus: bonus,
      isDoubleDraw: sub.toLowerCase().contains('double'),
      jackpot: jackpot,
    ));
  }
  // Newest first; for the same date keep the main draw ahead of Double Draw.
  draws.sort((a, b) {
    final c = b.date.compareTo(a.date);
    if (c != 0) return c;
    return (a.isDoubleDraw ? 1 : 0) - (b.isDoubleDraw ? 1 : 0);
  });
  return draws;
}

/// Applies the matrix cutoff, Double Draw choice and lookback window.
List<Draw> windowDraws(
  List<Draw> all,
  GameConfig g,
  Lookback lookback, {
  bool includeDoubleDraw = false,
  DateTime? now,
}) {
  final base = all
      .where((d) => !d.date.isBefore(g.matrixStart))
      .where((d) => includeDoubleDraw || !d.isDoubleDraw)
      .toList();
  final cutoff = (now ?? DateTime.now()).subtract(const Duration(days: 365));
  return switch (lookback) {
    Lookback.matrix => base,
    Lookback.year => base.where((d) => d.date.isAfter(cutoff)).toList(),
    Lookback.last200 => base.take(200).toList(),
    Lookback.last100 => base.take(100).toList(),
    Lookback.last50 => base.take(50).toList(),
  };
}
