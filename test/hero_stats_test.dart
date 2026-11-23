// Level 1 health/mana and role levels from Valve's hero datafeed.
// Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tome/data/hero_feed.dart';
import 'package:tome/data/models.dart';

/// One hero as the datafeed sends it (trimmed: it also has bio, abilities...).
String feedAnswer(int id, {int health = 620}) => jsonEncode({
      'result': {
        'data': {
          'heroes': [
            {
              'id': id,
              'name': 'npc_dota_hero_x',
              'bio_loc': 'A long story.',
              'role_levels': [1, 2, 0, 0, 0, 2, 0, 0, 0],
              'max_health': health,
              'health_regen': 3.1000001,
              'max_mana': 303,
              'mana_regen': 0.95,
              'armor': 2.6666667,
              'complexity': 2,
              'order_id': 43,
            }
          ]
        }
      }
    });

void main() {
  test('keeps the few fields Tome shows, rounded', () {
    final s = heroStatsFromFeed(jsonDecode(feedAnswer(102)))!;
    expect(s['roles'], [1, 2, 0, 0, 0, 2, 0, 0, 0]);
    expect(s['health'], 620);
    expect(s['health_regen'], 3.1);
    expect(s['mana'], 303);
    expect(s['mana_regen'], 0.95);
    expect(s['armor'], 2.67);
    expect(s['complexity'], 2);
    expect(s['order'], 43);
    expect(heroStatsFromFeed({'result': {'status': 8}}), isNull);
  });

  test('fetches every hero', () async {
    final asked = <String>[];
    final json = await fetchHeroStats([1, 2, 102], client: MockClient((req) async {
      final id = req.url.queryParameters['hero_id']!;
      asked.add(id);
      return http.Response(feedAnswer(int.parse(id)), 200);
    }));
    expect(asked..sort(), ['1', '102', '2']);
    final out = jsonDecode(json!) as Map;
    expect(out['roles'], feedRoles);
    expect((out['heroes'] as Map).keys, ['1', '2', '102']);
  });

  test('one failed hero keeps the old file', () async {
    final json = await fetchHeroStats([1, 2, 3], client: MockClient((req) async {
      if (req.url.queryParameters['hero_id'] == '2') return http.Response('{"result":{"status":8}}', 200);
      return http.Response(feedAnswer(1), 200);
    }));
    expect(json, isNull);
  });

  group('bundled data', () {
    late GameData data;
    setUpAll(() {
      Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
      data = GameData.fromRaw(
        heroesJson: read('heroes') as Map<String, dynamic>,
        itemsJson: read('items') as Map<String, dynamic>,
        abilitiesJson: read('abilities') as Map<String, dynamic>,
        heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
        heroStatsJson: read('hero_stats'),
      );
    });

    test('every hero has stats and role levels', () {
      for (final h in data.heroes.values) {
        expect(h.roleLevels, isNotEmpty, reason: h.name);
        expect(h.stats.first.label, 'Health', reason: h.name);
        expect(h.stats[1].label, 'Mana', reason: h.name);
      }
    });

    test('Abaddon: Support 2, Durable 2, Carry 1', () {
      final a = data.heroes['abaddon']!;
      expect(a.roleLevels, {'Support': 2, 'Durable': 2, 'Carry': 1});
      expect(a.roleLevels.keys.last, 'Carry'); // strongest first
      expect(a.stats.first.value, matches(RegExp(r'^\d+ \(\+[\d.]+/s\)$')));
      expect(a.stats.any((s) => s.label == 'Armor'), isTrue);
      expect(a.stats.any((s) => s.label == 'Base armor'), isFalse);
    });

    test('complexity and release order, as on dota2.com', () {
      expect(data.heroes['antimage']!.complexity, 1);
      expect(data.heroes['antimage']!.releaseOrder, 1);
      expect(data.heroes['ancient_apparition']!.complexity, 2);
      expect(data.heroes['ancient_apparition']!.releaseOrder, 43);
      expect(data.heroes['arc_warden']!.complexity, 3);
      expect(data.heroes['arc_warden']!.releaseOrder, 111);
      final orders = [for (final h in data.heroes.values) h.releaseOrder!]..sort();
      expect(orders.toSet().length, data.heroes.length); // one per hero
    });
  });

  test('without the file, roles stay as they were', () {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    final data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: const {},
      abilitiesJson: const {},
      heroAbilitiesJson: const {},
    );
    final a = data.heroes['abaddon']!;
    expect(a.roleLevels, isEmpty);
    expect(a.roles, isNotEmpty);
    expect(a.stats.first.label, isNot('Health'));
  });
}
