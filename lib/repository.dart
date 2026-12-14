import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'draw.dart';
import 'games.dart';
import 'generator.dart';
import 'scratchers.dart';

class GameData {
  final List<Draw> draws; // newest first, full history from the file
  final DateTime fetchedAt;
  final bool fromCache;
  final String? warning;

  const GameData(this.draws, this.fetchedAt, {this.fromCache = false, this.warning});
}

class ScratchData {
  final List<ScratchGame> games;
  final DateTime fetchedAt;
  final DateTime? claimsThrough; // NC's own data date
  final bool fromCache;
  final String? warning;

  const ScratchData(this.games, this.fetchedAt,
      {this.claimsThrough, this.fromCache = false, this.warning});
}

/// Downloads NC Lottery results, caches them on the phone, and stores the
/// user's saved picks.
class LotteryRepository {
  LotteryRepository._();
  static final instance = LotteryRepository._();

  static const _maxAge = Duration(hours: 3);
  final _memory = <String, GameData>{};

  Future<GameData> load(GameConfig g, {bool force = false}) async {
    final mem = _memory[g.id];
    if (!force && mem != null && DateTime.now().difference(mem.fetchedAt) < _maxAge) {
      return mem;
    }

    final prefs = await SharedPreferences.getInstance();
    final cachedCsv = prefs.getString('csv_${g.id}');
    final cachedAt = DateTime.tryParse(prefs.getString('csv_at_${g.id}') ?? '');

    if (!force &&
        cachedCsv != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _maxAge) {
      return _memory[g.id] = GameData(parseDraws(cachedCsv, g), cachedAt, fromCache: true);
    }

    try {
      final csv = await _download(g);
      final draws = parseDraws(csv, g);
      if (draws.isEmpty) throw const FormatException('No draws found in the file.');
      final now = DateTime.now();
      await prefs.setString('csv_${g.id}', csv);
      await prefs.setString('csv_at_${g.id}', now.toIso8601String());
      return _memory[g.id] = GameData(draws, now);
    } catch (e) {
      if (cachedCsv != null && cachedAt != null) {
        return _memory[g.id] = GameData(parseDraws(cachedCsv, g), cachedAt,
            fromCache: true, warning: 'Could not reach nclottery.com — showing saved results. ($e)');
      }
      rethrow;
    }
  }

  // The web version can't read nclottery.com directly (browsers block
  // cross-site reads), so it reads copies that a daily GitHub job saves next
  // to the web app, in its data/ folder. See tool/fetch_data.dart.
  Future<String> _download(GameConfig g) => _get(kIsWeb ? _webData('${g.id}.csv') : g.url);

  /// URL of a data file next to the web app. The changing "t" value makes
  /// sure the browser asks for a fresh copy at least every 5 minutes.
  static String _webData(String name) => Uri.base
      .resolve('data/$name')
      .replace(queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch ~/ 300000}'})
      .toString();

  Future<String> _get(String url) async {
    final res = await http
        .get(
          Uri.parse(url),
          headers: kIsWeb
              ? null // browsers set their own headers
              : {
                  'User-Agent':
                      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
                  'Accept': 'text/csv,text/html,application/vnd.ms-excel,*/*',
                },
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode} from $url');
    }
    // The file is UTF-8; decode explicitly in case the header is unusual.
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  // ---- Scratch-offs ----

  static const _prizesUrl = 'https://nclottery.com/scratch-off-prizes-remaining';
  static const _listUrl = 'https://nclottery.com/scratch-off';
  ScratchData? _scratchMemory;

  Future<ScratchData> loadScratchers({bool force = false}) async {
    final mem = _scratchMemory;
    if (!force && mem != null && DateTime.now().difference(mem.fetchedAt) < _maxAge) {
      return mem;
    }
    final prefs = await SharedPreferences.getInstance();
    final cachedJson = prefs.getString('scratch_json');
    final cachedAt = DateTime.tryParse(prefs.getString('scratch_at') ?? '');
    final cachedThrough = DateTime.tryParse(prefs.getString('scratch_through') ?? '');

    List<ScratchGame>? fromCache() {
      if (cachedJson == null) return null;
      try {
        return (jsonDecode(cachedJson) as List)
            .map((e) => ScratchGame.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        return null;
      }
    }

    final cached = fromCache();
    if (!force &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _maxAge) {
      return _scratchMemory =
          ScratchData(cached, cachedAt, claimsThrough: cachedThrough, fromCache: true);
    }

    try {
      final (games, through) = kIsWeb ? await _scratchFromWebData() : await _scratchFromSite();
      if (games.isEmpty) {
        throw const FormatException('No scratch-off games found on the page.');
      }
      final now = DateTime.now();
      await prefs.setString(
          'scratch_json', jsonEncode(games.map((g) => g.toJson()).toList()));
      await prefs.setString('scratch_at', now.toIso8601String());
      if (through != null) {
        await prefs.setString('scratch_through', through.toIso8601String());
      }
      return _scratchMemory = ScratchData(games, now, claimsThrough: through);
    } catch (e) {
      if (cached != null && cachedAt != null) {
        return _scratchMemory = ScratchData(cached, cachedAt,
            claimsThrough: cachedThrough,
            fromCache: true,
            warning: 'Could not reach nclottery.com — showing saved data. ($e)');
      }
      rethrow;
    }
  }

  Future<(List<ScratchGame>, DateTime?)> _scratchFromSite() async {
    final results = await Future.wait([_get(_prizesUrl), _get(_listUrl)]);
    return (
      parseScratchGames(results[0], parsePrices(results[1])),
      parseClaimsThrough(results[0]),
    );
  }

  /// Web version: the daily job's summary file (same format as the cache).
  Future<(List<ScratchGame>, DateTime?)> _scratchFromWebData() async {
    final j = jsonDecode(await _get(_webData('scratch_nc.json'))) as Map<String, dynamic>;
    return (
      (j['games'] as List).map((e) => ScratchGame.fromJson(e as Map<String, dynamic>)).toList(),
      DateTime.tryParse(j['claimsThrough'] as String? ?? ''),
    );
  }

  // ---- Saved picks ----

  Future<List<Ticket>> savedPicks(GameConfig g) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('picks_${g.id}');
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Ticket.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> setSavedPicks(GameConfig g, List<Ticket> picks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'picks_${g.id}', jsonEncode(picks.map((t) => t.toJson()).toList()));
  }
}
