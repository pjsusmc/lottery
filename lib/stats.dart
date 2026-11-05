import 'dart:math';

import 'draw.dart';
import 'games.dart';

class GameStats {
  final int n;
  final List<int> whiteCounts; // index = ball number, [0] unused
  final List<int> bonusCounts;
  final List<int?> whiteGap; // draws since last seen (0 = latest draw); null = not seen
  final List<int?> bonusGap;
  final List<int> oddHist; // how many draws had k odd main numbers
  final List<int> lowHist; // how many draws had k "low" main numbers
  final List<int> sums;
  final int sumP10;
  final int sumP90;
  final double whiteChiP;
  final double bonusChiP;
  final Set<String> pastCombos;
  final int lowMax; // numbers <= lowMax count as low

  GameStats._({
    required this.n,
    required this.whiteCounts,
    required this.bonusCounts,
    required this.whiteGap,
    required this.bonusGap,
    required this.oddHist,
    required this.lowHist,
    required this.sums,
    required this.sumP10,
    required this.sumP90,
    required this.whiteChiP,
    required this.bonusChiP,
    required this.pastCombos,
    required this.lowMax,
  });

  factory GameStats.compute(List<Draw> draws, GameConfig g) {
    final wc = List<int>.filled(g.whiteMax + 1, 0);
    final bc = List<int>.filled(g.bonusMax + 1, 0);
    final wg = List<int?>.filled(g.whiteMax + 1, null);
    final bg = List<int?>.filled(g.bonusMax + 1, null);
    final odd = List<int>.filled(g.whiteCount + 1, 0);
    final low = List<int>.filled(g.whiteCount + 1, 0);
    final lowMax = g.whiteMax ~/ 2;
    final sums = <int>[];
    final combos = <String>{};

    for (var i = 0; i < draws.length; i++) {
      final d = draws[i];
      for (final w in d.whites) {
        wc[w]++;
        wg[w] ??= i;
      }
      bc[d.bonus]++;
      bg[d.bonus] ??= i;
      odd[d.whites.where((w) => w.isOdd).length]++;
      low[d.whites.where((w) => w <= lowMax).length]++;
      sums.add(d.whites.fold(0, (a, b) => a + b));
      combos.add(d.comboKey);
    }

    final sorted = [...sums]..sort();
    int pct(double p) =>
        sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];

    final n = draws.length;
    return GameStats._(
      n: n,
      whiteCounts: wc,
      bonusCounts: bc,
      whiteGap: wg,
      bonusGap: bg,
      oddHist: odd,
      lowHist: low,
      sums: sums,
      sumP10: pct(0.10),
      sumP90: pct(0.90),
      whiteChiP: chiSquareP(wc.sublist(1), n * g.whiteCount / g.whiteMax),
      bonusChiP: chiSquareP(bc.sublist(1), n / g.bonusMax),
      pastCombos: combos,
      lowMax: lowMax,
    );
  }

  /// Numbers sorted by count (highest first).
  List<int> hotWhites() => _rank(whiteCounts, desc: true);
  List<int> coldWhites() => _rank(whiteCounts, desc: false);
  List<int> hotBonus() => _rank(bonusCounts, desc: true);

  /// Numbers sorted by how long since they were drawn (longest first).
  List<int> overdueWhites() {
    final nums = List.generate(whiteCounts.length - 1, (i) => i + 1);
    nums.sort((a, b) => (whiteGap[b] ?? n).compareTo(whiteGap[a] ?? n));
    return nums;
  }

  static List<int> _rank(List<int> counts, {required bool desc}) {
    final nums = List.generate(counts.length - 1, (i) => i + 1);
    nums.sort((a, b) => desc
        ? counts[b].compareTo(counts[a])
        : counts[a].compareTo(counts[b]));
    return nums;
  }

  /// The most common values of a histogram that together cover [coverage]
  /// of all draws (e.g. odd counts {2, 3} covering ~65%).
  static Set<int> commonValues(List<int> hist, double coverage) {
    final total = hist.fold(0, (a, b) => a + b);
    if (total == 0) return {for (var i = 0; i < hist.length; i++) i};
    final idx = List.generate(hist.length, (i) => i)
      ..sort((a, b) => hist[b].compareTo(hist[a]));
    final out = <int>{};
    var cum = 0;
    for (final i in idx) {
      out.add(i);
      cum += hist[i];
      if (cum >= coverage * total) break;
    }
    return out;
  }
}

/// Upper-tail p-value of a chi-square goodness-of-fit test against a uniform
/// distribution. A large p (> 0.05) means the counts look like pure chance.
double chiSquareP(List<int> observed, double expected) {
  if (expected <= 0 || observed.length < 2) return 1;
  var chi = 0.0;
  for (final o in observed) {
    chi += (o - expected) * (o - expected) / expected;
  }
  final df = observed.length - 1;
  // Wilson–Hilferty approximation.
  final h = 2 / (9 * df);
  final z = (pow(chi / df, 1 / 3) - (1 - h)) / sqrt(h);
  return 1 - _normalCdf(z.toDouble());
}

double _normalCdf(double x) => 0.5 * (1 + _erf(x / sqrt2));

double _erf(double x) {
  // Abramowitz & Stegun 7.1.26
  final sign = x < 0 ? -1.0 : 1.0;
  x = x.abs();
  const a1 = 0.254829592, a2 = -0.284496736, a3 = 1.421413741;
  const a4 = -1.453152027, a5 = 1.061405429, p = 0.3275911;
  final t = 1 / (1 + p * x);
  final y = 1 -
      (((((a5 * t + a4) * t) + a3) * t + a2) * t + a1) * t * exp(-x * x);
  return sign * y;
}
