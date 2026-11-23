// Level 1 health, mana and their regeneration, armor, role levels,
// complexity and release order for each hero, from Valve's public hero datafeed on dota2.com (the data the
// official hero pages use). dotaconstants has neither: its health is the
// base before Strength, and its roles have no levels. Valve serves one hero
// per request, so this is fetched only when the game data changes, and
// kept as hero_stats.json (a copy is bundled in assets/data).

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The datafeed's role order: role_levels[i] is the level of roles[i].
const feedRoles = [
  'Carry',
  'Support',
  'Nuker',
  'Disabler',
  'Jungler',
  'Durable',
  'Escape',
  'Pusher',
  'Initiator',
];

const _feed = 'https://www.dota2.com/datafeed/herodata';

/// The few fields Tome keeps from one hero's datafeed answer, or null if
/// the answer isn't one.
Map<String, Object>? heroStatsFromFeed(Object? json) {
  if (json is! Map) return null;
  final heroes = ((json['result'] as Map?)?['data'] as Map?)?['heroes'];
  if (heroes is! List || heroes.isEmpty || heroes.first is! Map) return null;
  final h = heroes.first as Map;
  final roles = h['role_levels'];
  final health = h['max_health'];
  if (roles is! List || health is! num) return null;
  num round(Object? v) => v is num ? (v * 100).round() / 100 : 0;
  return {
    'roles': [for (final r in roles) r is num ? r.toInt() : 0],
    'health': health.round(),
    'health_regen': round(h['health_regen']),
    'mana': round(h['max_mana']).round(),
    'mana_regen': round(h['mana_regen']),
    'armor': round(h['armor']),
    // 1 (easy) to 3 (hard), as on dota2.com.
    if (h['complexity'] is num) 'complexity': (h['complexity'] as num).toInt(),
    // The hero's place in the order heroes were added to Dota 2 (Anti-Mage
    // 1, Largo 127); dota2.com shows it next to the name.
    if (h['order_id'] is num) 'order': (h['order_id'] as num).toInt(),
  };
}

/// Fetches every hero in [heroIds] (a few at a time) and returns the
/// hero_stats.json contents, or null if any hero failed: a partial file
/// would hide stats that the old one still has.
Future<String?> fetchHeroStats(Iterable<int> heroIds, {http.Client? client}) async {
  final c = client ?? http.Client();
  final out = <String, Object>{};
  final queue = heroIds.toList();
  var failed = false;

  Future<void> worker() async {
    while (queue.isNotEmpty && !failed) {
      final id = queue.removeLast();
      try {
        final res = await c
            .get(Uri.parse('$_feed?language=english&hero_id=$id'))
            .timeout(const Duration(seconds: 30));
        final stats = res.statusCode == 200 ? heroStatsFromFeed(jsonDecode(utf8.decode(res.bodyBytes))) : null;
        if (stats == null) {
          failed = true;
        } else {
          out['$id'] = stats;
        }
      } catch (_) {
        failed = true;
      }
    }
  }

  try {
    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
  } finally {
    if (client == null) c.close();
  }
  if (failed) return null;
  final sorted = Map.fromEntries(out.entries.toList()..sort((a, b) => int.parse(a.key).compareTo(int.parse(b.key))));
  return const JsonEncoder.withIndent(' ').convert({'version': 1, 'roles': feedRoles, 'heroes': sorted});
}
