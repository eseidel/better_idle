import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Into the Abyss's Township skill tree: points from abyssal Township
/// levels (`Skill.onAbyssalLevelUp`), and nodes that raise abyssal wave
/// rewards (`abyssalWaveAPGain`, `abyssalWaveASCGain`) and abyssal XP.
void main() {
  late Registries abyss;
  late SkillTree tree;
  const plains = MelvorId('melvorItA:Abyssal_Plains');
  const gateway = MelvorId('melvorItA:Abyssal_Gateway');
  const armourWeaponry = MelvorId('melvorItA:ArmourWeaponry');

  SkillTreeNode node(String id) => tree.node(MelvorId('melvorItA:$id'))!;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    tree = abyss.skillTrees.forSkill(Skill.town).single;
  });

  /// A town with the gateway built at [abyssalLevel], able to win a wave.
  GlobalState town({int abyssalLevel = 10}) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.town: SkillState(
        xp: 0,
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(abyssalLevel),
      ),
    },
    township: TownshipState(
      registry: abyss.township,
      resources: {armourWeaponry: 1000000},
      biomes: {
        plains: BiomeState(buildings: {gateway: const BuildingState(count: 1)}),
      },
    ),
  );

  test('Township has an Abyssal tree of 19 nodes', () {
    expect(tree.id, const MelvorId('melvorItA:Abyssal'));
    expect(tree.nodes, hasLength(19));
    expect(node('NodeAB1').parents, hasLength(2));
  });

  test('points come from abyssal Township levels', () {
    expect(town(abyssalLevel: 1).skillTreePoints(tree), 0);
    expect(town().skillTreePoints(tree), 9);
  });

  test('wave nodes raise the AP and ASC a wave pays', () {
    final base = town();
    expect(base.abyssalWaveAbyssalPieces, 0);
    // township.js getAPGainFromAbyssalWave / getASCGainFromAbyssalWave:
    // applyModifier(abyssalWaveSize, abyssalWave{AP,ASC}Gain, 3), i.e.
    // floor(size * percent / 100), then the currency's gain modifiers.
    // C1: abyssalWaveAPGain +10. D1: abyssalWaveASCGain +4.
    final unlocked = base
        .unlockSkillTreeNode(tree, node('NodeC1'))
        .unlockSkillTreeNode(tree, node('NodeD1'));
    // A level 10 wave is 100,000 Armour & Weaponry.
    expect(unlocked.abyssalWaveAbyssalPieces, 10000);
    expect(unlocked.abyssalWaveAbyssalSlayerCoins, 4000);
    final fought = unlocked.fightAbyssalWave(random: Random(0));
    expect(fought.currency(Currency.abyssalPieces), 10000);
  });

  test('abyssalWaveAPGain from several nodes stacks', () {
    // C1 + C2: abyssalWaveAPGain +20, so 20% of a 100,000 wave.
    final both = town()
        .unlockSkillTreeNode(tree, node('NodeC1'))
        .unlockSkillTreeNode(tree, node('NodeC2'));
    expect(both.abyssalWaveAbyssalPieces, 20000);
    expect(both.abyssalWaveAbyssalSlayerCoins, 0);
  });

  test("A1 raises a wave's abyssal XP by 5%", () {
    final base = town();
    final unlocked = base.unlockSkillTreeNode(tree, node('NodeA1'));
    expect(unlocked.abyssalWaveXp, closeTo(base.abyssalWaveXp * 1.05, 1e-6));
  });
}
