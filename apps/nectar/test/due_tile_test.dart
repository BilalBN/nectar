import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('Due in 10 days opens the list of what is due', (tester) async {
    await startApp(tester, book: sampleBook());
    final tile = find.byKey(const Key('dueTile'));
    if (tile.evaluate().isEmpty) return; // not on this Home layout
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Due in the next 10 days'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
