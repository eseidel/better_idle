import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor item.js: `cantEquipWith` goes both ways (each listed item gets this
// one added to its own list). Player.equipItem (player.js) refuses an item
// while a conflicting one is worn, unless the equip takes that one off.
void main() {
  setUpAll(loadTestRegistries);

  late Item superior;
  late Item normal;
  late Item augmented;

  setUp(() {
    superior = testItems.byId(
      const MelvorId('melvorF:Dragon_Enhancement_Superior'),
    );
    normal = testItems.byId(const MelvorId('melvorF:Dragon_Enhancement_1'));
    augmented = testItems.byId(
      const MelvorId('melvorF:Dragon_Enhancement_2_Augmented'),
    );
  });

  GlobalState wearing(Map<EquipmentSlot, Item> gear, List<Item> bank) =>
      GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          for (final item in bank) ItemStack(item, count: 1),
        ]),
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: gear,
        ),
      );

  test('parses cantEquipWith, which goes both ways', () {
    expect(superior.cantEquipWith, contains(normal.id));
    expect(normal.cantEquipWith, isEmpty);
    expect(superior.cantBeWornWith(normal), isTrue);
    expect(normal.cantBeWornWith(superior), isTrue);
    expect(normal.cantBeWornWith(augmented), isFalse);
  });

  test('a superior enhancement is refused beside a normal one', () {
    final state = wearing({EquipmentSlot.enhancement1: normal}, [superior]);
    expect(
      state.equipConflictError(superior, EquipmentSlot.enhancement2),
      'Cannot equip ${superior.name} with ${normal.name}',
    );
    expect(
      () => state.equipGear(superior, EquipmentSlot.enhancement2),
      throwsStateError,
    );
  });

  test('and a normal one beside the superior', () {
    final state = wearing({EquipmentSlot.enhancement1: superior}, [augmented]);
    expect(
      state.equipConflictError(augmented, EquipmentSlot.enhancement3),
      isNotNull,
    );
  });

  test('replacing the conflicting item in its slot is allowed', () {
    final state = wearing({EquipmentSlot.enhancement1: normal}, [superior]);
    expect(
      state.equipConflictError(superior, EquipmentSlot.enhancement1),
      isNull,
    );
    final equipped = state.equipGear(superior, EquipmentSlot.enhancement1);
    expect(equipped.equipment.gearInSlot(EquipmentSlot.enhancement1), superior);
    expect(equipped.inventory.countOfItem(normal), 1);
  });
}
