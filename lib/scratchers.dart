/// NC scratch-off analysis built from two public nclottery.com pages:
///  * /scratch-off-prizes-remaining  – every prize tier of every active game
///    (value, original odds, total prizes, prizes still unclaimed)
///  * /scratch-off                   – the ticket price of each game
///
/// The lottery doesn't publish how many tickets have been sold, so it is
/// estimated from how many mid-sized prizes (2x–20x the ticket price, tiers
/// with 1,000+ prizes) have been claimed: those are plentiful and get cashed
/// promptly. Tiny prizes are left out of the estimate because many are
/// cashed late or never.
library;

class PrizeTier {
  final double value;
  final double odds; // original "1 in X"
  final int total;
  final int remaining;

  const PrizeTier(this.value, this.odds, this.total, this.remaining);

  double get fractionLeft => total == 0 ? 0.0 : remaining / total;
}

class ScratchGame {
  final int number;
  final String name;
  final int price;
  final bool priceEstimated;
  final List<PrizeTier> tiers; // highest value first

  /// True when the state only publishes the top prize (Georgia): [tiers] then
  /// holds just that one level and returns can't be estimated.
  final bool topOnly;

  /// Published overall odds ("1 in X"), when known.
  final double? overallOdds;

  /// The game's page on the state lottery's site, when known.
  final String? link;

  // Derived
  late final double totalTickets;
  late final double soldFraction;
  late final double originalReturn; // expected prize $ per $1 at launch
  late final double currentReturn; // same, for the tickets still unsold
  late final PrizeTier topTier;
  late final double originalAnyPrizeOdds; // 1 in X

  ScratchGame({
    required this.number,
    required this.name,
    required this.price,
    required this.priceEstimated,
    required List<PrizeTier> tiers,
    this.topOnly = false,
    this.overallOdds,
    this.link,
  }) : tiers = [...tiers]..sort((a, b) => b.value.compareTo(a.value)) {
    _compute();
  }

  String get url => link ?? 'https://nclottery.com/scratch-off/$number';

  Map<String, dynamic> toJson() => {
        'n': number,
        'name': name,
        'p': price,
        'pe': priceEstimated,
        't': [for (final t in tiers) [t.value, t.odds, t.total, t.remaining]],
        if (topOnly) 'top': true,
        if (overallOdds != null) 'oo': overallOdds,
        if (link != null) 'u': link,
      };

  factory ScratchGame.fromJson(Map<String, dynamic> j) => ScratchGame(
        number: j['n'] as int,
        name: j['name'] as String,
        price: j['p'] as int,
        priceEstimated: j['pe'] as bool? ?? false,
        tiers: [
          for (final t in j['t'] as List)
            PrizeTier((t[0] as num).toDouble(), (t[1] as num).toDouble(), t[2] as int, t[3] as int),
        ],
        topOnly: j['top'] as bool? ?? false,
        overallOdds: (j['oo'] as num?)?.toDouble(),
        link: j['u'] as String?,
      );
  int get topLeft => topTier.remaining;
  int get topTotal => topTier.total;
  bool get hasTopPrize => topLeft > 0;
  double get improvement => currentReturn - originalReturn;

  /// Share of top prizes left compared with share of tickets left.
  /// Above 1 means the remaining tickets hold more than their share.
  double get topPrizeIndex {
    if (topOnly) return topTier.fractionLeft;
    final left = 1 - soldFraction;
    return left <= 0.01 ? topTier.fractionLeft / 0.01 : topTier.fractionLeft / left;
  }

