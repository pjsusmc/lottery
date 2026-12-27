import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../location.dart';
import '../repository.dart';
import '../scratchers.dart';
import '../states.dart';

enum ScratchSort {
  returnNow('Best return now'),
  improved('Most improved since launch'),
  topPrizes('Top prizes vs. tickets left'),
  price('Price');

  final String label;
  const ScratchSort(this.label);
}

/// The Scratch-offs tab: ranks a state's active scratch-off games by how much
/// prize money is left per dollar of tickets left.
class ScratchersView extends StatefulWidget {
  const ScratchersView({super.key});

  @override
  State<ScratchersView> createState() => _ScratchersViewState();
}

class _ScratchersViewState extends State<ScratchersView> with WidgetsBindingObserver {
  ScratchState _state = scratchStates.first;
  ScratchData? _data;
  Object? _error;
  bool _loading = true;

  int? _price; // null = all prices
  bool _hideNoTop = true;
  ScratchSort _sort = ScratchSort.returnNow;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Start on North Carolina, then switch to the state you're in if
    // location is allowed and that state is supported.
    _load();
    _useLocation(quiet: true);
  }

  bool _locating = false;

  /// Switches to the state the device is in. [quiet] skips the "location
  /// unavailable" message (used on startup).
  Future<void> _useLocation({bool quiet = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    ({String code, String name})? here;
    try {
      here = await StateLocator.instance.currentState();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    void say(String m) => messenger.showSnackBar(SnackBar(content: Text(m)));
    if (here == null) {
      if (!quiet) {
        say('Couldn\'t get your location (it may be off or not allowed). Pick a state from the list.');
      }
      return;
    }
    final code = here.code;
    final supported = scratchStates.where((s) => s.code == code).firstOrNull;
    if (supported == null) {
      say('You\'re in ${here.name}, which isn\'t available yet. Showing ${_state.name}.');
    } else if (supported != _state) {
      _pickState(supported);
      say('Showing ${supported.name}, where you are now.');
    } else if (!quiet) {
      say('You\'re in ${here.name}.');
    }
  }

  void _pickState(ScratchState st) {
    if (st == _state) return;
    setState(() {
      _state = st;
      _data = null;
      _error = null;
      _loading = true;
      _price = null;
    });
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back to the app: reload if the saved data is over 3 hours old.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading) _load();
  }

  Future<void> _load({bool force = false}) async {
    if (force) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final st = _state;
    try {
      final d = await LotteryRepository.instance.loadScratchers(st, force: force);
      // Ignore a late answer for a state the user has already left.
      if (!mounted || st != _state) return;
      setState(() {
        _data = d;
        _loading = false;
      });
      if (d.warning != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(d.warning!)));
      } else if (force) {
        final t = d.claimsThrough;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(t == null
                ? 'Scratch-off data refreshed'
                : 'Refreshed · ${st.code} data through ${t.month}/${t.day}/${t.year}')));
      }
    } catch (e) {
      if (!mounted || st != _state) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  List<ScratchGame> _visible() {
    final games = _data!.games
        .where((g) => _price == null || g.price == _price)
        .where((g) => !_hideNoTop || g.hasTopPrize)
        .toList();
    int cmp(double a, double b) => b.compareTo(a);
    // Top-prize-only states can't rank by return.
    final sort = !_state.fullData && (_sort == ScratchSort.returnNow || _sort == ScratchSort.improved)
        ? ScratchSort.topPrizes
        : _sort;
    switch (sort) {
      case ScratchSort.returnNow:
        games.sort((a, b) => cmp(a.currentReturn, b.currentReturn));
      case ScratchSort.improved:
        games.sort((a, b) => cmp(a.improvement, b.improvement));
      case ScratchSort.topPrizes:
        games.sort((a, b) => cmp(a.topPrizeIndex, b.topPrizeIndex));
      case ScratchSort.price:
        games.sort((a, b) {
          final c = a.price.compareTo(b.price);
          return c != 0 ? c : cmp(a.currentReturn, b.currentReturn);
        });
    }
    return games;
  }

  /// Alphabetical by state name.
  static final _pickerStates = [...scratchStates]..sort((a, b) => a.name.compareTo(b.name));

  Widget _statePicker() => Row(
        children: [
          _locating
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : IconButton(
                  tooltip: 'Use my location',
                  icon: const Icon(Icons.my_location),
                  onPressed: () => _useLocation(),
                ),
          const SizedBox(width: 4),
          Expanded(
            child: DropdownButton<ScratchState>(
              value: _state,
              isExpanded: true,
              menuMaxHeight: 420,
              items: [
                for (final st in _pickerStates)
                  DropdownMenuItem(
                    value: st,
                    child: Text(st.fullData ? st.name : '${st.name} (top prizes only)',
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (st) {
                if (st != null) _pickState(st);
              },
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _statePicker(),
          const SizedBox(height: 48),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else
            Column(children: [
              Text(
                  'Could not load ${_state.name} scratch-off data.\n'
                  '${_error is FormatException ? (_error as FormatException).message : _error}',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => _load(force: true), child: const Text('Try again')),
            ]),
        ],
      );
    }
    final data = _data!;
    final prices = data.games.map((g) => g.price).toSet().toList()..sort();
    final games = _visible();
    final textTheme = Theme.of(context).textTheme;
    final ago = DateTime.now().difference(data.fetchedAt);

    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _statePicker(),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_state.name} scratch-offs', style: textTheme.titleMedium),
                  const SizedBox(height: 6),
                  if (!_state.fullData)
                    Text(
                      '${_state.name} only publishes how many top prizes are left, not the '
                      'other prize levels, so returns can\'t be estimated. Games are ranked by '
                      'the share of their top prizes still unclaimed.',
                    )
                  else ...[
                  const Text(
                    'Each game has a fixed set of prizes. As tickets sell and prizes get '
                    'claimed, what is left changes. "Return now" estimates how many cents '
                    'of prizes are left for every \$1 of tickets still unsold. Higher is '
                    'better; every game is still below 100%, so you lose on average.',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Tickets sold is estimated from claimed mid-size prizes. Claims show '
                    'up a day or more late, and top prizes are counted at face value '
                    '(before taxes or a lump-sum cut).',
                    style: textTheme.bodySmall,
                  ),
                  ],
                  const Divider(height: 20),
                  Row(children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data.claimsThrough == null
                                ? '${_state.name} data date not published'
                                : '${_state.code} prize counts through '
                                    '${data.claimsThrough!.month}/${data.claimsThrough!.day}/${data.claimsThrough!.year}',
                            style: textTheme.labelLarge,
                          ),
                          Text(
                            '${data.games.length} active games · downloaded '
                            '${ago.inMinutes < 1 ? 'just now' : ago.inHours < 1 ? '${ago.inMinutes} min ago' : ago.inHours < 48 ? '${ago.inHours} h ago' : '${ago.inDays} days ago'}'
                            ' · source: ${_state.lottery}',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    _loading
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                                width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : IconButton.filledTonal(
                            tooltip: 'Refresh now',
                            icon: const Icon(Icons.refresh),
                            onPressed: () => _load(force: true),
                          ),
                  ]),
                ],
              ),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _price == null,
                onSelected: (_) => setState(() => _price = null),
              ),
              for (final p in prices)
                ChoiceChip(
                  label: Text('\$$p'),
                  selected: _price == p,
                  onSelected: (_) => setState(() => _price = p),
                ),
            ],
          ),
          Row(children: [
            const Text('Sort: '),
            Expanded(
              child: DropdownButton<ScratchSort>(
                isExpanded: true,
                value: _state.fullData || _sort == ScratchSort.price ? _sort : ScratchSort.topPrizes,
                items: [
                  for (final s in ScratchSort.values)
                    if (_state.fullData || s == ScratchSort.topPrizes || s == ScratchSort.price)
                      DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (v) => setState(() => _sort = v!),
              ),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Hide games with no top prize left'),
            value: _hideNoTop,
            onChanged: (v) => setState(() => _hideNoTop = v),
          ),
          if (games.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No games match these filters.')),
            ),
          for (var i = 0; i < games.length; i++) _gameCard(games[i], i + 1),
        ],
      ),
    );
  }

  Widget _gameCard(ScratchGame g, int rank) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final diff = g.improvement * 100;
    final trend = diff > 3
        ? const Color(0xFF2E7D32)
        : diff < -3
            ? scheme.error
            : scheme.onSurfaceVariant;
    return Card(
      child: InkWell(
        onTap: () => _showDetails(g),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: scheme.primaryContainer,
                  child: Text('\$${g.price}',
                      style: TextStyle(
                          color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$rank. ${g.name}',
                          style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                          g.topOnly
                              ? 'Game ${g.number}'
                              : 'Game ${g.number} · about ${(g.soldFraction * 100).round()}% sold',
                          style: textTheme.bodySmall),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: g.topOnly
                      ? [
                          Text('${(g.topTier.fractionLeft * 100).round()}%',
                              style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                          Text('top prizes left', style: textTheme.bodySmall),
                        ]
                      : [
                          Text('${(g.currentReturn * 100).round()}%',
                              style: textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800, color: trend)),
                          Text('was ${(g.originalReturn * 100).round()}%',
                              style: textTheme.bodySmall),
                        ],
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Icon(g.hasTopPrize ? Icons.emoji_events : Icons.block,
                    size: 18, color: g.hasTopPrize ? const Color(0xFFF9A825) : scheme.error),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Top prize ${_money(g.topTier.value)}: ${g.topLeft} of ${g.topTotal} left',
                    style: TextStyle(color: g.hasTopPrize ? null : scheme.error),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  void _showDetails(ScratchGame g) {
    final textTheme = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(g.name, style: textTheme.titleLarge),
            Text('Game ${g.number} · \$${g.price} ticket'
                '${g.priceEstimated ? ' (price estimated)' : ''}'),
            const SizedBox(height: 12),
            if (g.topOnly)
              Text('Only the top prize is published for this state, so returns and '
                  'tickets sold can\'t be estimated.',
                  style: textTheme.bodySmall)
            else ...[
              _stat('Return now (estimate)', '${(g.currentReturn * 100).toStringAsFixed(1)}%'),
              _stat('Return at launch', '${(g.originalReturn * 100).toStringAsFixed(1)}%'),
              _stat('Tickets sold (estimate)', '${(g.soldFraction * 100).round()}%'),
              _stat('Tickets printed (approx.)', _count(g.totalTickets)),
              _stat('Odds of any prize at launch',
                  '1 in ${g.originalAnyPrizeOdds.toStringAsFixed(2)}'),
            ],
            const SizedBox(height: 12),
            Text('Prizes', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(flex: 3, child: Text('Prize', style: textTheme.labelMedium)),
              Expanded(flex: 3, child: Text('Odds 1 in', textAlign: TextAlign.right, style: textTheme.labelMedium)),
              Expanded(flex: 3, child: Text('Left / total', textAlign: TextAlign.right, style: textTheme.labelMedium)),
              Expanded(flex: 2, child: Text('% left', textAlign: TextAlign.right, style: textTheme.labelMedium)),
            ]),
            const Divider(),
            for (final t in g.tiers)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(flex: 3, child: Text(_money(t.value))),
                  Expanded(
                      flex: 3,
                      child: Text(t.odds > 0 ? _count(t.odds) : '—', textAlign: TextAlign.right)),
                  Expanded(
                      flex: 3,
                      child: Text('${_count(t.remaining.toDouble())} / ${_count(t.total.toDouble())}',
                          textAlign: TextAlign.right)),
                  Expanded(
                      flex: 2,
                      child: Text('${(t.fractionLeft * 100).round()}%',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: t.remaining == 0 ? Theme.of(context).colorScheme.error : null))),
                ]),
              ),
            const SizedBox(height: 12),
            if (!g.topOnly)
            Text(
              'A tier with a higher "% left" than the tickets-left share '
              '(${((1 - g.soldFraction) * 100).round()}%) is richer than average right now.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy game page link'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: g.url));
                Navigator.of(context).pop();
                ScaffoldMessenger.of(this.context)
                    .showSnackBar(const SnackBar(content: Text('Link copied')));
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      );
}

String _count(double v) {
  final whole = v.round();
  if (v != whole && v < 1000) return v.toStringAsFixed(2);
  final s = whole.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String _money(double v) => '\$${_count(v)}';
