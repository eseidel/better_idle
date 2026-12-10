import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// bank2.js Bank.checkForClueChasers, run after Bank.moveItemInTab on the
// first tab: when the tab starts with Maple Logs, Redwood Logs, Raw
// Swordfish, Raw Crab, Herring and Burnt Cave Fish in that order and the
// bank holds no Clue Chasers Insignia, one is added.
void main() {
  setUpAll(loadTestRegistries);

  const clue = [
    'melvorD:Maple_Logs',
    'melvorD:Redwood_Logs',
    'melvorD:Raw_Swordfish',
    'melvorD:Raw_Crab',
    'melvorD:Herring',
    'melvorD:Burnt_Cave_Fish',
  ];
  Item item(String id) => testItems.byId(MelvorId(id));
  const insigniaId = MelvorId('melvorD:Clue_Chasers_Insignia');

  /// A bank holding [ids] in that order.
  GlobalState banking(List<String> ids) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [
      for (final id in ids) ItemStack(item(id), count: 1),
    ]),
  );

  int insignias(GlobalState state) => state.inventory.countById(insigniaId);

  test('arranging the clue first in the bank reveals the insignia', () {
    // Herring is out of place; dragging it onto Burnt Cave Fish fixes it.
    final state = banking([
      clue[0],
      clue[1],
      clue[2],
      clue[3],
      clue[5],
      clue[4],
    ]);
    expect(insignias(state), 0);
    final moved = state.moveBankItem(item(clue[4]), onto: item(clue[5]));
    expect(insignias(moved), 1);
  });

  test('a wrong order reveals nothing', () {
    final state = banking([...clue.reversed, 'melvorD:Normal_Logs']);
    final moved = state.moveBankItem(
      item('melvorD:Normal_Logs'),
      onto: item(clue[0]),
    );
    expect(insignias(moved), 0);
  });

  test('only one insignia while one is banked', () {
    final state = banking([...clue, 'melvorD:Normal_Logs', 'melvorD:Oak_Logs']);
    final first = state.moveBankItem(
      item('melvorD:Oak_Logs'),
      onto: item('melvorD:Normal_Logs'),
    );
    expect(insignias(first), 1);
    final again = first.moveBankItem(
      item('melvorD:Normal_Logs'),
      onto: item('melvorD:Oak_Logs'),
    );
    expect(insignias(again), 1);
  });
}
