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
    // Health still shows, worked out from dotaconstants' base + Strength.
    expect(a.stats.first.value, startsWith('620 '));
  });

  group('stats by level', () {
    late GameData data;
    setUpAll(() {
      Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
      data = GameData.fromRaw(
        heroesJson: read('heroes') as Map<String, dynamic>,
        itemsJson: const {},
        abilitiesJson: const {},
        heroAbilitiesJson: const {},
        heroStatsJson: read('hero_stats'),
      );
    });
    String stat(HeroData h, int level, String label) =>
        h.statsAt(level).firstWhere((s) => s.label == label).value;

    test('the formulas match Valve\'s level 1 numbers for every hero', () {
      for (final h in data.heroes.values) {
        final valve = h.levelOne;
        final saved = h.levelOne;
        h.levelOne = const {}; // computed from dotaconstants instead
        final computed = h.statsAt(1);
        h.levelOne = saved;
        expect(computed.first.value, startsWith('${valve['health']} '), reason: h.name);
        expect(computed[1].value, startsWith('${valve['mana']} '), reason: h.name);
        final armor = computed.firstWhere((s) => s.label == 'Armor').value;
        expect(double.parse(armor), closeTo(valve['armor']!, 0.06), reason: h.name);
      }
    });

    test('Axe at level 1 and 30', () {
      final axe = data.heroes['axe']!; // STR 25 +2.7, AGI 18 +1.5, INT 18 +1.6
      expect(axe.attributeAt('str', 30), closeTo(25 + 2.7 * 29, 1e-9));
      expect(stat(axe, 1, 'Health'), '700 (+4.5/s)');
      // 700 + 20 x 2.7 x 29 = 2266; regen 4.5 + 0.1 x 2.7 x 29 = 12.33
      expect(stat(axe, 30, 'Health'), '2266 (+12.33/s)');
      expect(stat(axe, 30, 'Armor'), '10.3'); // 3.0 + 1.5 x 29 / 6
      // Strength hero: +1 damage per Strength point.
      final base = axe.base['base_attack_min']!;
      expect(stat(axe, 30, 'Attack'), startsWith('${(base + 25 + 2.7 * 29).floor()}–'));
    });

    test('Universal heroes get 0.45 damage per point of every attribute', () {
      final a = data.heroes['abaddon']!;
      final sum = a.attributeAt('str', 1) + a.attributeAt('agi', 1) + a.attributeAt('int', 1);
      expect(stat(a, 1, 'Attack'), startsWith('${(a.base['base_attack_min']! + 0.45 * sum).floor()}–'));
    });
  });
}
