import 'package:flutter_test/flutter_test.dart';
import 'package:nc_lottery_picker/scratchers.dart';

String _row(String v, String o, String n, String r) => '''
<tr><td><span id="x" class="PrizeValue">$v</span></td>
<td><span id="x" class="OriginalOdds">$o</span></td>
<td><span id="x" class="PrizeCount">$n</span></td>
<td><span id="x" class="PrizeCountRemaining">$r</span></td></tr>''';

String _game(int no, String name, List<String> rows) => '''
<table class="datatable"><thead><tr><th colspan="4" class="ticketdetails">
<span class="gamename"><a href="/scratch-off/$no/x">$name</a></span>
<span class="gamestats"><span class="gamenumber"><b>Game Number:</b> $no</span></span>
</th></tr></thead><tbody>${rows.join()}</tbody></table>''';

// Shaped like nclottery.com/scratch-off-prizes-remaining (values from game 993).
final _prizes = '<html>${_game(993, r'$5,000 Triple Play', [
      _row(r'$5,000', '1,396,500', '6', '3'),
      _row(r'$500', '418,950', '20', '4'),
      _row(r'$100', '9,927.73', '844', '101'),
      _row(r'$50', '4,038.07', '2,075', '237'),
      _row(r'$20', '749.26', '11,183', '2,042'),
      _row(r'$10', '60.01', '139,616', '18,780'),
      _row(r'$5', '49.99', '167,614', '28,419'),
      _row(r'$2', '13.04', '642,382', '127,457'),
      _row(r'$1', '12', '698,240', '114,329'),
    ])}${_game(1, 'Lady &amp; Luck', [
      _row(r'$100', '100', '1,000', '0'),
      _row(r'$10', '10', '10,000', '5,000'),
    ])}</html>';

const _list = '''
<div class="box tile price_1">
  <a href="/scratch-off/993/5000-triple-play">
''';

void main() {
  test('parses prices and prize tiers', () {
    final prices = parsePrices(_list);
    expect(prices[993], 1);
    final games = parseScratchGames(_prizes, prices);
    expect(games.length, 2);
    final g = games.first;
    expect(g.number, 993);
    expect(g.price, 1);
    expect(g.priceEstimated, isFalse);
    expect(g.tiers.length, 9);
    expect(g.topTier.value, 5000);
    expect(g.topLeft, 3);
    expect(g.totalTickets, closeTo(8378880, 5000));
    // Only 9 of the game's 11 tiers are included here, so this is below its real 60.5%.
    expect(g.originalReturn, closeTo(0.557, 0.001));
    expect(g.soldFraction, greaterThan(0.7));
    expect(g.currentReturn, inInclusiveRange(0.4, 0.9));
    expect(games[1].name, 'Lady & Luck');
    expect(games[1].priceEstimated, isTrue); // falls back to smallest prize
    expect(games[1].price, 10);
    expect(games[1].hasTopPrize, isFalse);
  });

  test('round-trips through JSON cache', () {
    final g = parseScratchGames(_prizes, parsePrices(_list)).first;
    final back = ScratchGame.fromJson(g.toJson());
    expect(back.currentReturn, closeTo(g.currentReturn, 1e-9));
    expect(back.tiers.length, g.tiers.length);
  });

  test('reads NC claims-through date', () {
    expect(
        parseClaimsThrough('Remaining prizes are updated daily and shows prizes not yet '
            'claimed through 11/17/2026. A status of'),
        DateTime(2026, 11, 17));
    // The real page puts the date in bold tags.
    expect(
        parseClaimsThrough('shows prizes not yet claimed through <b>12/12/2026</b>. A status'),
        DateTime(2026, 12, 12));
    expect(parseClaimsThrough('nothing here'), isNull);
  });
}
