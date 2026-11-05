import 'dart:math';

import 'codex.dart';
import 'games.dart';
import 'stats.dart';

enum Weighting {
  random('Pure random', 'Every number equally likely'),
  hot('Hot', 'Favor numbers drawn most in the window'),
  due('Due', 'Favor numbers not drawn for a while'),
  codex('Codex', 'Only use the most likely low/high + odd/even templates (Lottery Codex method)');

  final String label;
  final String help;
  const Weighting(this.label, this.help);
}

class Ticket {
  final List<int> whites;
  final int bonus;
  final DateTime created;

  Ticket(this.whites, this.bonus, {DateTime? created})
      : created = created ?? DateTime.now();

  String get key => '${whites.join('-')}|$bonus';

  Map<String, dynamic> toJson() =>
      {'w': whites, 'b': bonus, 'c': created.toIso8601String()};

  factory Ticket.fromJson(Map<String, dynamic> j) => Ticket(
        (j['w'] as List).map((e) => e as int).toList(),
        j['b'] as int,
        created: DateTime.tryParse(j['c'] as String? ?? ''),
      );

  @override
  String toString() =>
      '${whites.map((w) => w.toString().padLeft(2, '0')).join(' ')}  +  ${bonus.toString().padLeft(2, '0')}';
}

class PickGenerator {
  final Random _rng;
  PickGenerator([Random? rng]) : _rng = rng ?? Random.secure();

  /// Builds [count] distinct tickets.
  ///
  /// [weighting] tilts the odds toward hot or overdue numbers.
  /// [patternFilter] rejects tickets whose odd/even split, low/high split or
  /// sum is unusual compared with the draw history, and any combination that
  /// has already been drawn.
  List<Ticket> generate({
    required GameConfig game,
    required GameStats stats,
    required Weighting weighting,
    required bool patternFilter,
    required int count,
    CodexAnalysis? codex,
    CodexTier codexMaxTier = CodexTier.best,
    bool codexDue = false,
  }) {
    if (weighting == Weighting.codex && codex != null) {
      return _generateCodex(game, stats, codex, codexMaxTier, count, codexDue);
    }
    final wWeights = _weights(game.whiteMax, stats.whiteCounts, stats.whiteGap, stats.n, weighting);
    final bWeights = _weights(game.bonusMax, stats.bonusCounts, stats.bonusGap, stats.n, weighting);

    final useFilter = patternFilter && stats.n >= 20;
    final oddOk = GameStats.commonValues(stats.oddHist, 0.75);
    final lowOk = GameStats.commonValues(stats.lowHist, 0.75);

    final out = <Ticket>[];
    final seen = <String>{};
    for (var t = 0; t < count; t++) {
      Ticket? ticket;
      for (var attempt = 0; attempt < 5000; attempt++) {
        final whites = _sample(wWeights, game.whiteCount)..sort();
        final bonus = _sample(bWeights, 1).first;
        final candidate = Ticket(whites, bonus);
        if (seen.contains(candidate.key)) continue;
        ticket = candidate;
        if (!useFilter) break;
        final odd = whites.where((w) => w.isOdd).length;
        final low = whites.where((w) => w <= stats.lowMax).length;
        final sum = whites.fold(0, (a, b) => a + b);
        if (oddOk.contains(odd) &&
            lowOk.contains(low) &&
            sum >= stats.sumP10 &&
            sum <= stats.sumP90 &&
            !stats.pastCombos.contains(whites.join('-'))) {
          break;
        }
      }
      if (ticket != null) {
        seen.add(ticket.key);
        out.add(ticket);
      }
    }
    return out;
  }

  /// Codex mode: choose a template from the allowed tiers (in proportion to
  /// its true probability), then fill each group with random numbers from it.
  /// Every number within a group is equally likely.
  ///
  /// With [due], a pattern's weight is multiplied by (1 + overdue), so a
  /// pattern that just hit keeps its normal weight and one that has been gone
  /// for twice its usual wait gets 3x.
  List<Ticket> _generateCodex(GameConfig game, GameStats stats, CodexAnalysis codex,
      CodexTier maxTier, int count, bool due) {
    final allowed = codex.templates.where((t) => t.tier.index <= maxTier.index).toList();
    final tWeights = allowed
        .map((t) => due ? t.probability * (1 + t.overdue(codex.n)) : t.probability)
        .toList();
    final bWeights = List<double>.generate(game.bonusMax + 1, (i) => i == 0 ? 0.0 : 1.0);
    final out = <Ticket>[];
    final seen = <String>{};
    for (var t = 0; t < count; t++) {
      for (var attempt = 0; attempt < 5000; attempt++) {
        var r = _rng.nextDouble() * tWeights.fold(0.0, (a, b) => a + b);
        var template = allowed.last;
        for (var i = 0; i < allowed.length; i++) {
          r -= tWeights[i];
          if (r <= 0) {
            template = allowed[i];
            break;
          }
        }
        final whites = <int>[];
        for (var gi = 0; gi < 4; gi++) {
          final pool = [...codex.groups[gi]]..shuffle(_rng);
          whites.addAll(pool.take(template.counts[gi]));
        }
        whites.sort();
        final ticket = Ticket(whites, _sample(bWeights, 1).first);
        if (seen.contains(ticket.key) && attempt < 4999) continue;
        if (stats.pastCombos.contains(whites.join('-')) && attempt < 4999) continue;
        seen.add(ticket.key);
        out.add(ticket);
        break;
      }
    }
    return out;
  }

  /// Weight per ball number (index 0 unused). +1 smoothing keeps every
  /// number possible.
  List<double> _weights(int max, List<int> counts, List<int?> gaps, int n, Weighting w) {
    return List<double>.generate(max + 1, (i) {
      if (i == 0) return 0.0;
      return switch (w) {
        Weighting.random || Weighting.codex => 1.0,
        Weighting.hot => counts[i] + 1.0,
        Weighting.due => (gaps[i] ?? n) + 1.0,
      };
    });
  }

  /// Weighted sampling without replacement.
  List<int> _sample(List<double> weights, int k) {
    final w = [...weights];
    final picks = <int>[];
    for (var j = 0; j < k; j++) {
      final total = w.fold(0.0, (a, b) => a + b);
      var r = _rng.nextDouble() * total;
      var chosen = w.length - 1;
      for (var i = 1; i < w.length; i++) {
        if (w[i] <= 0) continue;
        r -= w[i];
        if (r <= 0) {
          chosen = i;
          break;
        }
      }
      // Guard against floating-point leftovers landing on a used slot.
      if (w[chosen] <= 0) {
        chosen = w.indexWhere((x) => x > 0);
      }
      picks.add(chosen);
      w[chosen] = 0;
    }
    return picks;
  }
}
