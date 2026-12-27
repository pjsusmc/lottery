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
//   scratch_sc.json, scratch_ga.json, scratch_fl.json, scratch_ms.json,
//   scratch_tx.json, scratch_va.json, scratch_ny.json, scratch_ca.json, scratch_ok.json, scratch_pa.json,
//   scratch_oh.json, scratch_ky.json – other states (see tool/collectors.dart). Florida and Ohio
//                      need the output of tool/florida/florida.mjs and ohio.mjs,
//                      given in the FL_RAW and OH_RAW environment variables;
//                      without them the last published copy is kept.
//   status.json      – when it ran and which files are fresh or kept from before
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:nc_lottery_picker/scratchers.dart';
import 'package:nc_lottery_picker/states.dart';

import 'collectors.dart';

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

/// Downloads a PDF and returns its text, using pdftotext (poppler-utils; the
/// GitHub job installs it). Used for Kentucky's game rules.
Future<String> _pdfText(String url) async {
  Object? last;
  for (var attempt = 1; attempt <= 3; attempt++) {
    try {
      final res = await http.get(Uri.parse(url), headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 60));
      if (res.statusCode == 200) {
        final dir = await Directory.systemTemp.createTemp('pdf');
        try {
          final file = File('${dir.path}/rules.pdf')..writeAsBytesSync(res.bodyBytes);
          final out = await Process.run('pdftotext', ['-layout', file.path, '-']);
          if (out.exitCode != 0) throw Exception('pdftotext failed');
          return out.stdout as String;
        } finally {
          dir.deleteSync(recursive: true);
        }
      }
      last = 'HTTP ${res.statusCode}';
    } on ProcessException {
      rethrow; // pdftotext isn't installed: no point retrying
    } catch (e) {
      last = e;
    }
    await Future<void>.delayed(Duration(seconds: 5 * attempt));
  }
  throw Exception('$url failed: $last');
}

/// A form POST, for sites whose game list is only served that way (VA).
Future<String> _post(String url, String formBody) async {
  Object? last;
  for (var attempt = 1; attempt <= 3; attempt++) {
    try {
      final res = await http.post(Uri.parse(url), body: formBody, headers: {
        'User-Agent': _userAgent,
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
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

/// Drops games whose numbers don't add up (a parsing slip or a typo on the
/// state's site), then writes the state's file.
String _stateJson(String code, StateResult r) {
  final kept = <ScratchGame>[];
  for (final g in r.games) {
    final sane = g.tiers.isNotEmpty &&
        (g.topOnly ||
            (g.originalReturn.isFinite && g.originalReturn >= 0.4 && g.originalReturn <= 1.0));
    if (sane) {
      kept.add(g);
    } else {
      stdout.writeln('  dropped $code #${g.number} ${g.name} '
          '(launch return ${(g.originalReturn * 100).toStringAsFixed(0)}%)');
    }
  }
  if (kept.length < 5) throw Exception('only ${kept.length} usable games');
  return const JsonEncoder.withIndent(' ').convert({
    'state': code,
    'generated': DateTime.now().toUtc().toIso8601String(),
    'claimsThrough': r.dataDate?.toIso8601String(),
    'games': kept.map((g) => g.toJson()).toList(),
  });
}

Future<StateResult> _collect(String code) {
  switch (code) {
    case 'SC':
      return collectSC(_get);
    case 'GA':
      return collectGA(_get);
    case 'MS':
      return collectMS(_get);
    case 'VA':
      return collectVA(_get, _post);
    case 'TX':
      return collectTX(_get);
    case 'NY':
      return collectNY(_get);
    case 'CA':
      return collectCA(_get);
    case 'OK':
      return collectOK(_get);
    case 'PA':
      return collectPA(_get);
    case 'KY':
      return collectKY(_get, _pdfText);
    case 'OH':
      final ohRaw = Platform.environment['OH_RAW'];
      if (ohRaw == null || !File(ohRaw).existsSync()) {
        throw Exception('no Ohio data (run tool/florida/ohio.mjs and set OH_RAW)');
      }
      return Future.value(parseOh(File(ohRaw).readAsStringSync(), DateTime.now()));
    case 'FL':
      final raw = Platform.environment['FL_RAW'];
      if (raw == null || !File(raw).existsSync()) {
        throw Exception('no Florida data (run tool/florida/florida.mjs and set FL_RAW)');
      }
      return Future.value(parseFl(File(raw).readAsStringSync()));
  }
  throw Exception('no collector for $code');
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
  for (final st in scratchStates.where((s) => s.code != 'NC')) {
    await produce(st.dataFile, () async => _stateJson(st.code, await _collect(st.code)),
        (b) => b.contains('"games"'));
  }

  File('${out.path}/status.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
    'generated': DateTime.now().toUtc().toIso8601String(),
    'files': status,
  }));

  // Only the NC files are required. Another state with no data at all just
  // shows "not available yet" in the app; it must not stop the others from
  // being published.
  final missing = status.entries.where((e) => e.value == 'missing').map((e) => e.key).toList();
  if (missing.isNotEmpty) stdout.writeln('No data yet for: ${missing.join(', ')}');
  final required = [..._drawFiles.keys, 'scratch_nc.json'];
  if (missing.any(required.contains)) {
    stderr.writeln('Required NC data missing.');
    exit(1);
  }
}
