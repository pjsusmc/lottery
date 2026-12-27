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
    .map((m) => _text(m[1]!))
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
