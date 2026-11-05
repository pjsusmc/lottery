import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'draw.dart';
import 'games.dart';
import 'generator.dart';

class GameData {
  final List<Draw> draws; // newest first, full history from the file
  final DateTime fetchedAt;
  final bool fromCache;
  final String? warning;

  const GameData(this.draws, this.fetchedAt, {this.fromCache = false, this.warning});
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

  Future<String> _download(GameConfig g) async {
    final res = await http.get(Uri.parse(g.url), headers: {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
      'Accept': 'text/csv,application/vnd.ms-excel,*/*',
    }).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode} from ${g.url}');
    }
    // The file is UTF-8; decode explicitly in case the header is unusual.
    return utf8.decode(res.bodyBytes, allowMalformed: true);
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
