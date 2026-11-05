import 'package:flutter/material.dart';

/// Everything the app needs to know about one game: where its results live,
/// how the NC Lottery CSV is laid out, and the current number pools.
class GameConfig {
  final String id;
  final String name;
  final String url;
  final String schedule;

  /// Main ("white") balls.
  final int whiteCount;
  final int whiteMax;

  /// The extra ball (Powerball, Mega Ball, Millionaire Ball).
  final String bonusName;
  final int bonusMax;

  /// First draw using today's number pools. Draws before this date came from
  /// different-sized pools, so they are excluded from all statistics.
  final DateTime matrixStart;
  final String matrixNote;

  /// CSV column headers as they appear in the NC Lottery download.
  final List<String> whiteColumns;
  final String bonusColumn;
  final String? subNameColumn;
  final String? jackpotColumn;

  final Color color;
  final Color bonusColor;

  const GameConfig({
    required this.id,
    required this.name,
    required this.url,
    required this.schedule,
    required this.whiteCount,
    required this.whiteMax,
    required this.bonusName,
    required this.bonusMax,
    required this.matrixStart,
    required this.matrixNote,
    required this.whiteColumns,
    required this.bonusColumn,
    this.subNameColumn,
    this.jackpotColumn,
    required this.color,
    required this.bonusColor,
  });

  bool get hasDoubleDraw => subNameColumn != null;
}

final powerball = GameConfig(
  id: 'powerball',
  name: 'Powerball',
  url: 'https://nclottery.com/powerball-download',
  schedule: 'Mon · Wed · Sat',
  whiteCount: 5,
  whiteMax: 69,
  bonusName: 'Powerball',
  bonusMax: 26,
  matrixStart: DateTime(2015, 10, 7),
  matrixNote: '5 of 69 + 1 of 26 since Oct 7, 2015',
  whiteColumns: const ['Ball 1', 'Ball 2', 'Ball 3', 'Ball 4', 'Ball 5'],
  bonusColumn: 'Powerball',
  subNameColumn: 'SubName',
  jackpotColumn: 'Jackpot',
  color: const Color(0xFFC62828),
  bonusColor: const Color(0xFFD32F2F),
);

final megaMillions = GameConfig(
  id: 'megamillions',
  name: 'Mega Millions',
  url: 'https://nclottery.com/mega-millions-download',
  schedule: 'Tue · Fri',
  whiteCount: 5,
  whiteMax: 70,
  bonusName: 'Mega Ball',
  bonusMax: 24,
  matrixStart: DateTime(2025, 4, 8),
  matrixNote: '5 of 70 + 1 of 24 since Apr 8, 2025',
  whiteColumns: const ['Number 1', 'Number 2', 'Number 3', 'Number 4', 'Number 5'],
  bonusColumn: 'Megaball',
  jackpotColumn: 'Jackpot',
  color: const Color(0xFF1565C0),
  bonusColor: const Color(0xFFF9A825),
);

final millionaireForLife = GameConfig(
  id: 'millionaireforlife',
  name: 'Millionaire for Life',
  url: 'https://nclottery.com/Millionaire-For-Life-download',
  schedule: 'Daily',
  whiteCount: 5,
  whiteMax: 58,
  bonusName: 'Millionaire Ball',
  bonusMax: 5,
  matrixStart: DateTime(2026, 2, 22),
  matrixNote: '5 of 58 + 1 of 5 since Feb 22, 2026',
  whiteColumns: const ['Ball 1', 'Ball 2', 'Ball 3', 'Ball 4', 'Ball 5'],
  bonusColumn: 'Ball M',
  color: const Color(0xFF2E7D32),
  bonusColor: const Color(0xFFFFB300),
);

final allGames = [powerball, megaMillions, millionaireForLife];

/// How much history to use for statistics and weighted picks.
enum Lookback {
  matrix('All draws, current pools (recommended)'),
  year('Last 12 months'),
  last200('Last 200 draws'),
  last100('Last 100 draws'),
  last50('Last 50 draws');

  final String label;
  const Lookback(this.label);
}

/// Plain-language advice on how far back to look, using the real draw count.
String lookbackAdvice(GameConfig g, int matrixDraws) {
  final perWhite = matrixDraws * g.whiteCount / g.whiteMax;
  final perBonus = matrixDraws / g.bonusMax;
  final base = 'Use every draw since ${_fmt(g.matrixStart)} — that is all '
      '$matrixDraws draws with today\'s ${g.whiteMax}/${g.bonusMax} pools. Older '
      'results came from different-sized ball sets and would skew counts. '
      'Each main number is expected about ${perWhite.toStringAsFixed(1)} times '
      'and each ${g.bonusName} about ${perBonus.toStringAsFixed(1)} times in that span. ';
  if (perWhite < 20) {
    return '${base}That is a small sample, so "hot" and "cold" numbers here are '
        'mostly noise. Shorter windows make it worse, not better.';
  }
  return '${base}Shorter windows (last 50–100 draws) give each number only a '
      'handful of appearances, so their "hot" lists are mostly noise.';
}

String _fmt(DateTime d) => '${d.month}/${d.day}/${d.year}';
