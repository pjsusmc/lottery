// Scratch-off collectors for states other than NC. Each turns a state
// lottery's public pages into ScratchGame objects (lib/scratchers.dart), so
// the app treats every state the same way.
//
// Every prize level ends up with: value, original odds ("1 in X"), prizes
// printed and prizes left. States publish these differently:
//   TX  one CSV of printed/claimed per level; ticket counts from game pages
//   SC  game pages: unclaimed / at start per level, plus overall odds
//   MS  game pages: odds, original and remaining per level
//   FL  game pages render their table with JavaScript, so tool/florida.mjs
//       reads them in a headless browser and this file converts the result
//   GA  only top prizes are published (topOnly games)
//   VA  game list from a form POST; game pages: at start / unclaimed per
//       level, plus top-prize odds (which give the exact ticket count)
//   NY  state open data (data.ny.gov) has paid / unpaid / total per level;
//       the lottery's game list adds price and overall odds
//   CA  one JSON file: every level with printed and cashed counts
//   OK  game list embedded in the scratchers page; game pages have
//       remaining / total per level and the total tickets in the game
//   PA  game list and top-six "prizes left" from the site; printed counts
//       from each game's official rules (PA Bulletin)
//   OH  prize list (printed / left per level) read in a headless browser
//       by tool/florida/ohio.mjs, like Florida
//   KY  prizes left from the games page; printed counts from each game's
//       rules PDF (text read with pdftotext)
import 'dart:convert';

import 'package:nc_lottery_picker/scratchers.dart';

typedef Getter = Future<String> Function(String url);
typedef Poster = Future<String> Function(String url, String formBody);

class StateResult {
  final List<ScratchGame> games;
  final DateTime? dataDate; // the state's own "as of" date, when published
  const StateResult(this.games, this.dataDate);
}

// ---------------------------------------------------------------- helpers

String _text(String html) => decodeHtml(html.replaceAll(RegExp(r'<[^>]*>'), ' '));

List<String> _cells(String rowHtml) => RegExp(r'<t[dh][^>]*>([\s\S]*?)</t[dh]>')
    .allMatches(rowHtml)
    .map((m) => _text(m[1]!).trim())
    .toList();

List<String> _rows(String html) =>
    RegExp(r'<tr[\s>][\s\S]*?</tr>').allMatches(html).map((m) => m[0]!).toList();

DateTime? _mdy(RegExpMatch? m) =>
    m == null ? null : DateTime(int.parse(m[3]!), int.parse(m[1]!), int.parse(m[2]!));

const _months = {
  'january': 1, 'february': 2, 'march': 3, 'april': 4, 'may': 5, 'june': 6,
  'july': 7, 'august': 8, 'september': 9, 'october': 10, 'november': 11, 'december': 12,
};

DateTime? _monthDayYear(RegExpMatch? m) {
  if (m == null) return null;
  final month = _months[m[1]!.toLowerCase()];
  return month == null ? null : DateTime(int.parse(m[3]!), month, int.parse(m[2]!));
}

/// Runs [work] over [items], [width] at a time.
Future<List<R>> _pooled<T, R>(List<T> items, int width, Future<R> Function(T) work) async {
  final out = <R>[];
  for (var i = 0; i < items.length; i += width) {
    out.addAll(await Future.wait(items.skip(i).take(width).map(work)));
  }
  return out;
}

/// Minimal CSV reader (quoted fields, "" escapes).
List<List<String>> _csv(String text) {
  final rows = <List<String>>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    final row = <String>[];
    final f = StringBuffer();
    var q = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (q) {
        if (c == '"' && i + 1 < line.length && line[i + 1] == '"') {
          f.write('"');
          i++;
        } else if (c == '"') {
          q = false;
        } else {
          f.write(c);
        }
      } else if (c == '"') {
        q = true;
      } else if (c == ',') {
        row.add(f.toString());
        f.clear();
      } else {
        f.write(c);
      }
    }
    row.add(f.toString());
    rows.add(row);
  }
  return rows;
}

// ------------------------------------------------------------------ Texas

const _txBase = 'https://www.texaslottery.com/export/sites/lottery/Games/Scratch_Offs/';

class TxCsvGame {
  final int number;
  final String name;
  final int price;
  final List<List<int>> levels = []; // [value, printed, claimed]
  TxCsvGame(this.number, this.name, this.price);
}

/// Parses scratchoff.csv: game, name, close date, price, prize level, printed, claimed.
(Map<int, TxCsvGame>, DateTime?) parseTxCsv(String csv) {
  final games = <int, TxCsvGame>{};
  DateTime? asOf;
  for (final r in _csv(csv)) {
    if (r.length == 1) {
      asOf ??= _mdy(RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(r[0]));
      continue;
    }
    if (r.length < 7) continue;
    final no = int.tryParse(r[0].trim());
    final level = int.tryParse(r[4].replaceAll(RegExp(r'[$,\s]'), ''));
    if (no == null || level == null) continue; // header and TOTAL rows
    final g = games.putIfAbsent(no, () => TxCsvGame(no, r[1].trim(), int.tryParse(r[3].trim()) ?? 0));
    g.levels.add([level, int.tryParse(r[5].trim()) ?? 0, int.tryParse(r[6].trim()) ?? 0]);
  }
  return (games, asOf);
}

/// Game number -> details page URL, from all.html (link text is the number).
Map<int, String> parseTxLinks(String allHtml) {
  final out = <int, String>{};
  final re = RegExp(r'''<a[^>]+href=["']([^"']*details\.html[^"']*)["'][^>]*>\s*(\d{3,6})\s*</a>''');
  for (final m in re.allMatches(allHtml)) {
    out[int.parse(m[2]!)] = Uri.parse(_txBase).resolve(m[1]!).toString();
  }
  return out;
}

