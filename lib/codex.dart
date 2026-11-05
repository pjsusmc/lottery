import 'draw.dart';
import 'games.dart';

/// Combinatorial template analysis in the style popularized by Lottery Codex.
///
/// Main numbers are split into four groups — low-odd, low-even, high-odd,
/// high-even. A "template" is how many of the 5 drawn numbers fall in each
/// group, e.g. 1-2-1-1. With 5 balls and 4 groups there are always 56
/// templates. Each template's probability comes from exact combinatorics
/// (number of tickets that fit it ÷ all possible tickets), not from past
/// results; past results are only used to compare actual vs expected.

const codexGroupNames = ['Low odd', 'Low even', 'High odd', 'High even'];
const codexGroupShort = ['LO', 'LE', 'HO', 'HE'];

enum CodexTier {
  best('Best'),
  good('Good'),
  occasional('Occasional'),
  rare('Rare');

  final String label;
  const CodexTier(this.label);
}

/// Exact binomial coefficient as a double (fine for lottery-sized numbers).
double choose(int n, int k) {
  if (k < 0 || k > n) return 0;
  var r = 1.0;
  for (var i = 0; i < k; i++) {
    r = r * (n - i) / (i + 1);
  }
  return r;
}

class CodexTemplate {
  final List<int> counts; // per group: LO, LE, HO, HE
  final double probability;
  final CodexTier tier;
  final int actual; // times it happened in the analysed draws
  final int? gap; // draws since it last hit (0 = latest draw); null = not in window

  const CodexTemplate(this.counts, this.probability, this.tier, this.actual, this.gap);

  /// How many "expected waits" since this pattern last hit. 1.0 means it has
  /// been gone exactly as long as it normally takes to come up once.
  double overdue(int draws) => (gap ?? draws) * probability;

  String get label => counts.join('-');
  String get key => label;

  /// "Happens about once every X draws."
  double get oneIn => probability == 0 ? double.infinity : 1 / probability;
  double expectedIn(int draws) => probability * draws;
}

class CodexAnalysis {
  final GameConfig game;
  final int lowMax;
  final List<List<int>> groups; // numbers in each of the 4 groups
  final List<CodexTemplate> templates; // most likely first
  final int n; // draws analysed

  CodexAnalysis._(this.game, this.lowMax, this.groups, this.templates, this.n);

  factory CodexAnalysis.compute(GameConfig g, List<Draw> draws) {
    final lowMax = g.whiteMax ~/ 2;
    final groups = List.generate(4, (_) => <int>[]);
    for (var x = 1; x <= g.whiteMax; x++) {
      groups[_groupIndex(x, lowMax)].add(x);
    }

    // Count how often each template actually appeared.
    final actual = <String, int>{};
    final lastHit = <String, int>{};
    for (var i = 0; i < draws.length; i++) {
      final k = _countsFor(draws[i].whites, lowMax).join('-');
      actual[k] = (actual[k] ?? 0) + 1;
      lastHit.putIfAbsent(k, () => i); // draws are newest first
    }

    // Enumerate all ways to spread the balls across 4 groups.
    final total = choose(g.whiteMax, g.whiteCount);
    final raw = <(List<int>, double)>[];
    final k = g.whiteCount;
    for (var a = 0; a <= k; a++) {
      for (var b = 0; b <= k - a; b++) {
        for (var c = 0; c <= k - a - b; c++) {
          final counts = [a, b, c, k - a - b - c];
          var ways = 1.0;
          for (var i = 0; i < 4; i++) {
            ways *= choose(groups[i].length, counts[i]);
          }
          raw.add((counts, ways / total));
        }
      }
    }
    raw.sort((x, y) => y.$2.compareTo(x.$2));

    // Tiers by cumulative probability: Best covers the most likely ~50% of
    // all tickets, Good the next 30%, Occasional the next 15%, Rare the rest.
    final templates = <CodexTemplate>[];
    var cum = 0.0;
    for (final (counts, p) in raw) {
      final tier = cum < 0.50
          ? CodexTier.best
          : cum < 0.80
              ? CodexTier.good
              : cum < 0.95
                  ? CodexTier.occasional
                  : CodexTier.rare;
      cum += p;
      final key = counts.join('-');
      templates.add(CodexTemplate(counts, p, tier, actual[key] ?? 0, lastHit[key]));
    }
    return CodexAnalysis._(g, lowMax, groups, templates, draws.length);
  }

  static int _groupIndex(int x, int lowMax) {
    final low = x <= lowMax;
    final odd = x.isOdd;
    if (low) return odd ? 0 : 1;
    return odd ? 2 : 3;
  }

  static List<int> _countsFor(List<int> whites, int lowMax) {
    final c = [0, 0, 0, 0];
    for (final w in whites) {
      c[_groupIndex(w, lowMax)]++;
    }
    return c;
  }

  /// 0 = LO, 1 = LE, 2 = HO, 3 = HE.
  int groupOf(int number) => _groupIndex(number, lowMax);

  /// Count of numbers per group, in LO-LE-HO-HE order.
  List<int> countsOf(List<int> whites) => _countsFor(whites, lowMax);

  CodexTemplate templateOf(List<int> whites) {
    final key = _countsFor(whites, lowMax).join('-');
    return templates.firstWhere((t) => t.key == key);
  }

  /// Share of all possible tickets that fall in tiers up to [maxTier].
  double coverage(CodexTier maxTier) => templates
      .where((t) => t.tier.index <= maxTier.index)
      .fold(0.0, (a, t) => a + t.probability);

  /// Share of analysed draws whose template was in tiers up to [maxTier].
  double actualCoverage(CodexTier maxTier) => n == 0
      ? 0.0
      : templates
              .where((t) => t.tier.index <= maxTier.index)
              .fold(0, (a, t) => a + t.actual) /
          n;
}
