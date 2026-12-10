import 'package:logic/src/data/data_packages.dart';
import 'package:test/test.dart';

Map<String, dynamic> _package(
  String namespace, {
  List<Map<String, dynamic>> skillData = const [],
  Map<String, dynamic>? modifications,
  List<Map<String, dynamic>>? dependentData,
  Map<String, dynamic> extraData = const {},
}) => {
  'namespace': namespace,
  'data': {'skillData': skillData, ...extraData},
  'modifications': ?modifications,
  'dependentData': ?dependentData,
};

Map<String, dynamic> _skill(String id, Map<String, dynamic> data) => {
  'skillID': id,
  'data': data,
};

/// The [listKey] objects of [skillId] across every resolved file.
List<Map<String, dynamic>> _objects(
  List<Map<String, dynamic>> files,
  String skillId,
  String listKey,
) => [
  for (final file in files)
    for (final skill
        in ((file['data'] as Map)['skillData'] as List)
            .cast<Map<String, dynamic>>())
      if (skill['skillID'] == skillId)
        ...((skill['data'] as Map)[listKey] as List? ?? const [])
            .cast<Map<String, dynamic>>(),
];

void main() {
  group('resolveDataPackages', () {
    test('applies an expansion skillData patch to a base object', () {
      final base = _package(
        'melvorD',
        skillData: [
          _skill('melvorD:Firemaking', {
            'logs': [
              {
                'id': 'Magic_Logs',
                'primaryProducts': ['melvorD:Coal_Ore'],
              },
            ],
          }),
        ],
      );
      final expansion = _package(
        'melvorTotH',
        modifications: {
          'skillData': [
            _skill('melvorD:Firemaking', {
              'logs': [
                {
                  'id': 'melvorD:Magic_Logs',
                  'primaryProducts': {
                    'add': ['melvorTotH:Charcoal'],
                  },
                },
              ],
            }),
          ],
        },
      );

      final files = resolveDataPackages([base, expansion]);
      expect(
        _objects(files, 'melvorD:Firemaking', 'logs').single['primaryProducts'],
        ['melvorD:Coal_Ore', 'melvorTotH:Charcoal'],
      );
    });

    test('merges added modifiers into an existing modifier map', () {
      final base = _package(
        'melvorF',
        skillData: [
          _skill('melvorD:Township', {
            'seasons': [
              {
                'id': 'Spring',
                'modifiers': {
                  'flatTownshipHappiness': 50,
                  'townshipResourceProduction': [
                    {'actionID': 'melvorF:Food', 'value': 25},
                  ],
                },
              },
            ],
          }),
        ],
      );
      final expansion = _package(
        'melvorItA',
        modifications: {
          'skillData': [
            _skill('melvorD:Township', {
              'seasons': [
                {
                  'id': 'melvorF:Spring',
                  'modifiers': {
                    'add': {
                      'townshipResourceProduction': [
                        {'actionID': 'melvorItA:Obsidian', 'value': 15},
                      ],
                    },
                  },
                },
              ],
            }),
          ],
        },
      );

      final files = resolveDataPackages([base, expansion]);
      final season = _objects(files, 'melvorD:Township', 'seasons').single;
      expect(season['modifiers'], {
        'flatTownshipHappiness': 50,
        'townshipResourceProduction': [
          {'actionID': 'melvorF:Food', 'value': 25},
          {'actionID': 'melvorItA:Obsidian', 'value': 15},
        ],
      });
    });

    test('removes listed ids before adding new ones', () {
      final base = _package(
        'melvorD',
        skillData: [
          _skill('melvorD:Firemaking', {
            'logs': [
              {
                'id': 'Oak_Logs',
                'primaryProducts': ['a', 'b'],
              },
            ],
          }),
        ],
      );
      final expansion = _package(
        'melvorTotH',
        modifications: {
          'skillData': [
            _skill('melvorD:Firemaking', {
              'logs': [
                {
                  'id': 'melvorD:Oak_Logs',
                  'primaryProducts': {
                    'remove': ['a'],
                    'add': ['c'],
                  },
                },
              ],
            }),
          ],
        },
      );

      final files = resolveDataPackages([base, expansion]);
      expect(
        _objects(files, 'melvorD:Firemaking', 'logs').single['primaryProducts'],
        ['b', 'c'],
      );
    });

    test('appends Fletching alternative costs and prepends cooking '
        'upgrades', () {
      final base = _package(
        'melvorD',
        skillData: [
          _skill('melvorD:Fletching', {
            'recipes': [
              {
                'id': 'Arrow_Shafts',
                'alternativeCosts': [
                  {'quantityMultiplier': 1},
                ],
              },
            ],
          }),
          _skill('melvorD:Cooking', {
            'categories': [
              {
                'id': 'Fire',
                'shopUpgradeIDs': ['melvorD:Best', 'melvorD:Worst'],
              },
            ],
          }),
        ],
      );
      final expansion = _package(
        'melvorTotH',
        modifications: {
          'fletchingRecipes': [
            {
              'id': 'melvorD:Arrow_Shafts',
              'alternativeCosts': [
                {'quantityMultiplier': 10},
              ],
            },
          ],
          'cookingCategories': [
            {
              'id': 'melvorD:Fire',
              'shopUpgradeIDs': ['melvorTotH:Low', 'melvorTotH:High'],
            },
          ],
        },
      );

      final files = resolveDataPackages([base, expansion]);
      expect(
        _objects(
          files,
          'melvorD:Fletching',
          'recipes',
        ).single['alternativeCosts'],
        [
          {'quantityMultiplier': 1},
          {'quantityMultiplier': 10},
        ],
      );
      // Each id is unshifted in turn, so the last listed ends up first.
      expect(
        _objects(
          files,
          'melvorD:Cooking',
          'categories',
        ).single['shopUpgradeIDs'],
        ['melvorTotH:High', 'melvorTotH:Low', 'melvorD:Best', 'melvorD:Worst'],
      );
    });

    test("applies the base packages' own modifications", () {
      final demo = _package(
        'melvorD',
        skillData: [
          _skill('melvorD:Firemaking', {
            'logs': [
              {
                'id': 'Magic_Logs',
                'primaryProducts': ['melvorD:Coal_Ore'],
              },
            ],
          }),
        ],
      );
      final full = _package(
        'melvorF',
        modifications: {
          'skillData': [
            _skill('melvorD:Firemaking', {
              'logs': [
                {
                  'id': 'melvorD:Magic_Logs',
                  'primaryProducts': {
                    'add': ['melvorF:Ash'],
                  },
                },
              ],
            }),
          ],
        },
      );

      final files = resolveDataPackages([demo, full]);
      expect(
        _objects(files, 'melvorD:Firemaking', 'logs').single['primaryProducts'],
        ['melvorD:Coal_Ore', 'melvorF:Ash'],
      );
    });

    test('adds modifiers to items and to pets that had none', () {
      final demo = _package(
        'melvorD',
        extraData: {
          'items': [
            {
              'id': 'Firemaking_Skillcape',
              'modifiers': {
                'skillXP': 5,
                'randomProductChance': [
                  {'itemID': 'melvorD:Coal_Ore', 'value': 100},
                ],
              },
            },
          ],
          'pets': [
            <String, dynamic>{'id': 'Mac'},
          ],
        },
      );
      final full = _package(
        'melvorF',
        modifications: {
          'items': [
            {
              'id': 'melvorD:Firemaking_Skillcape',
              'modifiers': {
                'add': {
                  'randomProductChance': [
                    {'itemID': 'melvorF:Ash', 'value': 100},
                  ],
                },
              },
            },
          ],
          'pets': [
            {
              'id': 'melvorD:Mac',
              'modifiers': {
                'add': {
                  'damageDealtToMonstersInArea': [
                    {'categoryID': 'melvorF:SlayerAreas', 'value': 1},
                  ],
                },
              },
            },
          ],
        },
      );

      final files = resolveDataPackages([demo, full]);
      final data = files.first['data'] as Map<String, dynamic>;
      final cape = (data['items'] as List).single as Map<String, dynamic>;
      expect(cape['modifiers'], {
        'skillXP': 5,
        'randomProductChance': [
          {'itemID': 'melvorD:Coal_Ore', 'value': 100},
          {'itemID': 'melvorF:Ash', 'value': 100},
        ],
      });
      final mac = (data['pets'] as List).single as Map<String, dynamic>;
      expect(mac['modifiers'], {
        'damageDealtToMonstersInArea': [
          {'categoryID': 'melvorF:SlayerAreas', 'value': 1},
        ],
      });
    });

    test('removes equipment slot requirements by type', () {
      final demo = _package(
        'melvorD',
        extraData: {
          'equipmentSlots': [
            {
              'id': 'Passive',
              'requirements': [
                {'type': 'SkillLevel', 'level': 1000},
              ],
            },
          ],
        },
      );
      const intoTheMist = {
        'type': 'DungeonCompletion',
        'dungeonID': 'melvorF:Into_the_Mist',
        'count': 1,
      };
      final full = _package(
        'melvorF',
        modifications: {
          'equipmentSlots': [
            {
              'id': 'melvorD:Passive',
              'requirements': {
                'remove': ['SkillLevel'],
                'add': [intoTheMist],
              },
            },
          ],
        },
      );

      final files = resolveDataPackages([demo, full]);
      final data = files.first['data'] as Map<String, dynamic>;
      final slot = (data['equipmentSlots'] as List).single as Map;
      expect(slot['requirements'], [intoTheMist]);
    });

    test('records per-gamemode shop overrides apart from the defaults', () {
      final demo = _package(
        'melvorD',
        extraData: {
          'shopPurchases': [
            {
              'id': 'Extra_Bank_Slot',
              'cost': {'items': <dynamic>[]},
              'purchaseRequirements': <dynamic>[],
              'buyLimitOverrides': <dynamic>[],
            },
          ],
        },
      );
      const hardcoreLimit = {'gamemodeID': 'melvorF:Hardcore', 'maximum': 88};
      const relicCost = {'gamemodeID': 'melvorAoD:AncientRelics'};
      final full = _package(
        'melvorF',
        modifications: {
          'shopPurchases': [
            {
              'id': 'melvorD:Extra_Bank_Slot',
              'buyLimitOverrides': [hardcoreLimit],
              'cost': [relicCost],
            },
          ],
        },
      );

      final files = resolveDataPackages([demo, full]);
      final data = files.first['data'] as Map<String, dynamic>;
      final purchase = (data['shopPurchases'] as List).single as Map;
      expect(purchase['buyLimitOverrides'], [hardcoreLimit]);
      expect(purchase['gamemodeCosts'], [relicCost]);
      // The default cost is untouched.
      expect(purchase['cost'], {'items': <dynamic>[]});
    });

    // CombatArea.applyDataModification: a gamemode's entry requirements
    // start from its earlier ones or the area's own, drop the `remove`
    // types and gain the `add` ones. Dungeon.applyDataModification records
    // each gamemode's extra rewards.
    test('records per-gamemode entry requirements and dungeon rewards', () {
      const itemFound = {'type': 'ItemFound', 'itemID': 'melvorD:Key'};
      const slayer = {
        'type': 'SkillLevel',
        'skillID': 'melvorD:Slayer',
        'level': 50,
      };
      const cleared = {
        'type': 'DungeonCompletion',
        'dungeonID': 'melvorD:Earlier',
        'count': 1,
      };
      final demo = _package(
        'melvorD',
        extraData: {
          'dungeons': [
            {
              'id': 'Cave',
              'entryRequirements': [itemFound, slayer],
            },
          ],
        },
      );
      final relics = _package(
        'melvorAoD',
        modifications: {
          'dungeons': [
            {
              'id': 'melvorD:Cave',
              'gamemodeEntryRequirements': {
                'gamemodeID': 'melvorAoD:AncientRelics',
                'remove': ['ItemFound'],
                'add': [cleared],
              },
              'gamemodeRewardItemIDs': {
                'add': [
                  {
                    'gamemodeID': 'melvorAoD:AncientRelics',
                    'rewardItemIDs': ['melvorF:Food_Box_I'],
                  },
                ],
              },
            },
            {
              'id': 'melvorD:Cave',
              'gamemodeEntryRequirements': {
                'gamemodeID': 'melvorAoD:AncientRelics',
                'remove': ['SkillLevel'],
              },
            },
          ],
        },
      );

      final files = resolveDataPackages([demo, relics]);
      final data = files.first['data'] as Map<String, dynamic>;
      final cave = (data['dungeons'] as List).single as Map;
      expect(cave[gameModeEntryRequirementsKey], [
        {
          'gamemodeID': 'melvorAoD:AncientRelics',
          'requirements': [cleared],
        },
      ]);
      expect(cave['entryRequirements'], [itemFound, slayer]);
      expect(cave['gamemodeRewardItemIDs'], [
        {
          'gamemodeID': 'melvorAoD:AncientRelics',
          'rewardItemIDs': ['melvorF:Food_Box_I'],
        },
      ]);
    });

    test('inserts areas into a combat area category', () {
      final demo = _package(
        'melvorD',
        extraData: {
          'combatAreaCategories': [
            {
              'id': 'Dungeons',
              'areas': ['melvorD:A', 'melvorD:B', 'melvorD:C'],
            },
          ],
        },
      );
      final full = _package(
        'melvorF',
        modifications: {
          'combatAreaCategories': [
            {
              'id': 'melvorD:Dungeons',
              'areas': {
                'remove': ['melvorD:C'],
                'add': [
                  {
                    'insertAt': 'After',
                    'afterID': 'melvorD:A',
                    'ids': ['melvorF:X', 'melvorF:Y'],
                  },
                ],
              },
            },
          ],
        },
      );

      final files = resolveDataPackages([demo, full]);
      final data = files.first['data'] as Map<String, dynamic>;
      final category = (data['combatAreaCategories'] as List).single as Map;
      expect(category['areas'], [
        'melvorD:A',
        'melvorF:X',
        'melvorF:Y',
        'melvorD:B',
      ]);
    });

    test('throws when a modification names an unknown object', () {
      final expansion = _package(
        'melvorTotH',
        modifications: {
          'fletchingRecipes': [
            {'id': 'melvorD:Missing', 'alternativeCosts': <dynamic>[]},
          ],
        },
      );
      expect(
        () => resolveDataPackages([_package('melvorD'), expansion]),
        throwsStateError,
      );
    });

    test('merges dependent data only when its namespace is loaded', () {
      Map<String, dynamic> aod() => _package(
        'melvorAoD',
        dependentData: [
          {
            'namespace': 'melvorTotH',
            'data': {
              'skillData': [
                _skill('melvorD:Woodcutting', {
                  'trees': [
                    {'id': 'Dependent_Tree'},
                  ],
                }),
              ],
            },
          },
        ],
      );

      final without = resolveDataPackages([_package('melvorD'), aod()]);
      expect(_objects(without, 'melvorD:Woodcutting', 'trees'), isEmpty);

      final with_ = resolveDataPackages([
        _package('melvorD'),
        _package('melvorTotH'),
        aod(),
      ]);
      expect(_objects(with_, 'melvorD:Woodcutting', 'trees'), [
        {'id': 'Dependent_Tree'},
      ]);
      // Melvor registers dependent data under the depending package.
      expect(with_.last['namespace'], 'melvorAoD');
    });
  });

  group('insertOrderedIds', () {
    // NamespacedArray.registerData in namespaceRegistry.js.
    test('inserts at the start, the end, before and after an anchor', () {
      expect(
        insertOrderedIds(
          ['b', 'd'],
          insertions: [
            {
              'insertAt': 'Start',
              'ids': ['a'],
            },
            {
              'insertAt': 'End',
              'ids': ['e'],
            },
            {
              'insertAt': 'Before',
              'beforeID': 'd',
              'ids': ['c'],
            },
            {
              'insertAt': 'After',
              'afterID': 'e',
              'ids': ['f', 'g'],
            },
          ],
        ),
        ['a', 'b', 'c', 'd', 'e', 'f', 'g'],
      );
    });

    test('throws for a missing anchor or an unknown position', () {
      expect(
        () => insertOrderedIds(
          ['a'],
          insertions: [
            {
              'insertAt': 'After',
              'afterID': 'missing',
              'ids': ['b'],
            },
          ],
        ),
        throwsStateError,
      );
      expect(
        () => insertOrderedIds(
          ['a'],
          insertions: [
            {
              'insertAt': 'Middle',
              'ids': ['b'],
            },
          ],
        ),
        throwsStateError,
      );
    });
  });

  group('withoutUnsupportedContent', () {
    test('drops skills this game does not implement', () {
      final file = withoutUnsupportedContent(
        _package(
          'melvorItA',
          skillData: [
            _skill('melvorItA:Not_A_Skill', {'things': <dynamic>[]}),
            _skill('melvorD:Woodcutting', {'trees': <dynamic>[]}),
          ],
        ),
      );
      final skills = (file['data'] as Map)['skillData'] as List;
      expect(skills.map((s) => (s as Map)['skillID']), ['melvorD:Woodcutting']);
    });

    test('keeps skill objects, areas and slayer tasks outside the Melvor '
        'realm', () {
      final file = withoutUnsupportedContent(
        _package(
          'melvorItA',
          skillData: [
            _skill('melvorD:Thieving', {
              'npcs': [
                {'id': 'Plain'},
                {'id': 'Abyssal', 'realm': 'melvorItA:Abyssal'},
              ],
              'hasAbyssalLevels': true,
            }),
          ],
          extraData: {
            'combatAreas': [
              {'id': 'Melvor_Area'},
              {'id': 'Abyssal_Area', 'realm': 'melvorItA:Abyssal'},
            ],
            'slayerTaskCategories': [
              {'id': 'Abyssal_Tasks', 'realm': 'melvorItA:Abyssal'},
            ],
            'items': [
              {'id': 'Abyssal_Item', 'realm': 'melvorItA:Abyssal'},
            ],
          },
        ),
      );
      final files = [file];
      // Each skill's parser decides whether it reads abyssal objects.
      expect(_objects(files, 'melvorD:Thieving', 'npcs').map((t) => t['id']), [
        'Plain',
        'Abyssal',
      ]);
      final data = file['data'] as Map;
      // Areas and task categories carry their realm, which gates them.
      expect(data['slayerTaskCategories'], hasLength(1));
      expect(data['combatAreas'], hasLength(2));
      // Items exist whatever realm they come from.
      expect(data['items'], hasLength(1));
    });
  });
}
