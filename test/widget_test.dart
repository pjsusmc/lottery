import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc_lottery_picker/codex.dart';
import 'package:nc_lottery_picker/games.dart';
import 'package:nc_lottery_picker/widgets/balls.dart';

void main() {
  testWidgets('BallRow shows numbers, bonus ball and LO/LE/HO/HE tags', (tester) async {
    final codex = CodexAnalysis.compute(powerball, const []);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BallRow(
          game: powerball,
          whites: const [7, 12, 41, 56, 63],
          bonus: 23,
          groupOf: codex.groupOf,
        ),
      ),
    ));
    for (final n in ['7', '12', '41', '56', '63', '23']) {
      expect(find.text(n), findsOneWidget);
    }
    // 7 = low odd, 12 = low even, 41 & 63 = high odd, 56 = high even
    expect(find.text('LO'), findsOneWidget);
    expect(find.text('LE'), findsOneWidget);
    expect(find.text('HO'), findsNWidgets(2));
    expect(find.text('HE'), findsOneWidget);
  });
}
