import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../codex.dart';
import '../draw.dart';
import '../games.dart';
import '../generator.dart';
import '../repository.dart';
import '../stats.dart';
import '../widgets/balls.dart';
import 'home_screen.dart' show formatMoney;

class GameScreen extends StatefulWidget {
  final GameConfig game;
  const GameScreen({super.key, required this.game});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameConfig get g => widget.game;
  final _gen = PickGenerator();

  GameData? _data;
  Object? _error;
  bool _loading = true;

  Lookback _lookback = Lookback.matrix;
  bool _includeDoubleDraw = false;
  Weighting _weighting = Weighting.random;
  bool _patternFilter = true;
  int _count = 5;

  List<Ticket> _tickets = [];
  List<Ticket> _saved = [];

  List<Draw> _window = [];
  GameStats? _stats;
  CodexAnalysis? _codex;
  CodexTier _codexTier = CodexTier.best;
  bool _codexDue = false;
  int _matrixDraws = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (force) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await LotteryRepository.instance.load(g, force: force);
      final saved = await LotteryRepository.instance.savedPicks(g);
      if (!mounted) return;
      setState(() {
        _data = data;
        _saved = saved;
        _loading = false;
        _recompute();
      });
      if (data.warning != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(data.warning!)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _recompute() {
    final data = _data;
    if (data == null) return;
    _window = windowDraws(data.draws, g, _lookback, includeDoubleDraw: _includeDoubleDraw);
    _matrixDraws = windowDraws(data.draws, g, Lookback.matrix,
            includeDoubleDraw: _includeDoubleDraw)
        .length;
    _stats = GameStats.compute(_window, g);
    _codex = CodexAnalysis.compute(g, _window);
  }

  void _generate() {
    final s = _stats;
    if (s == null) return;
    setState(() {
      _tickets = _gen.generate(
        game: g,
        stats: s,
        weighting: _weighting,
        patternFilter: _patternFilter,
        count: _count,
        codex: _codex,
        codexMaxTier: _codexTier,
        codexDue: _codexDue,
      );
    });
  }

  Future<void> _save(Ticket t) async {
    if (_saved.any((s) => s.key == t.key)) return;
    setState(() => _saved = [Ticket(t.whites, t.bonus), ..._saved]);
    await LotteryRepository.instance.setSavedPicks(g, _saved);
  }

  Future<void> _deleteSaved(Ticket t) async {
    setState(() => _saved = _saved.where((s) => s.key != t.key).toList());
    await LotteryRepository.instance.setSavedPicks(g, _saved);
  }

  void _copy(List<Ticket> tickets) {
    final text = '${g.name}\n${tickets.map((t) => t.toString()).join('\n')}';
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: g.color,
          foregroundColor: Colors.white,
          title: Text(g.name),
          actions: [
            IconButton(
              tooltip: 'Refresh results',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : () => _load(force: true),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.casino), text: 'Pick'),
              Tab(icon: Icon(Icons.bar_chart), text: 'Patterns'),
              Tab(icon: Icon(Icons.grid_view), text: 'Codex'),
              Tab(icon: Icon(Icons.history), text: 'Draws'),
            ],
          ),
        ),
        body: _body(),
      ),
    );
  }

  Widget _body() {
    if (_loading && _data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Could not load results.\n$_error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _load(force: true), child: const Text('Try again')),
          ]),
        ),
      );
    }
    return TabBarView(children: [_pickTab(), _patternsTab(), _codexTab(), _drawsTab()]);
  }

  // ------------------------------------------------------------------ Pick

  Widget _pickTab() {
    final s = _stats!;
    final latest = _data!.draws.firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _lookbackCard(),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('How to pick', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final w in Weighting.values)
                      ChoiceChip(
                        label: Text(w.label),
                        selected: _weighting == w,
                        onSelected: (_) => setState(() => _weighting = w),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(_weighting.help, style: Theme.of(context).textTheme.bodySmall),
                if (_weighting == Weighting.codex && _codex != null)
                  DropdownButton<CodexTier>(
                    isExpanded: true,
                    value: _codexTier,
                    items: [
                      DropdownMenuItem(
                        value: CodexTier.best,
                        child: Text('Best templates only '
                            '(${(100 * _codex!.coverage(CodexTier.best)).round()}% of all tickets)'),
                      ),
                      DropdownMenuItem(
                        value: CodexTier.good,
                        child: Text('Best + Good templates '
                            '(${(100 * _codex!.coverage(CodexTier.good)).round()}%)'),
                      ),
                    ],
                    onChanged: (v) => setState(() => _codexTier = v!),
                  ),
                if (_weighting == Weighting.codex)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Favor due patterns'),
                    subtitle: const Text(
                        'Patterns that have gone longer than usual without hitting '
                        'get picked more often. For fun only: a pattern\'s odds are '
                        'the same every draw.'),
                    value: _codexDue,
                    onChanged: (v) => setState(() => _codexDue = v),
                  ),
                if (_weighting != Weighting.codex)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Match typical draw patterns'),
                  subtitle: Text(
                    'Keep odd/even and low/high splits and the sum '
                    '(${s.sumP10}–${s.sumP90}) in the range most past draws fall in, '
                    'and skip combinations already drawn.',
                  ),
                  value: _patternFilter,
                  onChanged: (v) => setState(() => _patternFilter = v),
                ),
                Row(
                  children: [
                    const Text('Tickets'),
                    Expanded(
                      child: Slider(
                        value: _count.toDouble(),
                        min: 1,
                        max: 10,
                        divisions: 9,
                        label: '$_count',
                        onChanged: (v) => setState(() => _count = v.round()),
                      ),
                    ),
                    Text('$_count'),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: s.n == 0 ? null : _generate,
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('Generate numbers'),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_tickets.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text('Your numbers',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(_tickets),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy'),
                    ),
                  ]),
                  for (final t in _tickets)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BallRow(game: g, whites: t.whites, bonus: t.bonus, groupOf: _codex?.groupOf),
                              _templateLine(t.whites),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Save',
                          icon: Icon(_saved.any((x) => x.key == t.key)
                              ? Icons.bookmark
                              : Icons.bookmark_border),
                          onPressed: () => _save(t),
                        ),
                      ]),
                    ),
                ],
              ),
            ),
          ),
        if (_saved.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text('Saved picks',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    TextButton.icon(
                      onPressed: () => _copy(_saved),
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy'),
                    ),
                  ]),
                  if (latest != null)
                    Text(
                      'Outlined balls match the latest draw '
                      '(${latest.date.month}/${latest.date.day}/${latest.date.year}).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  for (final t in _saved) _savedRow(t, latest),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'Lottery draws are independent and random. Hot, due and pattern-based '
          'picks are for fun — they do not improve your odds. The one practical '
          'benefit of the pattern filter is avoiding very common human picks '
          '(like all low numbers from birthdays), which can mean fewer people '
          'sharing a prize if you win.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _savedRow(Ticket t, Draw? latest) {
    final mw = latest == null ? <int>{} : t.whites.toSet().intersection(latest.whites.toSet());
    final mb = latest != null && latest.bonus == t.bonus;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BallRow(game: g, whites: t.whites, bonus: t.bonus, matchWhites: mw, matchBonus: mb, size: 32, groupOf: _codex?.groupOf),
              _templateLine(t.whites),
              if (latest != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${mw.length} of ${g.whiteCount}${mb ? ' + ${g.bonusName}' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Remove',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => _deleteSaved(t),
        ),
      ]),
    );
  }

  /// "Template 1-2-1-1 · Best · 1 in 31 draws" under a ticket.
  Widget _templateLine(List<int> whites, {bool showLastHit = true}) {
    final c = _codex;
    if (c == null) return const SizedBox.shrink();
    final t = c.templateOf(whites);
    final counts = c.countsOf(whites);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < 4; i++) GroupTag(i, suffix: '${counts[i]}', fontSize: 11),
          const SizedBox(width: 4),
          _tierDot(t.tier),
          Text(
            '${t.label} · ${t.tier.label} · 1 in ${t.oneIn.round()} draws'
            '${!showLastHit ? '' : t.gap == null ? ' · not hit in window' : t.gap == 0 ? ' · hit last draw' : ' · last hit ${t.gap} draws ago'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  static Color _tierColor(CodexTier t) => switch (t) {
        CodexTier.best => const Color(0xFF2E7D32),
        CodexTier.good => const Color(0xFF7CB342),
        CodexTier.occasional => const Color(0xFFF9A825),
        CodexTier.rare => const Color(0xFFC62828),
      };

  Widget _tierDot(CodexTier t) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: _tierColor(t), shape: BoxShape.circle),
      );

  // ----------------------------------------------------------------- Codex

  Widget _codexTab() {
    final c = _codex!;
    final textTheme = Theme.of(context).textTheme;
    String pct(double v) => '${(100 * v).toStringAsFixed(1)}%';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lottery Codex templates', style: textTheme.titleMedium),
                const SizedBox(height: 6),
                Text(
                  'The ${g.whiteMax} main numbers are split into 4 groups. A template is '
                  'how many of the ${g.whiteCount} drawn numbers land in each group, '
                  'written ${codexGroupShort.join('-')}. There are ${c.templates.length} '
                  'templates. Their odds come from exact math, not from past draws. '
                  'Past draws below only check how well reality matches the math.',
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      GroupTag(i, fontSize: 11),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('${codexGroupNames[i]}: ${c.groups[i].length} numbers '
                            '(${c.groups[i].first}, ${c.groups[i][1]} … ${c.groups[i].last})',
                            style: textTheme.bodySmall),
                      ),
                    ]),
                  ),
                const SizedBox(height: 8),
                Text(
                  'Best templates cover ${pct(c.coverage(CodexTier.best))} of all possible '
                  'tickets; in the ${c.n} NC draws you selected they hit '
                  '${pct(c.actualCoverage(CodexTier.best))}. Best + Good: '
                  '${pct(c.coverage(CodexTier.good))} expected, '
                  '${pct(c.actualCoverage(CodexTier.good))} actual.',
                ),
                const SizedBox(height: 6),
                Text(
                  'A Best ticket is exactly as likely to win as any other single '
                  'ticket. Playing Best templates just avoids spending tickets on '
                  'shapes that rarely come up. Not affiliated with Lottery Codex.',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(children: [
                    Expanded(flex: 3, child: Text(codexGroupShort.join('-'), style: textTheme.labelMedium)),
                    Expanded(flex: 3, child: Text('Odds', style: textTheme.labelMedium)),
                    Expanded(flex: 2, child: Text('Expected', textAlign: TextAlign.right, style: textTheme.labelMedium)),
                    Expanded(flex: 2, child: Text('Actual', textAlign: TextAlign.right, style: textTheme.labelMedium)),
                    Expanded(flex: 2, child: Text('Last', textAlign: TextAlign.right, style: textTheme.labelMedium)),
                  ]),
                ),
                const Divider(height: 1),
                for (final t in c.templates)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    child: Row(children: [
                      Expanded(
                        flex: 3,
                        child: Row(children: [
                          _tierDot(t.tier),
                          const SizedBox(width: 6),
                          Text(t.label, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                        ]),
                      ),
                      Expanded(flex: 3, child: Text('1 in ${t.oneIn < 10000 ? t.oneIn.round() : '${(t.oneIn / 1000).round()}k'}')),
                      Expanded(
                        flex: 2,
                        child: Text(t.expectedIn(c.n).toStringAsFixed(1), textAlign: TextAlign.right),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('${t.actual}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          t.gap == null ? '—' : '${t.gap}',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            // Bold when gone longer than its usual wait.
                            fontWeight: t.overdue(c.n) > 1 ? FontWeight.w700 : FontWeight.w400,
                            color: t.overdue(c.n) > 1 ? Theme.of(context).colorScheme.error : null,
                          ),
                        ),
                      ),
                    ]),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(spacing: 12, runSpacing: 4, children: [
                    for (final tier in CodexTier.values)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        _tierDot(tier),
                        const SizedBox(width: 4),
                        Text(tier.label, style: textTheme.bodySmall),
                      ]),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _lookbackCard() {
    final first = _window.isEmpty ? null : _window.last.date;
    final last = _window.isEmpty ? null : _window.first.date;
    String fmt(DateTime d) => '${d.month}/${d.day}/${d.year}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('History to use', style: Theme.of(context).textTheme.titleMedium),
            DropdownButton<Lookback>(
              isExpanded: true,
              value: _lookback,
              items: [
                for (final l in Lookback.values)
                  DropdownMenuItem(value: l, child: Text(l.label)),
              ],
              onChanged: (v) => setState(() {
                _lookback = v!;
                _recompute();
              }),
            ),
            if (g.hasDoubleDraw)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include Double Play draws'),
                subtitle: const Text('NC lists them as "DoubleDraw" — a separate drawing'),
                value: _includeDoubleDraw,
                onChanged: (v) => setState(() {
                  _includeDoubleDraw = v;
                  _recompute();
                }),
              ),
            Text(
              first == null
                  ? 'No draws in this window.'
                  : '${_window.length} draws · ${fmt(first)} – ${fmt(last!)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 6),
            Text(lookbackAdvice(g, _matrixDraws),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- Patterns

  Widget _patternsTab() {
    final s = _stats!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (s.n == 0) return const Center(child: Text('No draws in this window.'));

    String verdict(double p) => p > 0.05
        ? 'Consistent with pure chance (p = ${p.toStringAsFixed(2)}).'
        : 'Uneven at p = ${p.toStringAsFixed(3)} — with this many tests, a '
            'fluke now and then is expected.';

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Is there a real pattern?', style: textTheme.titleMedium),
                const SizedBox(height: 6),
                Text('Main numbers: ${verdict(s.whiteChiP)}'),
                Text('${g.bonusName}: ${verdict(s.bonusChiP)}'),
                const SizedBox(height: 4),
                Text(
                  'Chi-square test of whether every number came up about equally '
                  'often in the ${s.n} draws you selected.',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        _numberListCard('Hot — drawn most', s.hotWhites().take(10),
            (n) => '${s.whiteCounts[n]}×'),
        _numberListCard('Cold — drawn least', s.coldWhites().take(10),
            (n) => '${s.whiteCounts[n]}×'),
        _numberListCard('Overdue — longest since drawn', s.overdueWhites().take(10),
            (n) => s.whiteGap[n] == null ? 'not in window' : '${s.whiteGap[n]} ago'),
        _heatCard('Main number frequency', s.whiteCounts, scheme.primary),
        _heatCard('${g.bonusName} frequency', s.bonusCounts, g.bonusColor),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Draw shape', style: textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('Odd numbers per draw', style: textTheme.labelLarge),
                _histogram(s.oddHist, s.n),
                const SizedBox(height: 8),
                Text('Low numbers (1–${s.lowMax}) per draw', style: textTheme.labelLarge),
                _histogram(s.lowHist, s.n),
                const SizedBox(height: 8),
                Text('80% of draws had main numbers adding up to '
                    '${s.sumP10}–${s.sumP90}.'),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _numberListCard(String title, Iterable<int> nums, String Function(int) sub) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final n in nums)
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Ball(n, size: 34),
                    Text(sub(n), style: Theme.of(context).textTheme.labelSmall),
                  ]),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _heatCard(String title, List<int> counts, Color color) {
    final vals = counts.sublist(1);
    final maxC = vals.fold(1, (a, b) => b > a ? b : a);
    final minC = vals.fold(maxC, (a, b) => b < a ? b : a);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            Text('Darker = drawn more often. Range $minC–$maxC times.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 1; i < counts.length; i++)
                  Tooltip(
                    message: '$i: ${counts[i]} times',
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(
                            alpha: maxC == minC
                                ? 0.5
                                : 0.12 + 0.88 * (counts[i] - minC) / (maxC - minC)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('$i', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          Text('${counts[i]}', style: const TextStyle(fontSize: 10)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _histogram(List<int> hist, int n) {
    return Column(
      children: [
        for (var k = 0; k < hist.length; k++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: 20, child: Text('$k')),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: n == 0 ? 0 : hist[k] / n,
                    minHeight: 12,
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(
                  n == 0 ? '' : '${(100 * hist[k] / n).round()}%',
                  textAlign: TextAlign.right,
                ),
              ),
            ]),
          ),
      ],
    );
  }

  // ----------------------------------------------------------------- Draws

  Widget _drawsTab() {
    final data = _data!;
    final ago = DateTime.now().difference(data.fetchedAt);
    final draws = _window;
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: draws.length + 1,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${draws.length} draws in window · updated '
                '${ago.inMinutes < 1 ? 'just now' : ago.inHours < 1 ? '${ago.inMinutes} min ago' : '${ago.inHours} h ago'}'
                ' · pull down to refresh',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }
          final d = draws[i - 1];
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${d.date.month}/${d.date.day}/${d.date.year}'
              '${d.isDoubleDraw ? ' · Double Play' : ''}',
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BallRow(game: g, whites: d.whites, bonus: d.bonus, size: 30, groupOf: _codex?.groupOf),
                  _templateLine(d.whites, showLastHit: false),
                ],
              ),
            ),
            trailing: d.jackpot != null && d.jackpot! > 0
                ? Text(formatMoney(d.jackpot!), style: Theme.of(context).textTheme.labelSmall)
                : null,
          );
        },
      ),
    );
  }
}
