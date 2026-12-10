import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  test('ChangesTally records what the immutable Changes would', () {
    final logs = testRegistries.items.byName('Normal Logs');
    final oak = testRegistries.items.byName('Oak Logs');
    const id = MelvorId('melvorD:Chicken');

    final tally = ChangesTally()
      ..adding(ItemStack(logs, count: 3))
      ..adding(ItemStack(logs, count: 2))
      ..removing(ItemStack(oak, count: 1))
      ..dropping(ItemStack(oak, count: 4))
      ..addingSkillXp(Skill.woodcutting, 10)
      ..addingSkillXp(Skill.woodcutting, 5)
      ..addingSkillLevel(Skill.woodcutting, 1, 2)
      ..addingSkillLevel(Skill.woodcutting, 2, 3)
      ..addingCurrency(Currency.gp, 7)
      ..losingOnDeath(ItemStack(logs, count: 1))
      ..recordingDeath()
      ..recordingMonsterKill(id)
      ..recordingDungeonCompletion(id)
      ..recordingStrongholdCompletion(id)
      ..recordingMarkFound(id)
      ..recordingPotionUsed(id)
      ..recordingTabletUsed(id, 2)
      ..recordingFoodEaten(id, 3)
      ..losingFromLoot(ItemStack(oak, count: 2))
      ..recordingPetUnlocked(id);

    final expected = const Changes.empty()
        .adding(ItemStack(logs, count: 3))
        .adding(ItemStack(logs, count: 2))
        .removing(ItemStack(oak, count: 1))
        .dropping(ItemStack(oak, count: 4))
        .addingSkillXp(Skill.woodcutting, 10)
        .addingSkillXp(Skill.woodcutting, 5)
        .addingSkillLevel(Skill.woodcutting, 1, 2)
        .addingSkillLevel(Skill.woodcutting, 2, 3)
        .addingCurrency(Currency.gp, 7)
        .losingOnDeath(ItemStack(logs, count: 1))
        .recordingDeath()
        .recordingMonsterKill(id)
        .recordingDungeonCompletion(id)
        .recordingStrongholdCompletion(id)
        .recordingMarkFound(id)
        .recordingPotionUsed(id)
        .recordingTabletUsed(id, 2)
        .recordingFoodEaten(id, 3)
        .losingFromLoot(ItemStack(oak, count: 2))
        .recordingPetUnlocked(id);

    expect(tally.toChanges().toJson(), expected.toJson());
  });

  test('toChanges is a snapshot that later recordings do not change', () {
    final logs = testRegistries.items.byName('Normal Logs');
    final tally = ChangesTally()..adding(ItemStack(logs, count: 1));
    final first = tally.toChanges();
    expect(identical(tally.toChanges(), first), isTrue);

    tally.adding(ItemStack(logs, count: 1));
    expect(first.inventoryChanges.counts[logs.id], 1);
    expect(tally.toChanges().inventoryChanges.counts[logs.id], 2);
  });

  test('an empty tally gives empty changes', () {
    expect(ChangesTally().toChanges().isEmpty, isTrue);
  });
}