/// (tickets printed, overall odds) from a game's details page.
(double?, double?) parseTxDetails(String html) {
  final t = _text(html);
  final tk = RegExp(r'approximately\s+([\d,]+)\*?\s+tickets', caseSensitive: false).firstMatch(t);
  final od = RegExp(r'Overall odds of winning any prize in .*? are 1 in ([\d.]+)', caseSensitive: false)
      .firstMatch(t);
  return (tk == null ? null : parseMoney(tk[1]!), od == null ? null : double.tryParse(od[1]!));
}

ScratchGame? txGame(TxCsvGame g, double? tickets, double? overall, String link) {
  if (g.levels.isEmpty || g.price <= 0) return null;
  final printed = g.levels.fold<int>(0, (a, l) => a + l[1]);
  final n = tickets ?? (overall == null ? null : overall * printed);
  if (n == null || n <= 0) return null;
  return ScratchGame(
    number: g.number,
    name: g.name,
    price: g.price,
    priceEstimated: false,
    overallOdds: overall,
    link: link,
    tiers: [
      for (final l in g.levels)
        if (l[1] > 0) PrizeTier(l[0].toDouble(), n / l[1], l[1], (l[1] - l[2]).clamp(0, l[1]).toInt()),
    ],
  );
}

Future<StateResult> collectTX(Getter get) async {
  final (csvGames, asOf) = parseTxCsv(await get('${_txBase}scratchoff.csv'));
  final links = parseTxLinks(await get('${_txBase}all.html'));
  // Only games on the current games list are still on sale.
  final active = csvGames.values.where((g) => links.containsKey(g.number)).toList();
  final games = await _pooled(active, 8, (g) async {
    try {
      final (tickets, overall) = parseTxDetails(await get(links[g.number]!));
      return txGame(g, tickets, overall, links[g.number]!);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), asOf);
}

// --------------------------------------------------------- South Carolina

const _scBase = 'https://www.sceducationlottery.com';

/// Price and still-on-sale flag by game number, from /Games/PrizesRemaining.
(Map<int, int>, Set<int>, DateTime?) parseScSummary(String html) {
  final price = <int, int>{};
  final closed = <int>{};
  for (final row in _rows(html)) {
    final c = _cells(row);
    if (c.length < 2) continue;
    // The number sits in its own tag ("(#<span>1660</span>)"), so take it
    // from the game link instead.
    final m = RegExp(r'gameId=(\d+)').firstMatch(row);
    if (m == null) continue;
    final no = int.parse(m[1]!);
    price[no] = parseMoney(c[1]).round();
    if (c[0].contains('No longer available')) closed.add(no);
  }
  final date = _mdy(RegExp(r'Updated:\s*(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(html));
  return (price, closed, date);
}

Set<int> parseScGameIds(String listHtml) =>
    RegExp(r'InstantGame\?gameId=(\d+)').allMatches(listHtml).map((m) => int.parse(m[1]!)).toSet();

ScratchGame? parseScGame(String html, int id, int price) {
  final name = RegExp(r'<title>\s*Scratch-Off\s*-\s*([\s\S]*?)\s*\(Game #', caseSensitive: false)
      .firstMatch(html);
  final od = RegExp(r'Overall Odds:\s*(?:<[^>]*>\s*)*1 in ([\d.,]+)', caseSensitive: false)
      .firstMatch(html);
  final overall = od == null ? null : parseMoney(od[1]!);
  final levels = <List<num>>[]; // value, unclaimed, at start
  for (final row in _rows(html)) {
    final c = _cells(row);
    if (c.length >= 5 && c[0].startsWith(r'$')) {
      levels.add([parseMoney(c[0]), parseMoney(c[1]).round(), parseMoney(c[3]).round()]);
    }
  }
  if (overall == null || levels.isEmpty || price <= 0) return null;
  final printed = levels.fold<num>(0, (a, l) => a + l[2]);
  final tickets = overall * printed;
  return ScratchGame(
    number: id,
    name: name == null ? 'Game $id' : decodeHtml(name[1]!),
    price: price,
    priceEstimated: false,
    overallOdds: overall,
    link: '$_scBase/Games/InstantGame?gameId=$id',
    tiers: [
      for (final l in levels)
        if (l[2] > 0) PrizeTier(l[0].toDouble(), tickets / l[2], l[2].toInt(), l[1].toInt()),
    ],
  );
}

Future<StateResult> collectSC(Getter get) async {
  final ids = parseScGameIds(await get('$_scBase/Games/InstantGames'));
  final (prices, closed, date) = parseScSummary(await get('$_scBase/Games/PrizesRemaining'));
  final todo = ids.where((id) => !closed.contains(id) && prices.containsKey(id)).toList();
  final games = await _pooled(todo, 6, (id) async {
    try {
      return parseScGame(await get('$_scBase/Games/InstantGame?gameId=$id'), id, prices[id]!);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), date);
}

// ------------------------------------------------------------- Mississippi

const _msBase = 'https://www.mslottery.com';

// The site's HTML is minified and often leaves attribute values unquoted:
// href=https://www.mslottery.com/instantgames/neon-9s/
List<String> parseMsLinks(String listHtml) => RegExp(
        r'''href=["']?((?:https://www\.mslottery\.com)?/instantgames/[^/"'?#\s>]+/)''')
    .allMatches(listHtml)
    .map((m) => m[1]!.startsWith('/') ? '$_msBase${m[1]}' : m[1]!)
    .toSet()
    .toList();

ScratchGame? parseMsGame(String html, String link) {
  final t = _text(html);
  final price = RegExp(r'Ticket Price\s*\$(\d+)').firstMatch(t);
  final no = RegExp(r'Game Number\s*(\d+)').firstMatch(t);
  final od = RegExp(r'Overall Odds\s*1\s*:\s*([\d.]+)').firstMatch(t);
  final name = RegExp(r'<h1[^>]*>([\s\S]*?)</h1>').firstMatch(html);
  if (price == null || no == null) return null;
  final label = html.indexOf('Prize Value');
  if (label < 0) return null;
  final start = html.lastIndexOf('<table', label);
  if (start < 0) return null;
  final end = html.indexOf('</table>', start);
  final table = html.substring(start, end < 0 ? html.length : end);
  // Header order: Prize Value | Odds 1 in | Original Prize Count | Remaining Prize Count
  final tableRows = _rows(table);
  if (tableRows.isEmpty) return null;
  final header = _cells(tableRows.first);
  final iOdds = header.indexWhere((h) => h.contains('Odds'));
  final iTotal = header.indexWhere((h) => h.contains('Original'));
  final iLeft = header.indexWhere((h) => h.contains('Remaining'));
  if (iTotal < 0 || iLeft < 0) return null;
  final overall = od == null ? null : double.tryParse(od[1]!);
  final levels = <List<double>>[]; // value, odds, total, left
  for (final row in _rows(table)) {
    final c = _cells(row);
    if (c.length <= iLeft || !RegExp(r'^\$[\d,]+$').hasMatch(c[0])) continue;
    levels.add([
      parseMoney(c[0]),
      iOdds >= 0 ? parseMoney(c[iOdds]) : 0,
      parseMoney(c[iTotal]),
      parseMoney(c[iLeft]),
    ]);
  }
  if (levels.isEmpty) return null;
  final printed = levels.fold<double>(0, (a, l) => a + l[2]);
  final fallbackTickets = overall == null ? 0.0 : overall * printed;
  return ScratchGame(
    number: int.parse(no[1]!),
    name: name == null ? 'Game ${no[1]}' : _text(name[1]!),
    price: int.parse(price[1]!),
    priceEstimated: false,
    overallOdds: overall,
    link: link,
    tiers: [
      for (final l in levels)
        if (l[2] > 0)
          PrizeTier(l[0], l[1] > 0 ? l[1] : fallbackTickets / l[2], l[2].round(), l[3].round()),
    ],
  );
}

Future<StateResult> collectMS(Getter get) async {
  final links = parseMsLinks(await get('$_msBase/gamestatus/active/'));
  final games = await _pooled(links, 6, (u) async {
    try {
      return parseMsGame(await get(u), u);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), null);
}

// ----------------------------------------------------------------- Georgia

const _gaPage = 'https://www.galottery.com/en-us/games/scratchers/scratchers-top-prizes-claimed.html';

/// The page embeds one JSON object per game:
/// {"gameId":"1876","gameName":"...","ticketPrice":"$10","topPrize":"$1,500,000","claimed":"2","total":"3",...}
StateResult parseGa(String html) {
  final games = <ScratchGame>[];
  for (final m in RegExp(r'\{"gameId"[^{}]*\}').allMatches(html)) {
    try {
      final j = jsonDecode(m[0]!) as Map<String, dynamic>;
      final id = int.parse('${j['gameId']}'.trim());
      final total = int.parse('${j['total']}'.trim());
      final claimed = int.parse('${j['claimed']}'.trim());
      final price = parseMoney('${j['ticketPrice']}').round();
      final top = parseMoney('${j['topPrize']}');
      if (total <= 0 || price <= 0 || top <= 0) continue;
      games.add(ScratchGame(
        number: id,
        name: decodeHtml('${j['gameName']}'),
        price: price,
        priceEstimated: false,
        topOnly: true,
        link: 'https://www.galottery.com/en-us/games/scratchers/$id.html',
        tiers: [PrizeTier(top, 0, total, (total - claimed).clamp(0, total).toInt())],
      ));
    } catch (_) {}
  }
  final date = _monthDayYear(
      RegExp(r'Data as of\s+[A-Za-z]+,\s+([A-Za-z]+)\s+(\d{1,2}),\s+(\d{4})').firstMatch(html));
  // The page can list a game twice; keep the first.
  final seen = <int>{};
  return StateResult(games.where((g) => seen.add(g.number)).toList(), date);
}

Future<StateResult> collectGA(Getter get) async => parseGa(await get(_gaPage));

// ---------------------------------------------------------------- Virginia

const _vaBase = 'https://www.valottery.com';

/// The game list, as the site's own search page asks for it (all games at once).
List<({int id, String name, int price})> parseVaList(String json) {
  final j = jsonDecode(json) as Map<String, dynamic>;
  final out = <({int id, String name, int price})>[];
  for (final g in j['data'] as List) {
    final m = g as Map<String, dynamic>;
    final id = (m['GameID'] as num?)?.toInt();
    final price = parseMoney('${m['TicketPrice'] ?? ''}').round();
    if (id == null || price <= 0) continue; // free promotional games have no price
    out.add((id: id, name: decodeHtml('${m['Title'] ?? 'Game $id'}'), price: price));
  }
  return out;
}

/// A game page: "Prize Amount | Winning Tickets At Start | Winning Tickets
/// Unclaimed" rows, plus "Odds of Winning Top Prize: 1 in 734,400".
ScratchGame? parseVaGame(String html, int id, String name, int price) {
  final t = _text(html);
  double? odds(String label) {
    final m = RegExp('$label:\\s*1 in ([\\d,.]+)').firstMatch(t);
    return m == null ? null : parseMoney(m[1]!);
  }

  final levels = <List<num>>[]; // value, at start, unclaimed
  for (final row in _rows(html)) {
    final c = _cells(row);
    if (c.length < 3 || !c[0].startsWith(r'$')) continue;
    // "$1,000,000*" marks an annuity prize; keep the number.
    final value = double.tryParse(c[0].replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
    final total = parseMoney(c[1]).round();
    final left = parseMoney(c[2]).round();
    if (value > 0 && total > 0) levels.add([value, total, left]);
  }
  if (levels.isEmpty) return null;
  levels.sort((a, b) => b[0].compareTo(a[0]));
  final topOdds = odds('Odds of Winning Top Prize');
  final overall = odds('Odds of Winning Overall');
  final printed = levels.fold<num>(0, (a, l) => a + l[1]);
  // Top-prize odds x top prizes is exact; the overall odds are rounded.
  final tickets = topOdds != null
      ? topOdds * levels.first[1]
      : (overall == null ? 0.0 : overall * printed);
  if (tickets <= 0) return null;
  return ScratchGame(
    number: id,
    name: name,
    price: price,
    priceEstimated: false,
    overallOdds: overall,
    link: '$_vaBase/scratchers/$id',
    tiers: [
      for (final l in levels)
        PrizeTier(l[0].toDouble(), tickets / l[1], l[1].toInt(), l[2].toInt().clamp(0, l[1].toInt()).toInt()),
    ],
  );
}

Future<StateResult> collectVA(Getter get, Poster post) async {
  final list = parseVaList(await post('$_vaBase/api/v1/scratchers',
      'page=0&totalPages=1&pageSize=500&filters%5Bcategories%5D%5B%5D=all'));
  final games = await _pooled(list, 6, (g) async {
    try {
      return parseVaGame(await get('$_vaBase/scratchers/${g.id}'), g.id, g.name, g.price);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), null);
}

// ----------------------------------------------------------------- Florida

/// Converts tool/florida.mjs output:
/// {"games":[{"id":"1633","name":"...","price":5,"overall":3.95,
///            "rows":[["$1,000,000","1-in-3547020","1 of 4"], ...]}]}
StateResult parseFl(String rawJson) {
  final j = jsonDecode(rawJson) as Map<String, dynamic>;
  final games = <ScratchGame>[];
  for (final g in j['games'] as List) {
    final m = g as Map<String, dynamic>;
    final tiers = <PrizeTier>[];
    for (final r in m['rows'] as List) {
      final c = (r as List).map((e) => '$e').toList();
      if (c.length < 3 || !c[0].trim().startsWith(r'$')) continue;
      final odds = RegExp(r'1\s*-\s*in\s*-\s*([\d,.]+)', caseSensitive: false).firstMatch(c[1]);
      final of = RegExp(r'([\d,]+)\s+of\s+([\d,]+)').firstMatch(c[2]);
      if (odds == null || of == null) continue;
      tiers.add(PrizeTier(parseMoney(c[0]), parseMoney(odds[1]!), parseMoney(of[2]!).round(),
          parseMoney(of[1]!).round()));
    }
    final id = int.tryParse('${m['id']}');
    final price = (m['price'] as num?)?.round() ?? 0;
    if (id == null || tiers.isEmpty || price <= 0) continue;
    games.add(ScratchGame(
      number: id,
      name: decodeHtml('${m['name']}'),
      price: price,
      priceEstimated: false,
      overallOdds: (m['overall'] as num?)?.toDouble(),
      link: 'https://floridalottery.com/games/scratch-offs/view?id=$id',
      tiers: tiers,
    ));
  }
  return StateResult(games, null);
}


// ---------------------------------------------------------------- New York

const _nyGames = 'https://nylottery.ny.gov/drupal-api/api/v2/scratch_off_data?_format=json';
const _nyPrizes = r'https://data.ny.gov/resource/nzqa-7unk.json?$limit=50000';

/// NY prize text to dollars. Annuities count at roughly their cash value, not
/// face value: 12.5 years of payments for "$50,000/YR/20YRS" ($625K), and 15
/// years for "/WEEK/LIFE". A free "Take 5FP" play is worth its $1 price.
/// Unknown text gives 0 (level ignored).
double nyPrizeValue(String text) {
  final t = text.toUpperCase().replaceAll(' ', '');
  final n = RegExp(r'\$([\d,]+(?:\.\d+)?)(K)?').firstMatch(t);
  if (t.contains('TAKE5FP') || t.contains('FREEPLAY')) return 1;
  if (n == null) return 0;
  var v = parseMoney(n[1]!) * (n[2] == null ? 1 : 1000);
  if (t.contains('/WEEK')) {
    v *= 52 * 15;
  } else if (t.contains('/YR')) {
    v *= 12.5;
  } else if (RegExp(r'[A-Z]').hasMatch(t.replaceAll('K', ''))) {
    return 0; // some other prize described in words
  }
  return v;
}

StateResult parseNy(String gamesJson, String prizesJson) {
  final levels = <String, List<Map<String, dynamic>>>{};
  for (final r in jsonDecode(prizesJson) as List) {
    final m = r as Map<String, dynamic>;
    (levels['${m['game_number']}'.trim()] ??= []).add(m);
  }
  final games = <ScratchGame>[];
  for (final g in (jsonDecode(gamesJson) as Map<String, dynamic>)['rows'] as List) {
    final m = g as Map<String, dynamic>;
    final number = int.tryParse('${m['game_number']}'.trim());
    final price = parseMoney('${m['ticket_price'] ?? ''}').round();
    final odds = RegExp(r'1\s*in\s*([\d,.]+)').firstMatch('${m['overall_odds'] ?? ''}');
    final rows = levels['${m['game_number']}'.trim()];
    if (number == null || price <= 0 || odds == null || rows == null) continue;
    int n(Object? v) => int.tryParse('$v'.trim()) ?? 0;
    final printed = rows.fold<int>(0, (a, r) => a + n(r['total']));
    final tickets = parseMoney(odds[1]!) * printed;
    if (tickets <= 0) continue;
    final tiers = <PrizeTier>[
      for (final r in rows)
        if (nyPrizeValue('${r['prize_amount']}') > 0 && n(r['total']) > 0)
          PrizeTier(nyPrizeValue('${r['prize_amount']}'), tickets / n(r['total']), n(r['total']),
              n(r['unpaid']).clamp(0, n(r['total'])).toInt()),
    ];
    if (tiers.isEmpty) continue;
    games.add(ScratchGame(
      number: number,
      name: decodeHtml('${m['title']}'.trim()),
      price: price,
      priceEstimated: false,
      overallOdds: parseMoney(odds[1]!),
      link: 'https://nylottery.ny.gov/scratch-off-game?game=$number',
      tiers: tiers,
    ));
  }
  return StateResult(games, null);
}

Future<StateResult> collectNY(Getter get) async => parseNy(await get(_nyGames), await get(_nyPrizes));

// -------------------------------------------------------------- California

const _caBase = 'https://www.calottery.com';

StateResult parseCa(String json) {
  final j = jsonDecode(json) as Map<String, dynamic>;
  final games = <ScratchGame>[];
  for (final g in j['games'] as List) {
    final m = g as Map<String, dynamic>;
    if ('${m['state']}' != 'Active') continue;
    final price = (m['price'] as num?)?.round() ?? 0;
    final number = (m['gameNumber'] as num?)?.toInt();
    if (price <= 0 || number == null) continue;
    final tiers = <PrizeTier>[];
    for (final t in (m['prizeTiers'] as List? ?? const [])) {
      final p = t as Map<String, dynamic>;
      final value = (p['value'] as num?)?.toDouble() ?? 0;
      final odds = (p['odds'] as num?)?.toDouble() ?? 0;
      final total = (p['totalNumberOfPrizes'] as num?)?.toInt() ?? 0;
      final cashed = (p['numberOfPrizesCashed'] as num?)?.toInt() ?? 0;
      if (value <= 0 || odds <= 0 || total <= 0) continue;
      tiers.add(PrizeTier(value, odds, total, (total - cashed).clamp(0, total).toInt()));
    }
    if (tiers.isEmpty) continue;
    games.add(ScratchGame(
      number: number,
      name: decodeHtml('${m['name']}').replaceAll('®', '').trim(),
      price: price,
      priceEstimated: false,
      overallOdds: double.tryParse('${m['winningOddsText']}'),
      link: m['productPage'] == null ? null : '$_caBase${m['productPage']}',
      tiers: tiers,
    ));
  }
  // "lastUpdateDateTime": "/Date(1798367516000-0800)/"
  final ms = RegExp(r'Date\((\d+)').firstMatch('${j['lastUpdateDateTime']}');
  return StateResult(
      games, ms == null ? null : DateTime.fromMillisecondsSinceEpoch(int.parse(ms[1]!)));
}

Future<StateResult> collectCA(Getter get) async => parseCa(await get('$_caBase/api/games/scratchers'));

// ---------------------------------------------------------------- Oklahoma

const _okBase = 'https://oklottery.com';

/// The scratchers page carries every game (also ended ones) as escaped JSON.
List<({int number, String slug, String name, int price})> parseOkList(String html, DateTime now) {
  final s = html.replaceAll(r'\"', '"');
  final out = <({int number, String slug, String name, int price})>[];
  final seen = <int>{};
  for (final seg in s.split('"gameId":').skip(1)) {
    String? f(String key, [String value = r'"((?:[^"\\]|\\.)*)"']) =>
        RegExp('"$key":$value').firstMatch(seg)?.group(1);
    final number = int.tryParse(f('gameNumber') ?? '');
    final slug = f('slug');
    final price = int.tryParse(f('ticketPrice', r'(\d+)') ?? '') ?? 0;
    final end = f('endDate', r'(null|"[^"]*")') ?? 'null';
    if (number == null || slug == null || price <= 0 || !seen.add(number)) continue;
    if (end != 'null') {
      final d = DateTime.tryParse(end.replaceAll('"', ''));
      if (d != null && d.isBefore(now)) continue; // sales ended
    }
    out.add((number: number, slug: slug, name: decodeHtml(f('title') ?? 'Game $number'), price: price));
  }
  return out;
}

/// A game page: "Prize | Remaining Prizes | Total Prizes" table, a
/// "Prize | Approx. Odds 1 in:" table, "TOTAL TICKETS IN GAME 876,420" and
/// "OVERALL ODDS 1 in 2.89".
///
/// The ticket count comes from the odds table (odds x prizes, median over the
/// levels) because it always matches the prize table; the published "total
/// tickets" is sometimes a different print run (14K Gold: 2x).
ScratchGame? parseOkGame(String html, int number, String name, int price, String link) {
  final t = _text(html).replaceAll(RegExp(r'\s+'), ' ');
  final published = parseMoney(RegExp(r'TOTAL TICKETS IN GAME\s*([\d,]+)').firstMatch(t)?[1] ?? '0');
  final overall = RegExp(r'OVERALL ODDS\s*1 in ([\d.,]+)').firstMatch(t);
  final counts = <double, List<int>>{}; // value -> [left, total]
  final odds = <double, double>{};
  for (final row in _rows(html)) {
    final c = _cells(row);
    if (c.isEmpty || !c[0].startsWith(r'$')) continue;
    final value = parseMoney(c[0]);
    if (value <= 0) continue;
    if (c.length == 3) {
      final total = parseMoney(c[2]).round();
      if (total > 0) counts.putIfAbsent(value, () => [parseMoney(c[1]).round(), total]);
    } else if (c.length == 2) {
      final o = parseMoney(c[1]);
      if (o > 0) odds.putIfAbsent(value, () => o);
    }
  }
  if (counts.isEmpty) return null;
  final estimates = [
    for (final e in counts.entries)
      if (odds[e.key] != null) odds[e.key]! * e.value[1],
  ]..sort();
  final tickets = estimates.isNotEmpty ? estimates[estimates.length ~/ 2] : published;
  if (tickets <= 0) return null;
  return ScratchGame(
    number: number,
    name: name,
    price: price,
    priceEstimated: false,
    overallOdds: overall == null ? null : parseMoney(overall[1]!),
    link: link,
    tiers: [
      for (final e in counts.entries)
        PrizeTier(e.key, tickets / e.value[1], e.value[1], e.value[0].clamp(0, e.value[1]).toInt()),
    ],
  );
}

Future<StateResult> collectOK(Getter get) async {
  final list = parseOkList(await get('$_okBase/games/scratchers'), DateTime.now());
  final games = await _pooled(list, 6, (g) async {
    final link = '$_okBase/games/scratchers/${g.slug}';
    try {
      return parseOkGame(await get(link), g.number, g.name, g.price, link);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), null);
}

// ------------------------------------------------------------ Pennsylvania

const _paBase = 'https://www.palottery.pa.gov';

/// One page of the game list (the site serves at most 50 per page).
({int total, List<({int number, String slug, String name, int price, double? odds})> games})
    parsePaList(String json) {
  final j = jsonDecode(json) as Map<String, dynamic>;
  final out = <({int number, String slug, String name, int price, double? odds})>[];
  for (final g in j['items'] as List) {
    final m = g as Map<String, dynamic>;
    final number = int.tryParse('${m['gameNumber']}');
    final price = parseMoney('${m['ticketPrice'] ?? ''}').round();
    if (number == null || price <= 0 || m['isSalesEnded'] == true || m['isiLottery'] == true) continue;
    final odds = RegExp(r'1\s*:\s*([\d.,]+)').firstMatch('${m['odds'] ?? ''}');
    out.add((
      number: number,
      slug: '${m['slug']}',
      name: decodeHtml('${m['gameName']}').trim(),
      price: price,
      odds: odds == null ? null : parseMoney(odds[1]!),
    ));
  }
  return (total: (j['totalItems'] as num?)?.toInt() ?? out.length, games: out);
}

/// The game's own data: prizes left for its top levels, and the address of
/// its official rules (amended rules first, when there are any).
({Map<double, int> left, String? rules}) parsePaGame(String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  final left = <double, int>{};
  for (final p in (m['prizes'] as List? ?? const [])) {
    final q = p as Map<String, dynamic>;
    final v = parseMoney('${q['desc']}');
    if (v > 0) left[v] = (left[v] ?? 0) + parseMoney('${q['remaining']}').round();
  }
  final rules = '${m['amendedRulesUrl'] ?? ''}'.isNotEmpty ? m['amendedRulesUrl'] : m['rulesUrl'];
  return (left: left, rules: rules == null ? null : '$rules');
}

/// The rules' prize table ("Win: | Approximate Odds Are 1 In: | Approximate
/// No. Of Winners Per 3,600,000 Tickets:"), added up per prize amount.
({Map<double, int> printed, int lifePrizes, double tickets}) parsePaRules(String html) {
  final printed = <double, int>{};
  var lifePrizes = 0; // "$500/WEEK/ LIFE" style prizes (no dollar amount)
  for (final row in _rows(html)) {
    final c = _cells(row);
    if (c.length < 3) continue;
    final win = c[c.length - 3], count = c[c.length - 1];
    if (!RegExp(r'^[\d,]+$').hasMatch(count)) continue;
    if (RegExp(r'LIFE', caseSensitive: false).hasMatch(win)) {
      lifePrizes += parseMoney(count).round();
      continue;
    }
    if (!RegExp(r'^\$[\d,]+(\.\d\d)?$').hasMatch(win)) continue;
    final v = parseMoney(win);
    printed[v] = (printed[v] ?? 0) + parseMoney(count).round();
  }
  final t = _text(html).replaceAll(RegExp(r'\s+'), ' ');
  final tickets = parseMoney(RegExp(r'Per ([\d,]+) Tickets', caseSensitive: false).firstMatch(t)?[1] ?? '0');
  return (printed: printed, lifePrizes: lifePrizes, tickets: tickets);
}

/// Pennsylvania reports prizes left only for each game's top six levels.
/// Printed counts come from the game's official rules in the PA Bulletin.
/// Tickets sold are estimated from those levels (the ones with 1,000+ prizes
/// when there are any), and the lower levels are assumed to have been
/// claimed at that same rate.
ScratchGame? paGame(({int number, String slug, String name, int price, double? odds}) g,
    Map<double, int> left, Map<double, int> printedRows, int lifePrizes, double tickets) {
  if (printedRows.isEmpty || tickets <= 0 || left.isEmpty) return null;
  final printed = {...printedRows};
  // "For life" prizes: the site lists them at the lottery's stated value
  // (e.g. $14,500,000 for $1,000,000 a year for life), the rules only by name.
  if (lifePrizes > 0) {
    final missing = [for (final v in left.keys) if (!printed.containsKey(v)) v]..sort();
    if (missing.isNotEmpty) printed[missing.last] = lifePrizes;
  }
  // The rules give counts "per X tickets"; a game printed in a bigger run has
  // more of each prize. More prizes left than printed shows the multiple.
  var k = 1;
  for (final e in left.entries) {
    final p = printed[e.key];
    if (p != null && p > 0) k = k < (e.value / p).ceil() ? (e.value / p).ceil() : k;
  }
  final known = [for (final v in left.keys) if ((printed[v] ?? 0) > 0) v];
  if (known.isEmpty) return null;
  var ref = known.where((v) => printed[v]! * k >= 1000).toList();
  if (ref.isEmpty) ref = known;
  final refTotal = ref.fold<int>(0, (a, v) => a + printed[v]! * k);
  final refLeft = ref.fold<int>(0, (a, v) => a + left[v]!);
  final unsold = (refLeft / refTotal).clamp(0.0, 1.0);
  final all = tickets * k;
  return ScratchGame(
    number: g.number,
    name: g.name,
    price: g.price,
    priceEstimated: false,
    overallOdds: g.odds,
    link: '$_paBase/scratch-off/${g.slug}',
    tiers: [
      for (final e in printed.entries)
        PrizeTier(e.key, all / (e.value * k), e.value * k,
            (left[e.key] ?? (e.value * k * unsold).round()).clamp(0, e.value * k).toInt()),
    ],
  );
}

Future<StateResult> collectPA(Getter get) async {
  final list = <({int number, String slug, String name, int price, double? odds})>[];
  for (var page = 1; page <= 10; page++) {
    final r = parsePaList(await get('$_paBase/api/v1/scratch-offs/games?page=$page&pageSize=50'));
    list.addAll(r.games);
    if (page * 50 >= r.total) break;
  }
  final games = await _pooled(list, 4, (g) async {
    try {
      final info = parsePaGame(await get('$_paBase/api/v1/scratch-offs/games/${g.number}'));
      if (info.rules == null) return null;
      final rules = parsePaRules(await get(info.rules!));
      return paGame(g, info.left, rules.printed, rules.lifePrizes, rules.tickets);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), null);
}

// -------------------------------------------------------------------- Ohio

/// Ohio prize to dollars. Annuities are listed by their yearly amount
/// ("$40K/YR FOR 25 YRS" = 40000); they count at roughly cash value, 62.5% of
/// the total payout, as for New York. Cash Explosion "entry tickets" have no
/// cash value and are left out (0).
double ohPrizeValue(double value, String description) {
  final d = description.toUpperCase();
  if (d.contains('ENTRY')) return 0;
  final years = RegExp(r'(\d+)\s*YRS').firstMatch(d);
  if (years == null) return value;
  return value * int.parse(years[1]!) * 0.625;
}

/// Converts tool/florida/ohio.mjs output: {"prizes":[{gameCode, gameName,
/// ticketPrice, prizeRemainingValues:[{prizeValue, totalPrizes, prizesLeft,
/// description}]}], "games":{"50":[{gameNumber, oddsOfWinning, closingDate,
/// nodeAliasPath}], ...}}
StateResult parseOh(String rawJson, DateTime now) {
  final j = jsonDecode(rawJson) as Map<String, dynamic>;
  final info = <String, Map<String, dynamic>>{};
  for (final list in (j['games'] as Map<String, dynamic>).values) {
    for (final g in list as List) {
      final m = g as Map<String, dynamic>;
      info['${m['gameNumber']}'.trim()] = m;
    }
  }
  final games = <ScratchGame>[];
  for (final g in j['prizes'] as List) {
    final m = g as Map<String, dynamic>;
    final code = '${m['gameCode']}'.trim();
    final number = int.tryParse(code);
    final i = info[code];
    final price = (m['ticketPrice'] as num?)?.round() ?? 0;
    if (number == null || i == null || price <= 0) continue;
    final closing = DateTime.tryParse('${i['closingDate'] ?? ''}');
    if (closing != null && closing.year > 2000 && closing.isBefore(now)) continue;
    // "1 in 4.10", "1 in 4.40.", "1:3.60", "3.95": the last number.
    final odds = RegExp(r'(\d+(?:\.\d+)?)\D*$').firstMatch('${i['oddsOfWinning'] ?? ''}');
    final overall = odds == null ? 0.0 : double.parse(odds[1]!);
    final levels = [
      for (final t in (m['prizeRemainingValues'] as List? ?? const []))
        (t as Map<String, dynamic>),
    ];
    final printed = levels.fold<int>(0, (a, t) => a + ((t['totalPrizes'] as num?)?.toInt() ?? 0));
    final tickets = overall * printed;
    if (tickets <= 0) continue;
    final tiers = <PrizeTier>[];
    for (final t in levels) {
      final value = ohPrizeValue((t['prizeValue'] as num?)?.toDouble() ?? 0, '${t['description']}');
      final total = (t['totalPrizes'] as num?)?.toInt() ?? 0;
      final left = (t['prizesLeft'] as num?)?.toInt() ?? 0;
      if (value <= 0 || total <= 0) continue;
      tiers.add(PrizeTier(value, tickets / total, total, left.clamp(0, total).toInt()));
    }
    if (tiers.isEmpty) continue;
    final path = '${i['nodeAliasPath'] ?? ''}'.toLowerCase();
    games.add(ScratchGame(
      number: number,
      name: decodeHtml('${m['gameName']}').trim(),
      price: price,
      priceEstimated: false,
      overallOdds: overall,
      link: path.isEmpty ? null : 'https://www.ohiolottery.com$path',
      tiers: tiers,
    ));
  }
  return StateResult(games, null);
}

// ---------------------------------------------------------------- Kentucky

const _kyBase = 'https://www.kylottery.com';

typedef KyListing = ({int number, String name, int price, double odds, String rules, Map<double, int> left});

/// The "All Games" page: one panel per game with its name ("$100,000 Jackpot -
/// 113"), "Value: $5", "Overall Odds: 1:3.67", a prizes-remaining table and a
/// link to the game's rules PDF.
List<KyListing> parseKyGames(String html) {
  final out = <KyListing>[];
  for (final block in html.split('<!-- Each game end -->')) {
    final title = RegExp(r'class="panel-title"[^>]*>([\s\S]*?)</h4>').allMatches(block).lastOrNull;
    final t = _text(block).replaceAll(RegExp(r'\s+'), ' ');
    final number = int.tryParse(RegExp(r'Game #:\s*(\d+)').firstMatch(t)?[1] ?? '');
    final price = int.tryParse(RegExp(r'Value:\s*\$(\d+)').firstMatch(t)?[1] ?? '') ?? 0;
    final odds = RegExp(r'Overall Odds:\s*1\s*:\s*([\d.]+)').firstMatch(t);
    final rules = RegExp(r'''href=['"]([^'"]*ScratchOffRules[^'"]*\.pdf)['"]''', caseSensitive: false)
        .firstMatch(block)?[1];
    if (number == null || price <= 0 || odds == null || rules == null) continue;
    final left = <double, int>{};
    for (final row in _rows(block)) {
      final c = _cells(row);
      if (c.length == 2 && c[0].startsWith(r'$')) left[parseMoney(c[0])] = parseMoney(c[1]).round();
    }
    if (left.isEmpty) continue;
    var name = title == null ? 'Game $number' : _text(title[1]!).replaceAll(RegExp(r'\s+'), ' ').trim();
    name = name.replaceFirst(RegExp('\\s*-\\s*$number\$'), '');
    out.add((
      number: number,
      name: name,
      price: price,
      odds: double.parse(odds[1]!),
      rules: rules.startsWith('http') ? rules : '$_kyBase$rules',
      left: left,
    ));
  }
  return out;
}

/// The "Prize Structure" table in a rules PDF (as text from pdftotext
/// -layout): "$500   10,752   267.86" lines. Annuity lines give their cash
/// value, either first ("$686,000  4  660,000.00" followed by "(or
/// $1,000/WK/20YRS)", or "$1,000,000 (lump sum) ...") or as "(or $862,000 if
/// cash option is chosen)" on the next line. Tickets = odds x winners (median
/// over the levels), which always matches the table.
({Map<double, int> printed, double tickets}) parseKyRules(String text) {
  final lines = text.split('\n');
  final printed = <double, int>{};
  final estimates = <double>[];
  final row = RegExp(r'^\s*\$([\d,]+(?:\.\d\d)?)(.*?)\s+([\d,]+)\s+([\d,]+\.\d+)\s*$');
  for (var i = 0; i < lines.length; i++) {
    final m = row.firstMatch(lines[i]);
    if (m == null) continue;
    var value = parseMoney(m[1]!);
    final words = m[2]!.trim();
    if (words.isNotEmpty && !RegExp(r'lump|cash', caseSensitive: false).hasMatch(words)) {
      final next = i + 1 < lines.length ? lines[i + 1] : '';
      final cash = RegExp(r'or \$([\d,]+)').firstMatch('${lines[i]} $next');
      if (cash == null) continue;
      value = parseMoney(cash[1]!);
    }
    final count = parseMoney(m[3]!).round();
    final odds = parseMoney(m[4]!);
    if (value <= 0 || count <= 0) continue;
    printed[value] = (printed[value] ?? 0) + count;
    estimates.add(odds * count);
  }
  estimates.sort();
  return (printed: printed, tickets: estimates.isEmpty ? 0.0 : estimates[estimates.length ~/ 2]);
}

ScratchGame? kyGame(KyListing g, Map<double, int> printed, double tickets) {
  if (printed.isEmpty || tickets <= 0) return null;
  // A reordered game has more of every prize than the rules' first order.
  var k = 1;
  for (final e in g.left.entries) {
    final p = printed[e.key];
    if (p != null && p > 0 && (e.value / p).ceil() > k) k = (e.value / p).ceil();
  }
  final all = tickets * k;
  return ScratchGame(
    number: g.number,
    name: g.name,
    price: g.price,
    priceEstimated: false,
    overallOdds: g.odds,
    link: '$_kyBase/apps/scratch_offs/available_games.html',
    tiers: [
      for (final e in printed.entries)
        if (g.left.containsKey(e.key))
          PrizeTier(e.key, all / (e.value * k), e.value * k, g.left[e.key]!.clamp(0, e.value * k).toInt()),
    ],
  );
}

/// [pdfText] downloads a PDF and returns its text (tool/fetch_data.dart uses
/// pdftotext). Games whose rules are scanned images are skipped.
Future<StateResult> collectKY(Getter get, Future<String> Function(String url) pdfText) async {
  final list = parseKyGames(await get('$_kyBase/apps/scratch_offs/available_games.html'));
  final games = await _pooled(list, 4, (g) async {
    try {
      final rules = parseKyRules(await pdfText(g.rules));
      return kyGame(g, rules.printed, rules.tickets);
    } catch (_) {
      return null;
    }
  });
  return StateResult(games.whereType<ScratchGame>().toList(), null);
}
