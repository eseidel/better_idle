import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

void main() {
  // Astrology.addAstroModProvidedStats: a purchase adds the data's whole
  // stats object (every stat, value and scope), n purchases n times over.
  group('constellation modifiers from data', () {
    late AstrologyAction iridan;
    late AstrologyAction deedree;

    setUpAll(() async {
      final registries = await loadCachedRegistries();
      AstrologyAction byName(String name) =>
          registries.astrology.actions.firstWhere((a) => a.name == name);
      iridan = byName('Iridan');
      deedree = byName('Deedree');
    });

    ModifierEntry entry(ModifierDataSet set, String name) =>
        set.byName(name)!.entries.single;

    test('keeps every stat of a purchase', () {
      final mod = iridan.standardModifiers[0].modifiersAt(2);
      expect(entry(mod, 'skillXP').value, 2);
      expect(entry(mod, 'skillXP').scope?.skillId, Skill.attack.id);
      expect(entry(mod, 'accuracyRating').value, 2);
    });

    test('keeps the per-purchase value and its sign', () {
      final interval = iridan.uniqueModifiers[1].modifiersAt(3);
      expect(entry(interval, 'skillInterval').value, -3);
      expect(
        entry(interval, 'skillInterval').scope?.skillId,
        Skill.smithing.id,
      );
    });

    test('keeps item scopes', () {
      final nest = entry(
        deedree.uniqueModifiers[0].modifiersAt(1),
        'randomProductChance',
      );
      expect(nest.scope?.skillId, Skill.woodcutting.id);
      expect(nest.scope?.itemId, const MelvorId('melvorD:Bird_Nest'));
    });
  });

  group('AstrologyModifier.formatDescriptionLines', () {
    test('shows current total at different levels', () {
      final registry = ModifierMetadataRegistry(const [
        ModifierMetadata(
          id: 'skillXP',
          allowedScopes: [
            ModifierScopeDefinition(
              scopes: {'skill'},
              descriptions: [
                ModifierDescription(
                  text: r'+${value}% ${skillName} Skill XP',
                  lang: '',
                ),
              ],
            ),
          ],
        ),
      ]);

      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('skillXP', [Skill.woodcutting.id]),
        maxCount: 5,
        costs: const [1, 2, 3, 4, 5],
        unlockMasteryLevel: 1,
      );

      expect(
        modifier.formatDescriptionLines(
          registry,
          currentLevel: 0,
          numberMultiplier: 10,
        ),
        ['0% Woodcutting Skill XP'],
      );

      expect(
        modifier.formatDescriptionLines(
          registry,
          currentLevel: 3,
          numberMultiplier: 10,
        ),
        ['+3% Woodcutting Skill XP'],
      );

      expect(
        modifier.formatDescriptionLines(
          registry,
          currentLevel: 5,
          numberMultiplier: 10,
        ),
        ['+5% Woodcutting Skill XP'],
      );
    });

    test('formats multiple skills as separate lines', () {
      final registry = ModifierMetadataRegistry(const [
        ModifierMetadata(
          id: 'skillXP',
          allowedScopes: [
            ModifierScopeDefinition(
              scopes: {'skill'},
              descriptions: [
                ModifierDescription(
                  text: r'+${value}% ${skillName} Skill XP',
                  lang: '',
                ),
              ],
            ),
          ],
        ),
      ]);

      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('skillXP', [
          Skill.woodcutting.id,
          Skill.fishing.id,
        ]),
        maxCount: 5,
        costs: const [1, 2, 3, 4, 5],
        unlockMasteryLevel: 1,
      );

      expect(
        modifier.formatDescriptionLines(
          registry,
          currentLevel: 2,
          numberMultiplier: 10,
        ),
        ['+2% Woodcutting Skill XP', '+2% Fishing Skill XP'],
      );
    });

    test('formats without skill name when skills list is empty', () {
      final registry = ModifierMetadataRegistry(const [
        ModifierMetadata(
          id: 'globalXP',
          allowedScopes: [
            ModifierScopeDefinition(
              scopes: {},
              descriptions: [
                ModifierDescription(text: r'+${value}% Global XP', lang: ''),
              ],
            ),
          ],
        ),
      ]);

      final modifier = AstrologyModifier(
        type: AstrologyModifierType.unique,
        modifiers: _perLevel('globalXP'),
        maxCount: 3,
        costs: const [10, 20, 30],
        unlockMasteryLevel: 1,
      );

      expect(
        modifier.formatDescriptionLines(
          registry,
          currentLevel: 1,
          numberMultiplier: 10,
        ),
        ['+1% Global XP'],
      );
    });
  });

  group('AstrologyModifier.formatIncrementDescription', () {
    test('extracts increment from template', () {
      final registry = ModifierMetadataRegistry(const [
        ModifierMetadata(
          id: 'skillXP',
          allowedScopes: [
            ModifierScopeDefinition(
              scopes: {'skill'},
              descriptions: [
                ModifierDescription(
                  text: r'+${value}% ${skillName} Skill XP',
                  lang: '',
                ),
              ],
            ),
          ],
        ),
      ]);

      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('skillXP', [Skill.woodcutting.id]),
        maxCount: 5,
        costs: const [1, 2, 3, 4, 5],
        unlockMasteryLevel: 1,
      );

      expect(
        modifier.formatIncrementDescription(registry, numberMultiplier: 10),
        '(+1% per level)',
      );
    });

    test('uses fallback for unknown modifier', () {
      const registry = ModifierMetadataRegistry.empty();

      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('unknownModifier'),
        maxCount: 2,
        costs: const [5, 10],
        unlockMasteryLevel: 1,
      );

      expect(
        modifier.formatIncrementDescription(registry, numberMultiplier: 10),
        '(+1% per level)',
      );
    });
  });

  group('AstrologyModifier.costForLevel', () {
    test('returns first cost at level 0', () {
      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('test'),
        maxCount: 3,
        costs: const [10, 20, 30],
        unlockMasteryLevel: 1,
      );

      expect(modifier.costForLevel(0), 10);
    });

    test('returns correct cost at each level', () {
      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('test'),
        maxCount: 5,
        costs: const [5, 15, 30, 50, 75],
        unlockMasteryLevel: 1,
      );

      expect(modifier.costForLevel(0), 5);
      expect(modifier.costForLevel(1), 15);
      expect(modifier.costForLevel(2), 30);
      expect(modifier.costForLevel(3), 50);
      expect(modifier.costForLevel(4), 75);
    });

    test('returns null when at max level', () {
      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('test'),
        maxCount: 3,
        costs: const [10, 20, 30],
        unlockMasteryLevel: 1,
      );

      expect(modifier.costForLevel(3), isNull);
    });

    test('returns null when beyond max level', () {
      final modifier = AstrologyModifier(
        type: AstrologyModifierType.standard,
        modifiers: _perLevel('test'),
        maxCount: 2,
        costs: const [10, 20],
        unlockMasteryLevel: 1,
      );

      expect(modifier.costForLevel(5), isNull);
      expect(modifier.costForLevel(100), isNull);
    });
  });
}

/// One purchase's worth of [name]: +1 for each of [skills], or +1 for all.
ModifierDataSet _perLevel(String name, [List<MelvorId> skills = const []]) =>
    ModifierDataSet([
      ModifierData(
        name: name,
        entries: [
          if (skills.isEmpty)
            const ModifierEntry(value: 1)
          else
            for (final skill in skills)
              ModifierEntry(value: 1, scope: ModifierScope(skillId: skill)),
        ],
      ),
    ]);
