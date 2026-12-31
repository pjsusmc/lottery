import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../games.dart';
import '../repository.dart';
import '../support.dart';
import '../widgets/balls.dart';
import 'game_screen.dart';
import 'scratchers_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _futures = <String, Future<GameData>>{};
  int _tab = 0;
  // The Scratch-offs tab is built the first time it's opened, so its
  // location request doesn't pop up when the app starts.
  bool _scratchOpened = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  void _loadAll({bool force = false}) {
    for (final g in allGames) {
      _futures[g.id] = LotteryRepository.instance.load(g, force: force);
    }
  }

  Future<void> _refresh() async {
    setState(() => _loadAll(force: true));
    await Future.wait(_futures.values.map((f) => f.catchError((_) => GameData(const [], DateTime.now()))));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_tab == 0 ? 'Lottery Picker' : 'Scratch-offs')),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() {
          _tab = i;
          if (i == 1) _scratchOpened = true;
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.casino_outlined), selectedIcon: Icon(Icons.casino), label: 'Draw games'),
          NavigationDestination(icon: Icon(Icons.confirmation_number_outlined), selectedIcon: Icon(Icons.confirmation_number), label: 'Scratch-offs'),
        ],
      ),
      body: Column(
        children: [
          if (kIsWeb && tipUrl.isNotEmpty) _tipBar(context),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                _drawGames(context),
                _scratchOpened ? const ScratchersView() : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Enjoying this? Buy me a coffee", at the top of both screens (web only).
  Widget _tipBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: InkWell(
        onTap: () => launchUrl(Uri.parse(tipUrl), webOnlyWindowName: '_blank'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.local_cafe_outlined, size: 18, color: scheme.onSecondaryContainer),
              const SizedBox(width: 6),
              Flexible(
                child: Text(tipLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.onSecondaryContainer, fontWeight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _drawGames(BuildContext context) {
    return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final g in allGames)
              _GameCard(
                game: g,
                future: _futures[g.id]!,
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => GameScreen(game: g)),
                  );
                  if (mounted) setState(_loadAll);
                },
              ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'Results come from nclottery.com. Always confirm numbers with the '
                'official NC Education Lottery results. Every draw is random: no '
                'pick method changes your odds of winning.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (kIsWeb) const Padding(padding: EdgeInsets.only(top: 12), child: VisitCount()),
          ],
        ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final GameConfig game;
  final Future<GameData> future;
  final VoidCallback onTap;

  const _GameCard({required this.game, required this.future, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: game.color,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(game.name,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  Text(game.schedule, style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<GameData>(
                future: future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snap.hasError) {
                    return Text('Could not load results: ${snap.error}',
                        style: TextStyle(color: Theme.of(context).colorScheme.error));
                  }
                  final data = snap.data!;
                  final latest = data.draws.where((d) => !d.isDoubleDraw).firstOrNull;
                  if (latest == null) return const Text('No draws found.');
                  final d = latest.date;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Latest draw · ${d.month}/${d.day}/${d.year}',
                          style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 8),
                      BallRow(game: game, whites: latest.whites, bonus: latest.bonus),
                      if (latest.jackpot != null && latest.jackpot! > 0) ...[
                        const SizedBox(height: 8),
                        Text('Jackpot: ${formatMoney(latest.jackpot!)}'),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String formatMoney(double v) {
  if (v >= 1e9) return '\$${(v / 1e9).toStringAsFixed(2)} billion';
  if (v >= 1e6) return '\$${(v / 1e6).toStringAsFixed(0)} million';
  return '\$${v.toStringAsFixed(0)}';
}