  void _compute() {
    topTier = tiers.first;
    final p = price.toDouble();

    if (topOnly) {
      totalTickets = 0;
      soldFraction = 0;
      originalReturn = 0;
      currentReturn = 0;
      originalAnyPrizeOdds = overallOdds ?? 0;
      return;
    }

    // Total tickets printed: the tier with the most prizes gives the most
    // precise figure (odds × count).
    final biggest = tiers.reduce((a, b) => b.total > a.total ? b : a);
    totalTickets = biggest.odds * biggest.total;
    final allPrizes = tiers.fold<int>(0, (a, t) => a + t.total);
    originalAnyPrizeOdds = allPrizes == 0 ? 0.0 : totalTickets / allPrizes;

    var ref = tiers.where((t) => t.value >= 2 * p && t.value <= 20 * p && t.total >= 1000).toList();
    if (ref.isEmpty) ref = tiers.where((t) => t.total >= 1000).toList();
    if (ref.isEmpty) ref = tiers;
    final rn = ref.fold<int>(0, (a, t) => a + t.total);
    final rr = ref.fold<int>(0, (a, t) => a + t.remaining);
    soldFraction = rn == 0 ? 0.0 : (1 - rr / rn).clamp(0.0, 0.99).toDouble();
    final ticketsLeft = totalTickets * (1 - soldFraction);

    final ev0 = tiers.fold<double>(0, (a, t) => a + t.value * t.total) / totalTickets;
    // Small prizes (< 2x price) are assumed to keep their original rate.
    final smallEv = tiers
            .where((t) => t.value < 2 * p)
            .fold<double>(0, (a, t) => a + t.value * t.total) /
        totalTickets;
    final bigLeft = tiers
        .where((t) => t.value >= 2 * p)
        .fold<double>(0, (a, t) => a + t.value * t.remaining);
    final ev = smallEv + (ticketsLeft > 0 ? bigLeft / ticketsLeft : 0.0);

    originalReturn = p == 0 ? 0.0 : ev0 / p;
    currentReturn = p == 0 ? 0.0 : ev / p;
  }
}

/// "\$1,000" -> 1000. Shared with the data collectors in tool/.
double parseMoney(String s) => _num(s);

/// Decodes the few HTML entities that appear in game names.
String decodeHtml(String s) => _decode(s);

double _num(String s) =>
    double.tryParse(s.replaceAll('&nbsp;', '').replaceAll(RegExp(r'[$,\s]'), '')) ?? 0;

String _decode(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&#039;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&reg;', '®')
    .replaceAll('&trade;', '™')
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The date NC's prize counts run through ("...not yet claimed through 11/17/2026").
DateTime? parseClaimsThrough(String html) {
  // NC wraps the date in bold: "claimed through <b>12/12/2026</b>".
  final m = RegExp(r'claimed\s+through\s*(?:<[^>]*>\s*)*(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(html);
  if (m == null) return null;
  return DateTime(int.parse(m[3]!), int.parse(m[1]!), int.parse(m[2]!));
}

/// Ticket price by game number, from the /scratch-off listing page.
Map<int, int> parsePrices(String html) {
  final out = <int, int>{};
  final re = RegExp(r'price_(\d+)"\s*>\s*<a href="/scratch-off/(\d+)/');
  for (final m in re.allMatches(html)) {
    out[int.parse(m[2]!)] = int.parse(m[1]!);
  }
  return out;
}

final _nameRe = RegExp(r'class="gamename"><a [^>]*>([^<]*)</a>');
final _numberRe = RegExp(r'Game Number:</b>\s*(\d+)');
final _tierRe = RegExp(
  r'class="PrizeValue">([^<]*)<[\s\S]*?'
  r'class="OriginalOdds">([^<]*)<[\s\S]*?'
  r'class="PrizeCount">([^<]*)<[\s\S]*?'
  r'class="PrizeCountRemaining">([^<]*)<',
);

/// Parses the prizes-remaining page and joins in prices.
List<ScratchGame> parseScratchGames(String prizesHtml, Map<int, int> prices) {
  final games = <ScratchGame>[];
  final chunks = prizesHtml.split('class="datatable"').skip(1);
  for (final chunk in chunks) {
    final nm = _nameRe.firstMatch(chunk);
    final no = _numberRe.firstMatch(chunk);
    if (nm == null || no == null) continue;
    final tiers = <PrizeTier>[];
    for (final m in _tierRe.allMatches(chunk)) {
      final t = PrizeTier(_num(m[1]!), _num(m[2]!), _num(m[3]!).round(), _num(m[4]!).round());
      if (t.value > 0 && t.odds > 0 && t.total > 0) tiers.add(t);
    }
    if (tiers.isEmpty) continue;
    final number = int.parse(no[1]!);
    final known = prices[number];
    // Fallback: the smallest prize is almost always the ticket price.
    final price = known ?? tiers.map((t) => t.value).reduce((a, b) => a < b ? a : b).round();
    games.add(ScratchGame(
      number: number,
      name: _decode(nm[1]!),
      price: price < 1 ? 1 : price,
      priceEstimated: known == null,
      tiers: tiers,
    ));
  }
  return games;
}
