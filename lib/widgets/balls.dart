import 'package:flutter/material.dart';

import '../games.dart';

class Ball extends StatelessWidget {
  final int number;
  final Color? fill;
  final bool highlight;
  final double size;

  const Ball(this.number, {super.key, this.fill, this.highlight = false, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = fill ?? scheme.surfaceContainerHighest;
    final fg = fill == null
        ? scheme.onSurface
        : (ThemeData.estimateBrightnessForColor(bg) == Brightness.dark
            ? Colors.white
            : Colors.black87);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: highlight ? Border.all(color: scheme.primary, width: 3) : null,
      ),
      child: Text(
        '$number',
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

/// Five main balls plus the bonus ball. [matchWhites]/[matchBonus] outline hits.
class BallRow extends StatelessWidget {
  final GameConfig game;
  final List<int> whites;
  final int bonus;
  final Set<int> matchWhites;
  final bool matchBonus;
  final double size;

  const BallRow({
    super.key,
    required this.game,
    required this.whites,
    required this.bonus,
    this.matchWhites = const {},
    this.matchBonus = false,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final w in whites)
          Ball(w, size: size, highlight: matchWhites.contains(w)),
        const SizedBox(width: 4),
        Ball(bonus, size: size, fill: game.bonusColor, highlight: matchBonus),
      ],
    );
  }
}
