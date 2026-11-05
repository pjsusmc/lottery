import 'package:flutter/material.dart';

import '../codex.dart';
import '../games.dart';

/// Colors for the LO, LE, HO, HE groups (same palette as the app icon).
const codexGroupColors = [
  Color(0xFF26A69A), // LO teal
  Color(0xFFAB47BC), // LE purple
  Color(0xFFEF5350), // HO coral
  Color(0xFFFFCA28), // HE amber
];

Color _onColor(Color c) =>
    ThemeData.estimateBrightnessForColor(c) == Brightness.dark ? Colors.white : Colors.black87;

/// Small colored tag such as "LO" or "HO 2".
class GroupTag extends StatelessWidget {
  final int group;
  final String? suffix;
  final double fontSize;
  const GroupTag(this.group, {super.key, this.suffix, this.fontSize = 9});

  @override
  Widget build(BuildContext context) {
    final bg = codexGroupColors[group];
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fontSize * 0.5, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(
        suffix == null ? codexGroupShort[group] : '${codexGroupShort[group]} $suffix',
        style: TextStyle(
            color: _onColor(bg), fontSize: fontSize, fontWeight: FontWeight.w700, height: 1.2),
      ),
    );
  }
}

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

  /// When set, each main ball gets its LO/LE/HO/HE tag underneath.
  final int Function(int)? groupOf;

  const BallRow({
    super.key,
    required this.game,
    required this.whites,
    required this.bonus,
    this.matchWhites = const {},
    this.matchBonus = false,
    this.size = 36,
    this.groupOf,
  });

  @override
  Widget build(BuildContext context) {
    final grp = groupOf;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: grp == null ? WrapCrossAlignment.center : WrapCrossAlignment.start,
      children: [
        for (final w in whites)
          grp == null
              ? Ball(w, size: size, highlight: matchWhites.contains(w))
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Ball(w, size: size, highlight: matchWhites.contains(w)),
                  const SizedBox(height: 2),
                  GroupTag(grp(w)),
                ]),
        const SizedBox(width: 4),
        Ball(bonus, size: size, fill: game.bonusColor, highlight: matchBonus),
      ],
    );
  }
}
