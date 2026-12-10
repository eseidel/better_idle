import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// A game mode's own modifiers, the modifiers it turns off, its doubling
/// switch and its skill unlock requirements (gamemode.js).
void main() {
  late Registries aod;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  GameMode mode(String id) => aod.gameModes.byId(MelvorId(id));
  GameMode ancientRelics() => mode('melvorAoD:AncientRelics');
  Item item(String id) => aod.items.byId(MelvorId(id));

  GlobalState wearing(GameMode gameMode, Map<EquipmentSlot, Item> gear) =>
      GlobalState.test(
        aod,
        gameMode: gameMode,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: gear,
        ),
      );

  num modifier(GlobalState state, String name) => state
      .createGlobalModifierProvider(conditionContext: ConditionContext.empty)
      .getModifier(name);

  test("a mode's player and enemy modifiers apply", () {
    // Gamemode.playerModifiers / enemyModifiers: the Hardcore Adventure
    // speed run mode's -80% attack interval for both sides.
    final fast = mode(
      'melvorF:Hardcore'
      'AdventureSpeed'
      'run',
    );
    final state = wearing(fast, const {});
    expect(modifier(state, 'attackInterval'), -80);
    expect(
      state.modifierTable.enemyModifiers
          .where((m) => m.name == 'attackInterval')
          .single
          .entries
          .single
          .value,
      -80,
    );
    expect(modifier(wearing(aod.gameModes.standard, const {}), 'masteryXP'), 0);
  });

  test('a disabled modifier counts for nothing from any source', () {
    // Gamemode.disabledModifiers sets Modifier.disabled, which
    // ModifierTable.addModifier skips.
    final hat = {EquipmentSlot.helmet: item('melvorD:Rangers_Hat')};
    expect(
      modifier(wearing(aod.gameModes.standard, hat), 'ammoPreservationChance'),
      5,
    );
    expect(
      ancientRelics().disabledModifiers,
      contains('ammoPreservationChance'),
    );
    expect(
      modifier(wearing(ancientRelics(), hat), 'ammoPreservationChance'),
      0,
    );
  });

  test('namespaced disabled modifiers are read by name', () {
    expect(
      ancientRelics().disabledModifiers,
      contains('mapChargePreservationChance'),
    );
  });

  test('Ancient Relics turns off Thieving sleight of hand', () {
    expect(ancientRelics().disableItemDoubling, isTrue);
    expect(aod.gameModes.standard.disableItemDoubling, isFalse);
  });

  test('Fishing and Cooking unlock with Impending Darkness', () {
    // Gamemode.skillUnlockRequirements; Skill.autoUnlock.
    final fresh = GlobalState.test(aod, gameMode: ancientRelics());
    expect(fresh.isSkillUnlocked(Skill.fishing), isFalse);
    expect(fresh.isSkillUnlocked(Skill.cooking), isFalse);
    expect(fresh.isSkillUnlocked(Skill.woodcutting), isTrue);
    final done = GlobalState.test(
      aod,
      gameMode: ancientRelics(),
      dungeonCompletions: {const MelvorId('melvorF:Impending_Darkness'): 1},
    );
    expect(done.isSkillUnlocked(Skill.fishing), isTrue);
    expect(done.isSkillUnlocked(Skill.cooking), isTrue);
  });
}
