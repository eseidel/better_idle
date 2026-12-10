import 'package:flutter_test/flutter_test.dart';

import '../helpers/ui_harness.dart';

/// The Fishing page shows each area's catch chances: what one roll picks
/// between the fish, junk and a special item (Fishing.getAreaChances).
void main() {
  testScreen('each area shows its catch chances', (t) async {
    await t.pumpRoute('/fishing', t.state());
    expect(find.text('Fish: 75% • Junk: 25%'), findsOneWidget);
    expect(find.text('Fish: 70% • Junk: 28% • Special: 2%'), findsOneWidget);
  });
}
