import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the season and its happiness come from the data', (t) async {
    final township = t.registries.township;
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: township,
          worshipId: township.deities.first.id,
          seasonId: const MelvorId('melvorF:Winter'),
        ),
      ),
    );
    expect(find.textContaining('Winter ('), findsOneWidget);
    // Winter: -50 happiness and -50 education (melvorFull.json seasons).
    expect(find.textContaining('(-50)'), findsNWidgets(2));
  });
}
