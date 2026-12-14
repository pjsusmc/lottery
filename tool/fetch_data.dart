// Collects lottery data for the web version of the app.
//
//   dart run tool/fetch_data.dart <output folder> [previous data URL]
//
// The GitHub job (.github/workflows/web.yml) runs this once or more a day and
// publishes the files next to the web app. Browsers can't read nclottery.com
// directly, but they can read these copies from the same site as the app.
//
// If a download fails, the copy from the last successful run (at the
// "previous data URL") is kept, so one bad day doesn't empty the app.
//
// Output:
//   powerball.csv, megamillions.csv, millionaireforlife.csv  – NC draw results, unchanged
//   scratch_nc.json  – NC scratch-offs, same format as the app's cache
//   status.json      – when it ran and which files are fresh or kept from before
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nc_lottery_picker/scratchers.dart';

const _userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/124.0 Safari/537.36';

const _drawFiles = {
  'powerball.csv': 'https://nclottery.com/powerball-download',
  'megamillions.csv': 'https://nclottery.com/mega-millions-download',
  'millionaireforlife.csv': 'https://nclottery.com/Millionaire-For-Life-download',
};

Future<String> _get(String url) async {
  Object? last;
  for (var attempt = 1; attempt <= 3; attempt++) {
    try {
      final res = await http.get(Uri.parse(url), headers: {
        'User-Agent': _userAgent,
        'Accept': 'text/csv,text/html,application/json,*/*',
      }).timeout(const Duration(seconds: 60));
      if (res.statusCode == 200) return utf8.decode(res.bodyBytes, allowMalformed: true);
      last = 'HTTP ${res.statusCode}';
    } catch (e) {
      last = e;
    }
    await Future<void>.delayed(Duration(seconds: 5 * attempt));
  }
  throw Exception('$url failed: $last');
}

Future<String> _ncScratchJson() async {
  final prizes = await _get('https://nclottery.com/scratch-off-prizes-remaining');
  final list = await _get('https://nclottery.com/scratch-off');
  final games = parseScratchGames(prizes, parsePrices(list));
  if (games.length < 10) throw Exception('only ${games.length} scratch-off games found');
  return const JsonEncoder.withIndent(' ').convert({
    'state': 'NC',
    'generated': DateTime.now().toUtc().toIso8601String(),
    'claimsThrough': parseClaimsThrough(prizes)?.toIso8601String(),
    'games': games.map((g) => g.toJson()).toList(),
  });
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/fetch_data.dart <output folder> [previous data URL]');
    exit(64);
  }
  final out = Directory(args[0])..createSync(recursive: true);
  final previous = args.length > 1 ? args[1].replaceAll(RegExp(r'/+$'), '') : null;
  final status = <String, String>{};

  Future<void> produce(String name, Future<String> Function() make,
      bool Function(String) looksRight) async {
    try {
      final body = await make();
      if (!looksRight(body)) throw Exception('unexpected content');
      File('${out.path}/$name').writeAsStringSync(body);
      status[name] = 'fresh';
      stdout.writeln('fresh     $name (${body.length} bytes)');
    } catch (e) {
      stdout.writeln('FAILED    $name: $e');
      if (previous == null) {
        status[name] = 'missing';
        return;
      }
      try {
        final old = await _get('$previous/$name');
        if (!looksRight(old)) throw Exception('previous copy unusable');
        File('${out.path}/$name').writeAsStringSync(old);
        status[name] = 'previous';
        stdout.writeln('previous  $name (kept last good copy)');
      } catch (e2) {
        status[name] = 'missing';
        stdout.writeln('MISSING   $name: $e2');
      }
    }
  }

  for (final entry in _drawFiles.entries) {
    await produce(entry.key, () => _get(entry.value), (b) => b.contains('"Date"'));
  }
  await produce('scratch_nc.json', _ncScratchJson, (b) => b.contains('"games"'));

  File('${out.path}/status.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
    'generated': DateTime.now().toUtc().toIso8601String(),
    'files': status,
  }));

  final missing = status.entries.where((e) => e.value == 'missing').map((e) => e.key);
  if (missing.isNotEmpty) {
    stderr.writeln('No data at all for: ${missing.join(', ')}');
    exit(1);
  }
}
