import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nc_lottery_picker/codex.dart';
import 'package:nc_lottery_picker/draw.dart';
import 'package:nc_lottery_picker/games.dart';
import 'package:nc_lottery_picker/generator.dart';
import 'package:nc_lottery_picker/stats.dart';

// Snippets copied from the real NC Lottery downloads.
const _pbCsv = '"Date","SubName","Ball 1","Ball 2","Ball 3","Ball 4","Ball 5","Powerball","Power Play","Jackpot"\r\n'
    '"11/02/2026","","7","29","64","23","66","23","4","803900000.0000"\r\n'
    '"11/02/2026","DoubleDraw","61","33","24","20","23","1","",""\r\n'
    '"10/31/2026","","50","4","2","18","56","20","3","770200000.0000"\r\n'
    '"09/12/2015","","35","3","16","2","13","27","2","40000000.0000"\r\n'
    '\r\n'
    '"Every effort has been made to ensure that the winning numbers posted in this file are accurate."\r\n';

const _mmCsv = '"Date","Number 1","Number 2","Number 3","Number 4","Number 5","Megaball","Megaplier","Jackpot"\r\n'
    '"11/03/2026","70","31","4","24","62","3","","482000000.0000"\r\n'
    '"04/04/2025","69","35","37","28","11","25","",""\r\n';

const _mlCsv = '"Date","Ball 1","Ball 2","Ball 3","Ball 4","Ball 5","Ball M"\r\n'
    '"11/03/2026","36","33","17","41","45","1"\r\n'
    '"02/22/2026","54","48","1","58","30","4"\r\n';

void main() {
  test('parses Powerball including Double Draw rows', () {
    final d = parseDraws(_pbCsv, powerball);
    expect(d.length, 3); // 2015 row has PB 27 → out of today's range, skipped
    expect(d.first.whites, [7, 23, 29, 64, 66]);
    expect(d.first.bonus, 23);
    expect(d.first.isDoubleDraw, isFalse);
    expect(d[1].isDoubleDraw, isTrue);
    expect(d.first.jackpot, 803900000);
    final w = windowDraws(d, powerball, Lookback.matrix);
    expect(w.length, 2);
    expect(windowDraws(d, powerball, Lookback.matrix, includeDoubleDraw: true).length, 3);
  });

  test('parses Mega Millions and drops old-matrix rows', () {
    final d = parseDraws(_mmCsv, megaMillions);
    expect(d.length, 1);
    expect(d.first.whites, [4, 24, 31, 62, 70]);
  });

  test('parses Millionaire for Life', () {
    final d = parseDraws(_mlCsv, millionaireForLife);
    expect(d.length, 2);
    expect(d.last.date, DateTime(2026, 2, 22));
    expect(d.last.bonus, 4);
  });

  test('stats and generator stay in range and avoid duplicates', () {
    final rng = Random(42);
    final draws = List.generate(300, (i) {
      final w = (List.generate(70, (j) => j + 1)..shuffle(rng)).take(5).toList()..sort();
      return Draw(date: DateTime(2026, 1, 1).subtract(Duration(days: i)), whites: w, bonus: rng.nextInt(24) + 1);
    });
    final s = GameStats.compute(draws, megaMillions);
    expect(s.n, 300);
    expect(s.whiteCounts.fold(0, (a, b) => a + b), 1500);
    expect(s.whiteChiP, greaterThan(0.001));
    for (final mode in Weighting.values) {
      final t = PickGenerator(Random(1)).generate(
          game: megaMillions, stats: s, weighting: mode, patternFilter: true, count: 10);
      expect(t.length, 10);
      expect(t.map((x) => x.key).toSet().length, 10);
      for (final x in t) {
        expect(x.whites.toSet().length, 5);
        expect(x.whites.every((n) => n >= 1 && n <= 70), isTrue);
        expect(x.bonus, inInclusiveRange(1, 24));
        final sum = x.whites.reduce((a, b) => a + b);
        expect(sum, inInclusiveRange(s.sumP10, s.sumP90));
      }
    }
  });

  test('chi-square p is small for a rigged distribution', () {
    expect(chiSquareP([100, 0, 0, 0, 0], 20), lessThan(0.001));
    expect(chiSquareP([20, 21, 19, 20, 20], 20), greaterThan(0.9));
  });

  test('Codex: 56 templates whose odds sum to 1, for every game', () {
    for (final g in allGames) {
      final c = CodexAnalysis.compute(g, const []);
      expect(c.templates.length, 56);
      final sum = c.templates.fold(0.0, (a, t) => a + t.probability);
      expect(sum, closeTo(1.0, 1e-9));
      expect(c.groups.fold(0, (a, gr) => a + gr.length), g.whiteMax);
      expect(c.templates.first.tier, CodexTier.best);
      expect(c.templates.last.tier, CodexTier.rare);
    }
  });

  test('Codex picks use only Best templates', () {
    final c = CodexAnalysis.compute(powerball, const []);
    final s = GameStats.compute(const [], powerball);
    final t = PickGenerator(Random(7)).generate(
        game: powerball, stats: s, weighting: Weighting.codex, patternFilter: false,
        count: 10, codex: c, codexMaxTier: CodexTier.best);
    expect(t.length, 10);
    for (final x in t) {
      expect(c.templateOf(x.whites).tier, CodexTier.best);
      expect(x.whites.toSet().length, 5);
    }
  });

  test('Codex due mode tracks last hit and still uses Best templates', () {
    final rng = Random(3);
    final draws = List.generate(200, (i) {
      final w = (List.generate(69, (j) => j + 1)..shuffle(rng)).take(5).toList()..sort();
      return Draw(date: DateTime(2026, 1, 1).subtract(Duration(days: i)), whites: w, bonus: rng.nextInt(26) + 1);
    });
    final c = CodexAnalysis.compute(powerball, draws);
    expect(c.templateOf(draws.first.whites).gap, 0);
    final s = GameStats.compute(draws, powerball);
    final t = PickGenerator(Random(9)).generate(
        game: powerball, stats: s, weighting: Weighting.codex, patternFilter: false,
        count: 10, codex: c, codexMaxTier: CodexTier.best, codexDue: true);
    expect(t.length, 10);
    for (final x in t) {
      expect(c.templateOf(x.whites).tier, CodexTier.best);
    }
  });
}
