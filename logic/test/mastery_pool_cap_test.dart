import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Item capItem;
  late Item woodcuttingToken;
  late int baseCap;

  setUpAll(() async {
    await loadTestRegistries();
    capItem = testRegistries.items.all.firstWhere(
      (item) => item.modifiers.modifiers.any((m) => m.name == 'masteryPoolCap'),
    );
    woodcuttingToken = testItems.byName('Mastery Token (Woodcutting)');
    baseCap = maxMasteryPoolXpForSkill(testRegistries, Skill.woodcutting);
  });

  // Melvor (skill.js): masteryPoolCap raises the cap of every mastery pool by
  // a percentage of the base cap (500,000 per action):
  //   getMasteryPoolCap = floor(baseCap * (100 + masteryPoolCap) / 100)
  // and addMasteryPoolXP never fills the pool past that cap.

  GlobalState withCapItem(GlobalState state) => state.copyWith(
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {capItem.validSlots.first: capItem},
    ),
  );

  int capModifier() => capItem.modifiers.modifiers
      .firstWhere((m) => m.name == 'masteryPoolCap')
      .entries
      .single
      .value
      .toInt();

  test('cap is the base cap without the modifier', () {
    final state = GlobalState.empty(testRegistries);
    expect(state.masteryPoolCap(Skill.woodcutting), baseCap);
  });

  test('cap grows by the masteryPoolCap percentage', () {
    final state = withCapItem(GlobalState.empty(testRegistries));
    expect(
      state.masteryPoolCap(Skill.woodcutting),
      (baseCap * (100 + capModifier()) / 100).floor(),
    );
    expect(state.masteryPoolCap(Skill.woodcutting), greaterThan(baseCap));
  });

  test('pool XP is clamped to the base cap without the modifier', () {
    final state = GlobalState.empty(
      testRegistries,
    ).addSkillMasteryXp(Skill.woodcutting, baseCap * 2);
    expect(state.skillState(Skill.woodcutting).masteryPoolXp, baseCap);
  });

  test('pool XP is clamped to the raised cap with the modifier', () {
    final state = withCapItem(
      GlobalState.empty(testRegistries),
    ).addSkillMasteryXp(Skill.woodcutting, baseCap * 2);
    expect(
      state.skillState(Skill.woodcutting).masteryPoolXp,
      state.masteryPoolCap(Skill.woodcutting),
    );
  });

  test('the tick loop builder clamps pool XP the same way', () {
    final builder = StateUpdateBuilder(GlobalState.empty(testRegistries))
      ..addSkillMasteryXp(Skill.woodcutting, baseCap * 2);
    expect(
      builder.build().skillState(Skill.woodcutting).masteryPoolXp,
      baseCap,
    );
  });

  test('spending from a pool above the base cap is not clamped', () {
    var state = withCapItem(
      GlobalState.empty(testRegistries),
    ).addSkillMasteryXp(Skill.woodcutting, baseCap + 1000);
    state = state.addSkillMasteryXp(Skill.woodcutting, -500);
    expect(state.skillState(Skill.woodcutting).masteryPoolXp, baseCap + 500);
  });

  test('pool percent tops out at 100 for checkpoints', () {
    final state = withCapItem(
      GlobalState.empty(testRegistries),
    ).addSkillMasteryXp(Skill.woodcutting, baseCap + 1000);
    expect(
      state
          .skillState(Skill.woodcutting)
          .masteryPoolPercent(testRegistries, Skill.woodcutting),
      100,
    );
  });

  test('tokens can be claimed into the extra room above the base cap', () {
    var state = GlobalState.empty(testRegistries);
    state = state.copyWith(
      inventory: state.inventory.adding(ItemStack(woodcuttingToken, count: 5)),
    );
    state = state.addSkillMasteryXp(Skill.woodcutting, baseCap);
    expect(state.claimableMasteryTokenCount(Skill.woodcutting), 0);

    state = withCapItem(state);
    expect(state.claimableMasteryTokenCount(Skill.woodcutting), 5);
    final claimed = state.claimMasteryTokens(Skill.woodcutting, 5);
    expect(
      claimed.skillState(Skill.woodcutting).masteryPoolXp,
      greaterThan(baseCap),
    );
  });
}
