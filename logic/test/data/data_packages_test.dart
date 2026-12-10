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

    test("does not apply the base packages' own modifications", () {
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
        ['melvorD:Coal_Ore'],
      );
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

  group('withoutUnsupportedContent', () {
    test('drops skills this game does not implement', () {
      final file = withoutUnsupportedContent(
        _package(
          'melvorAoD',
          skillData: [
            _skill('melvorAoD:Archaeology', {'digSites': <dynamic>[]}),
            _skill('melvorD:Woodcutting', {'trees': <dynamic>[]}),
          ],
        ),
      );
      final skills = (file['data'] as Map)['skillData'] as List;
      expect(skills.map((s) => (s as Map)['skillID']), ['melvorD:Woodcutting']);
    });

    test('drops skill objects and areas outside the Melvor realm', () {
      final file = withoutUnsupportedContent(
        _package(
          'melvorItA',
          skillData: [
            _skill('melvorD:Woodcutting', {
              'trees': [
                {'id': 'Plain'},
                {'id': 'Melvor', 'realm': 'melvorD:Melvor'},
                {'id': 'Abyssal', 'realm': 'melvorItA:Abyssal'},
              ],
              'hasAbyssalLevels': true,
            }),
          ],
          extraData: {
            'combatAreas': [
              {'id': 'Abyssal_Area', 'realm': 'melvorItA:Abyssal'},
            ],
            'items': [
              {'id': 'Abyssal_Item', 'realm': 'melvorItA:Abyssal'},
            ],
          },
        ),
      );
      final files = [file];
      expect(
        _objects(files, 'melvorD:Woodcutting', 'trees').map((t) => t['id']),
        ['Plain', 'Melvor'],
      );
      final data = file['data'] as Map;
      expect(data['combatAreas'], isEmpty);
      // Items exist whatever realm they come from.
      expect(data['items'], hasLength(1));
    });
  });
}
