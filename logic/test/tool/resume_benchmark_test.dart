import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  // Every default case must still be running at the end of a resume, or its
  // row times a run that stopped early and measures nothing.
  for (final save in BenchSave.values) {
    for (final c in defaultCases) {
      test('${save.name} $c keeps running for an hour', () {
        final action = findAction(testRegistries, c);
        final state = buildSave(testRegistries, action, save);
        final (_, after) = consumeManyTicks(
          state,
          ticksFromDuration(const Duration(hours: 1)),
          random: Random(42),
        );
        expect(after.activeActivity, isNotNull);
      });
    }
  }

  test('--modifier puts a ring with that modifier on the save', () {
    final options = SuiteOptions.parse([
      '--modifier=fletchingItemToCurrencyChance=30@gp',
      '--modifier=skillXP=5',
    ], (_) {})!;
    final action = findAction(
      testRegistries,
      const BenchCase('fletching', 'Bronze Arrows'),
    );
    final state = wearBenchRing(
      buildSave(testRegistries, action, BenchSave.empty),
      options.modifiers,
    );
    final modifiers = state.createActionModifierProvider(
      action as SkillAction,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    expect(modifiers.fletchingItemToCurrencyChance(currency: Currency.gp), 30);
    expect(modifiers.skillXP(skillId: Skill.fletching.id), 5);
    expect(
      () => SuiteOptions.parse(['--modifier=bad'], (_) {}),
      throwsFormatException,
    );
  });
}
