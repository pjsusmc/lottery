// Parsers for SC, GA, FL, MS, TX, VA, NY, CA, OK, PA and OH scratch-off data, tested on snippets in
// the same format as each state lottery's real pages (December 2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:nc_lottery_picker/scratchers.dart';

import '../tool/collectors.dart';

void main() {
  test('Texas: CSV + game page', () {
    const csv = '"Scratch-Off Prizes as of 12/12/2026"\r\n'
        '"Game Number","Game Name","Game Close Date","Ticket Price","Prize Level","Total Prizes in Level","Prizes Claimed"\r\n'
        '2744,"\$1,000,000 Ca\$h!",,20,"1000000","4",2\r\n'
        '2744,"\$1,000,000 Ca\$h!",,20,"5000","41",21\r\n'
        '2744,"\$1,000,000 Ca\$h!",,20,"20","586038",330606\r\n'
        '2744,"\$1,000,000 Ca\$h!",,20,"TOTAL","586083",330629\r\n'
        '2512,"Premier Winnings",,100,"10000000","4",\r\n';
    final (games, asOf) = parseTxCsv(csv);
    expect(asOf, DateTime(2026, 12, 12));
    expect(games.keys, containsAll([2744, 2512]));
    final g = games[2744]!;
    expect(g.name, r'$1,000,000 Ca$h!');
    expect(g.price, 20);
    expect(g.levels, [
      [1000000, 4, 2],
      [5000, 41, 21],
      [20, 586038, 330606],
    ]);
    expect(games[2512]!.levels.single, [10000000, 4, 0]); // blank claimed = 0

    final links = parseTxLinks(
        '<td><a href="details.html_252698648.html">2744</a></td><td><a href="/x">Other</a></td>');
    expect(links[2744],
        'https://www.texaslottery.com/export/sites/lottery/Games/Scratch_Offs/details.html_252698648.html');

    final (tickets, overall) = parseTxDetails('<p>There are approximately 6,105,050* tickets in '
        r'$1,000,000 Ca$h!.</p><p>Overall odds of winning any prize in $1,000,000 Ca$h! are 1 in 3.62**</p>');
    expect(tickets, 6105050);
    expect(overall, 3.62);

    final game = txGame(g, tickets, overall, links[2744]!)!;
    expect(game.tiers.first.value, 1000000);
    expect(game.tiers.first.remaining, 2);
    expect(game.tiers.last.odds, closeTo(6105050 / 586038, 0.01));
  });

  test('South Carolina: summary + game page', () {
    // Same markup as the real page: the number is in its own <span>.
    const summary = '<p>Updated: 12/13/2026 11:00:03 AM</p><table>'
        '<tr><th>Game Name</th><th>Ticket Price</th></tr>'
        '<tr class="available" onMouseOver="this.style.backgroundColor=\'#eeeeee\';"> '
        '<td class="PrizesRemainingGameNameColumn"> <a href="/Games/InstantGame?gameId=1688">'
        '<span name="l1"> THE PRICE IS RIGHT&trade;</span>&nbsp;(#<span name="l2">1688</span>)</a> </td>'
        '<td data-th="Ticket Price">\$5 </td><td>08/04/2026</td></tr>'
        '<tr class="not-available"> <td> <a href="/Games/InstantGame?gameId=1676"><span>Cash Lines</span>'
        '&nbsp;(#<span>1676</span>)</a> <span><br>No longer available to purchase.</span> </td>'
        '<td data-th="Ticket Price">\$3 </td></tr></table>';
    final (prices, closed, date) = parseScSummary(summary);
    expect(prices[1688], 5);
    expect(closed, {1676});
    expect(date, DateTime(2026, 12, 13));
    expect(parseScGameIds('<a href="/Games/InstantGame?gameId=1688">x</a>'), {1688});

    const page = '<title>Scratch-Off - THE PRICE IS RIGHT&trade; (Game #1688) - South Carolina Education Lottery</title>'
        '<p> <strong>Overall Odds:</strong> 1 in 3.50<br /> </p><table>'
        '<tr><th>Prize Amount By Prize Level</th><th>Estimated Number of Unclaimed Prizes</th>'
        '<th>Estimated Value of Unclaimed Prizes</th><th>Number of Prizes at Start of Game</th>'
        '<th>Value of Prizes at Start of Game</th></tr>'
        '<tr><td>\$200,000 </td><td>2</td><td>\$400,000</td><td>4</td><td>\$800,000</td></tr>'
        '<tr><td>\$10 </td><td>164,384</td><td>\$1,643,840</td><td>278,987</td><td>\$2,789,870</td></tr>'
        '</table>';
    final g = parseScGame(page, 1688, 5)!;
    expect(g.name, 'THE PRICE IS RIGHT™');
    expect(g.overallOdds, 3.5);
    expect(g.tiers.length, 2);
    expect(g.topTier.value, 200000);
    expect(g.topTier.remaining, 2);
    expect(g.topTier.total, 4);
    expect(g.totalTickets, closeTo(3.5 * (4 + 278987), 1));
  });

  test('Mississippi: game page', () {
    const page = '<h1 class="title">Millionaire Maker</h1>'
        '<table><tr><td>Ticket Price</td><td>\$30</td></tr><tr><td>Overall Odds</td><td>1:3.84</td></tr>'
        '<tr><td>Game Number</td><td>232</td></tr></table>'
        '<figure><table><thead><tr><th><strong>Prize Value</strong></th><th><strong>Odds 1 in*</strong></th>'
        '<th><strong>Original Prize Count</strong></th><th><strong>Remaining Prize Count</strong></th></tr>'
        '<tr\nclass=second-chance-prize-row><th\nclass=c>\$500</th><th>—</th><th>2nd Chance Prize</th><th>1</th></tr></thead>'
        '<tbody><tr><td>\$1,000,000</td><td>553,320.02</td><td>10</td><td>7</td></tr>'
        '<tr><td>\$50</td><td>6.67</td><td>829,980</td><td>536,033</td></tr></tbody></table></figure>';
    expect(parseMsLinks('<a href="https://www.mslottery.com/instantgames/millionaire-maker/">x</a>'),
        ['https://www.mslottery.com/instantgames/millionaire-maker/']);
    // Minified markup with unquoted attributes, as on the live site.
    expect(
        parseMsLinks('<a\nclass=card href=https://www.mslottery.com/instantgames/neon-9s/>'
            '<a href=https://www.mslottery.com/instantgames/neon-9s/#x>'),
        ['https://www.mslottery.com/instantgames/neon-9s/']);
    final g = parseMsGame(page, 'https://www.mslottery.com/instantgames/millionaire-maker/')!;
    expect(g.number, 232);
    expect(g.name, 'Millionaire Maker');
    expect(g.price, 30);
    expect(g.overallOdds, 3.84);
    expect(g.tiers.length, 2); // the 2nd-chance row is not a prize level
    expect(g.topTier.remaining, 7);
    expect(g.tiers.last.odds, 6.67);
  });

  test('Georgia: top prizes only', () {
    const page = '<p>Data as of Sunday, December 6, 2026</p><script>var d=['
        '{"gameId":"1876","gameName":" \$1,500,000 MAX","ticketPrice":"\$10","topPrize":"\$1,500,000","claimed":"2","total":"3","status":["true"]},'
        '{"gameId":"1875","gameName":"\$400,000 Fortune","ticketPrice":"\$5","topPrize":"\$400,000","claimed":"3","total":"3","status":["true"]}];</script>';
    final r = parseGa(page);
    expect(r.dataDate, DateTime(2026, 12, 6));
    expect(r.games.length, 2);
    final g = r.games.first;
    expect(g.topOnly, isTrue);
    expect(g.name, r'$1,500,000 MAX');
    expect(g.price, 10);
    expect(g.topLeft, 1);
    expect(g.topTotal, 3);
    expect(r.games[1].hasTopPrize, isFalse);
    // Survives the JSON cache round trip.
    final back = ScratchGame.fromJson(g.toJson());
    expect(back.topOnly, isTrue);
    expect(back.url, 'https://www.galottery.com/en-us/games/scratchers/1876.html');
  });

  test('Florida: headless-browser rows', () {
    const raw = '{"games":[{"id":"1633","name":"\$1,000,000 Cash Stacks","price":5,"overall":3.95,'
        '"rows":[["\$1,000,000","1-in-3547020","1 of 4"],["\$10","1-in-10","249,571 of 1,418,684"],'
        '["\$5","1-in-10","272,471 of 1,418,808"]]}]}';
    final g = parseFl(raw).games.single;
    expect(g.number, 1633);
    expect(g.price, 5);
    expect(g.tiers.length, 3);
    expect(g.topTier.total, 4);
    expect(g.topTier.remaining, 1);
    expect(g.tiers.last.odds, 10);
    expect(g.link, 'https://floridalottery.com/games/scratch-offs/view?id=1633');
  });

  test('Virginia: game list + game page', () {
    const list = '{"currentPage":0,"totalPages":1,"data":['
        '{"Title":"\$1,000,000 GOLD RUSH                              ","GameID":2309,"TicketPrice":"\$50","TopPrize":"\$1M*"},'
        '{"Title":"A Win For Education","GameID":2286,"TicketPrice":"\$","TopPrize":"\$0"}],"errors":null}';
    final games = parseVaList(list);
    expect(games.length, 1); // the free promotional game is skipped
    expect(games.single.id, 2309);
    expect(games.single.name, r'$1,000,000 GOLD RUSH');
    expect(games.single.price, 50);

    const page = '<p>Odds of Winning Overall: 1 in 3</p><p>Odds of Winning Top Prize: 1 in 734,400</p>'
        '<table><tr><th>Prize Amount</th><th>Winning Tickets At Start</th><th>Winning Tickets Unclaimed</th></tr>'
        '<tr><td>\$1,000,000*</td><td>5</td><td>1</td></tr>'
        '<tr><td>\$50,000</td><td>10</td><td>2</td></tr>'
        '<tr><td>\$100</td><td>36,720</td><td>12,001</td></tr></table>';
    final g = parseVaGame(page, 2309, r'$1,000,000 GOLD RUSH', 50)!;
    expect(g.tiers.length, 3);
    expect(g.topTier.value, 1000000); // the annuity star is ignored
    expect(g.topLeft, 1);
    expect(g.totalTickets, closeTo(734400 * 5, 1));
    expect(g.tiers.last.odds, closeTo(734400 * 5 / 36720, 0.01));
    expect(g.overallOdds, 3);
    expect(g.url, 'https://www.valottery.com/scratchers/2309');
  });

  test('New York: open data levels + game list', () {
    const games = '{"rows":[{"game_number":"1512","title":"X SERIES: 200X     ",'
        '"ticket_price":"30.00","overall_odds":"1 in 3.62"},'
        '{"game_number":"9999","title":"NO PRIZE DATA","ticket_price":"5.00","overall_odds":"1 in 4"}]}';
    const prizes = '[{"game_number":"1512","prize_amount":"\$10000000","total":"5","unpaid":"1"},'
        '{"game_number":"1512","prize_amount":"\$50","total":"3779138","unpaid":"146791"},'
        '{"game_number":"1512","prize_amount":"\$100","total":"755840","unpaid":"24420"}]';
    final r = parseNy(games, prizes);
    expect(r.games.length, 1); // 9999 has no prize levels
    final g = r.games.single;
    expect(g.name, 'X SERIES: 200X');
    expect(g.price, 30);
    expect(g.overallOdds, 3.62);
    expect(g.link, 'https://nylottery.ny.gov/scratch-off-game?game=1512');
    expect(g.tiers.first.value, 10000000);
    expect(g.tiers.first.remaining, 1);
    // tickets = 3.62 x 4,534,983 prizes
    expect(g.totalTickets, closeTo(3.62 * 4534983, 1));

    expect(nyPrizeValue(r'$1,000'), 1000);
    expect(nyPrizeValue(r'$50,000/YR/20YRS'), 625000);
    expect(nyPrizeValue(r'$1,000/WEEK/LIFE'), 780000);
    expect(nyPrizeValue('Take 5FP'), 1);
    expect(nyPrizeValue('Jackpot'), 0);
  });

  test('California: one JSON file', () {
    const json = '{"lastUpdateDateTime":"/Date(1798367516000-0800)/","games":['
        '{"gameNumber":1749,"name":"\$1 Million California Cash","price":40,"state":"Active",'
        '"winningOddsText":"2.71","productPage":"/scratchers/\$40/1-million-california-cash-1749",'
        '"prizeTiers":[{"odds":600000,"value":1000000,"type":"Cash Prize","totalNumberOfPrizes":40,"numberOfPrizesCashed":11},'
        '{"odds":10,"value":40,"type":"Free Ticket","totalNumberOfPrizes":2400000,"numberOfPrizesCashed":600000}]},'
        '{"gameNumber":1555,"name":"Old","price":1,"state":"GamesEnded","prizeTiers":[]}]}';
    final r = parseCa(json);
    expect(r.dataDate, DateTime.fromMillisecondsSinceEpoch(1798367516000));
    final g = r.games.single; // ended game skipped
    expect(g.number, 1749);
    expect(g.price, 40);
    expect(g.link, r'https://www.calottery.com/scratchers/$40/1-million-california-cash-1749');
    expect(g.tiers.first.remaining, 29);
    expect(g.tiers.last.value, 40); // free ticket = its price
    expect(g.overallOdds, 2.71);
  });

  test('Oklahoma: embedded game list + game page', () {
    const list = r'..."scratchOffs":[{\"ribbonColor\":null,\"gameId\":150,\"gameNumber\":\"875\",'
        r'\"topPrize\":100000,\"slug\":\"875-molten-money\",\"title\":\"Molten Money\",'
        r'\"ticketPrice\":10,\"endDate\":null},{\"gameId\":90,\"gameNumber\":\"700\",'
        r'\"slug\":\"700-old\",\"title\":\"Old\",\"ticketPrice\":5,'
        r'\"endDate\":\"2026-01-30T05:59:00.000-06:00\"}]';
    final games = parseOkList(list, DateTime(2026, 12, 27));
    expect(games.length, 1); // sales ended for 700
    expect(games.single.slug, '875-molten-money');
    expect(games.single.price, 10);

    const page = '<p>TOTAL TICKETS IN GAME</p><p>1,752,840</p><p>OVERALL ODDS</p><p>1 in 2.89</p>'
        '<table><tr><th>Prize</th><th>Remaining Prizes</th><th>Total Prizes</th></tr>'
        '<tr><td>\$10</td><td>143,612</td><td>146,089</td></tr>'
        '<tr><td>\$100,000</td><td>3</td><td>3</td></tr></table>'
        '<table><tr><th>Prize</th><th>Approx. Odds 1 in:</th></tr>'
        '<tr><td>\$10</td><td>6</td></tr><tr><td>\$100,000</td><td>292,140</td></tr></table>';
    final g = parseOkGame(page, 875, 'Molten Money', 10, 'https://oklottery.com/games/scratchers/875-molten-money')!;
    // From the odds table (876,420 / 876,534), not the doubled published total.
    expect(g.totalTickets, closeTo(876534, 1));
    expect(g.tiers.first.value, 100000);
    expect(g.tiers.last.remaining, 143612);
    expect(g.overallOdds, 2.89);
  });
  test('Pennsylvania: game list + top prizes left + rules table', () {
    const list = '{"totalItems":2,"items":[{"gameNumber":"1808","gameName":"Let it Snow",'
        '"slug":"let-it-snow-1808","ticketPrice":"\$30","odds":"1:2.85","isSalesEnded":false},'
        '{"gameNumber":"1700","gameName":"Ended","slug":"x","ticketPrice":"\$5","isSalesEnded":true}]}';
    final l = parsePaList(list);
    expect(l.total, 2);
    expect(l.games.single.number, 1808);
    expect(l.games.single.odds, 2.85);

    const game = '{"prizes":[{"tier":1,"desc":"\$1,000,000","remaining":"3"},'
        '{"tier":2,"desc":"\$900","remaining":"10,800"}],'
        '"rulesUrl":"https://www.pacodeandbulletin.gov/x.html","amendedRulesUrl":null}';
    final info = parsePaGame(game);
    expect(info.rules, 'https://www.pacodeandbulletin.gov/x.html');
    expect(info.left, {1000000.0: 3, 900.0: 10800});

    const rules = '<table><tr><td>Win With:</td><td>Win:</td><td>Approximate Odds Are 1 In:</td>'
        '<td>Approximate No. Of Winners Per 3,600,000 Tickets:</td></tr>'
        '<tr><td>\$30 w/ GOGGLES</td><td>\$30</td><td>12</td><td>300,000</td></tr>'
        '<tr><td>\$450 x 2</td><td>\$900</td><td>800</td><td>4,500</td></tr>'
        '<tr><td>FLURRIES</td><td>\$900</td><td>400</td><td>9,000</td></tr>'
        '<tr><td>LIFE SYMBOL</td><td>\$500/WEEK/ LIFE</td><td>2,700,000</td><td>4</td></tr>'
        '<tr><td>\$1,000,000</td><td>\$1,000,000</td><td>1,200,000</td><td>3</td></tr></table>';
    final r = parsePaRules(rules);
    expect(r.tickets, 3600000);
    expect(r.printed, {30.0: 300000, 900.0: 13500, 1000000.0: 3});
    expect(r.lifePrizes, 4);

    final g = paGame(l.games.single, info.left, r.printed, 0, r.tickets)!;
    expect(g.link, 'https://www.palottery.pa.gov/scratch-off/let-it-snow-1808');
    // $900: 10,800 of 13,500 left = 80%, so the $30 level (not reported) is
    // assumed 80% left too.
    expect(g.tiers.last.value, 30);
    expect(g.tiers.last.remaining, 240000);
    expect(g.tiers.first.remaining, 3);

    // "For life" prize: the site's value takes the rules' count.
    final life = paGame(l.games.single, {350000.0: 1, 900.0: 10800}, r.printed, 4, r.tickets)!;
    final lifeTier = life.tiers.firstWhere((t) => t.value == 350000);
    expect(lifeTier.total, 4);
    expect(lifeTier.remaining, 1);
  });

  test('Ohio: headless-browser prize list', () {
    const raw = '{"prizes":[{"gameCode":"762 ","gameName":"Billion","ticketPrice":50.0,'
        '"prizeRemainingValues":[{"prizeValue":100.0,"totalPrizes":5183958,"prizesLeft":1683492,"description":"\$ 100.00"},'
        '{"prizeValue":50000.0,"totalPrizes":110,"prizesLeft":39,"description":"\$50K/YR FOR 20 YRS"},'
        '{"prizeValue":0.0,"totalPrizes":500,"prizesLeft":100,"description":"ENTRY TICKET"}]},'
        '{"gameCode":"999","gameName":"Closed","ticketPrice":5.0,"prizeRemainingValues":[{"prizeValue":5.0,"totalPrizes":10,"prizesLeft":1,"description":"\$5"}]}],'
        '"games":{"50":[{"gameNumber":"762","oddsOfWinning":"1 in 4.10.","closingDate":"0001-01-01T00:00:00",'
        '"nodeAliasPath":"/Games/Scratch-Offs/\$50-Games/Billion"}],'
        '"5":[{"gameNumber":"999","oddsOfWinning":"1 in 4","closingDate":"2026-06-01T00:00:00","nodeAliasPath":"/x"}]}}';
    final r = parseOh(raw, DateTime(2026, 12, 27));
    final g = r.games.single; // 999 has closed
    expect(g.number, 762);
    expect(g.overallOdds, 4.10);
    expect(g.link, r'https://www.ohiolottery.com/games/scratch-offs/$50-games/billion');
    expect(g.tiers.length, 2); // entry ticket left out
    expect(g.tiers.first.value, 50000 * 20 * 0.625);
    expect(g.tiers.last.remaining, 1683492);
    expect(g.totalTickets, closeTo(4.10 * 5184568, 1));
  });

  test('Kentucky: games page + rules PDF text', () {
    const page = '<h4 class="panel-title"><span></span>\$1,000,000 LUCK - 848</h4>'
        '<span>Value:&nbsp;</span><b>\$20</b><span>Overall Odds:&nbsp;</span><b>1:3.57</b>'
        '<span>Game #:&nbsp;</span><b>848</b><table>'
        '<tr><td>\$862,000</td><td>1</td></tr><tr><td>\$20</td><td> 128,670</td></tr></table>'
        "<a href='/export/kylmod/galleries/documents/KYLottery_ScratchOffRules/KY-848-RRs.pdf' >Download Rules</a>"
        '<!-- Each game end -->'
        '<h4 class="panel-title">No Rules - 1</h4><b>Value: \$1</b> Overall Odds: 1:4 Game #: 1'
        '<!-- Each game end -->';
    final list = parseKyGames(page);
    expect(list.length, 1);
    final g = list.single;
    expect(g.name, r'$1,000,000 LUCK');
    expect(g.price, 20);
    expect(g.odds, 3.57);
    expect(g.rules, 'https://www.kylottery.com/export/kylmod/galleries/documents/KYLottery_ScratchOffRules/KY-848-RRs.pdf');
    expect(g.left, {862000.0: 1, 20.0: 128670});

    const pdf = '     PRIZE                          WINNERS                    ODDS OF 1:\n'
        '     \$20                             384,000                   7.50\n'
        '     \$1,000                          984                       2,926.83\n'
        '     \$50,000 a year for 20 years 3                             960,000.00\n'
        '     (or \$862,000 if cash option is chosen)\n'
        '     \$1,000,000 (lump sum)          2                             1,440,000.00\n'
        '     TOTAL GAME ODDS                                           3.57\n';
    final r = parseKyRules(pdf);
    expect(r.printed, {20.0: 384000, 1000.0: 984, 862000.0: 3, 1000000.0: 2});
    expect(r.tickets, closeTo(2880000, 1000));

    final game = kyGame(g, r.printed, r.tickets)!;
    expect(game.tiers.length, 2); // only levels the page lists
    expect(game.tiers.first.value, 862000);
    expect(game.tiers.first.remaining, 1);
    expect(game.tiers.last.remaining, 128670);
  });
}
