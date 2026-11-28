// Pro matches from OpenDota: grouping, live games, a match's details, the
// offline copy and the pages. Run with: flutter test
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tome/data/models.dart';
import 'package:tome/data/pro_matches.dart';
import 'package:tome/search/search_index.dart';
import 'package:tome/ui/detail_view.dart';
import 'package:tome/ui/home_view.dart';

final _now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

Map<String, Object?> game(int id, String r, String d, bool radiantWin,
        {int league = 1, String leagueName = 'BLAST SLAM IX', int series = 10, int type = 1, int ago = 0}) =>
    {
      'match_id': id,
      'start_time': _now - 3600 - ago,
      'duration': 2378,
      'radiant_name': r,
      'dire_name': d,
      'radiant_score': 31,
      'dire_score': 24,
      'radiant_win': radiantWin,
      'leagueid': league,
      'league_name': leagueName,
      'series_id': series,
      'series_type': type,
    };

final _pro = [
  game(3, 'PARIVISION', '1win', false, ago: 0), // 1win wins game 3
  game(2, 'PARIVISION', '1win', true, ago: 3000),
  game(1, '1win', 'PARIVISION', true, ago: 6000),
  game(4, 'Team A', 'Team B', true, league: 2, leagueName: 'DreamLeague Division 2', series: 20, type: 0, ago: 9000),
];

final _live = [
  {
    'match_id': '99',
    'league_id': 1,
    'deactivate_time': 0,
    'team_name_radiant': 'Tundra',
    'team_name_dire': 'Falcons',
    'radiant_score': 12,
    'dire_score': 9,
    'game_time': 1260,
    'radiant_lead': 4200,
    'spectators': 5000,
    'delay': 900,
    'players': [
      {'hero_id': 2, 'team': 0},
      {'hero_id': 1, 'team': 1},
    ],
  },
  {'match_id': '100', 'league_id': 0, 'deactivate_time': 0, 'players': []}, // a pub game
  {'match_id': '3', 'league_id': 1, 'deactivate_time': 0, 'players': []}, // already in the results
];

final _detail = {
  'match_id': 3,
  'radiant_win': false,
  'duration': 2378,
  'start_time': _now - 3600,
  'radiant_score': 31,
  'dire_score': 24,
  'league': {'name': 'BLAST SLAM IX'},
  'radiant_team': {'name': 'PARIVISION'},
  'dire_team': {'name': '1win'},
  'picks_bans': [
    {'is_pick': true, 'hero_id': 2, 'team': 0, 'order': 1},
    {'is_pick': false, 'hero_id': 1, 'team': 1, 'order': 0},
  ],
  'players': [
    {
      'isRadiant': true,
      'hero_id': 2,
      'name': 'Satanic',
      'kills': 4,
      'deaths': 4,
      'assists': 18,
      'net_worth': 18591,
      'gold_per_min': 530,
      'xp_per_min': 762,
      'last_hits': 213,
      'denies': 9,
      'level': 22,
      'item_0': 1,
      'item_neutral': 0,
    },
  ],
};

ProFeed feedFor({bool online = true, File? cache, List<String>? asked}) => ProFeed(
      cacheFile: () async => cache,
      client: MockClient((req) async {
        asked?.add(req.url.path);
        if (!online) throw const SocketException('offline');
        final body = switch (req.url.path) {
          '/api/proMatches' => _pro,
          '/api/live' => _live,
          '/api/matches/3' => _detail,
          _ => null,
        };
        return body == null ? http.Response('', 404) : http.Response(jsonEncode(body), 200);
      }),
    );

void main() {
  late GameData data;

  setUpAll(() {
    Object? read(String f) => jsonDecode(File('assets/data/$f.json').readAsStringSync());
    data = GameData.fromRaw(
      heroesJson: read('heroes') as Map<String, dynamic>,
      itemsJson: read('items') as Map<String, dynamic>,
      abilitiesJson: read('abilities') as Map<String, dynamic>,
      heroAbilitiesJson: read('hero_abilities') as Map<String, dynamic>,
    );
  });

  test('games are grouped by tournament and series', () {
    final leagues = groupMatches([for (final g in _pro) ProMatch.fromJson(g)!]);
    expect([for (final l in leagues) l.name], ['BLAST SLAM IX', 'DreamLeague Division 2']); // newest first
    final s = leagues.first.series.single;
    expect([for (final g in s.games) g.id], [1, 2, 3]); // oldest first
    // Sides swap between games; wins follow the team, not the side.
    expect((s.teamA, s.winsOf('1win'), s.winsOf('PARIVISION')), ('1win', 2, 1));
    expect((s.format, s.finished), ('Bo3', true));
    expect(ProSeries([ProMatch.fromJson(_pro.last)!]).format, 'Bo1');
  });

  test('tournaments: named teams, then active, then biggest', () {
    final leagues = groupMatches([
      for (final g in [
        ..._pro,
        // One game, like DreamLeague, but later...
        game(5, 'Five', 'Six', true, league: 3, leagueName: 'Small Cup', series: 30, type: 0, ago: -600),
        // ...and later still, but no team names.
        game(6, 'Radiant', 'Dire', true, league: 4, leagueName: 'Lobby League', series: 40, type: 0, ago: -1200),
        // Big, but over a week ago.
        for (var i = 0; i < 5; i++)
          game(10 + i, 'Old', 'Older', true, league: 5, leagueName: 'Last Week', series: 50 + i, type: 0, ago: 8 * 86400),
      ])
        ProMatch.fromJson(g)!,
    ]);
    expect([for (final l in leagues) l.name],
        ['BLAST SLAM IX', 'Small Cup', 'DreamLeague Division 2', 'Last Week', 'Lobby League']);
  });

  test('a Bo3 at 1-0 is still being played', () {
    final s = ProSeries([ProMatch.fromJson(_pro[2])!]);
    expect(s.finished, isFalse);
  });

  test('live: league games still being played, not ones already in the results', () async {
    final s = (await feedFor().load())!;
    expect([for (final g in s.live) g.matchId], [99]);
    final g = s.live.single;
    expect(g.radiantHeroes, [2]);
    expect(g.direHeroes, [1]);
    expect(g.gameTime.inMinutes, 21);
  });

  test('live clock before the horn is negative in the data', () {
    final g = LiveGame.fromJson({..._live.first, 'game_time': -70})!;
    expect(g.gameTime.isNegative, isTrue); // the page says "Draft or pre-game"
  });

  test('a match: draft in order and the scoreboard', () async {
    final d = (await feedFor().match(3))!;
    expect((d.radiant, d.dire, d.radiantWin), ('PARIVISION', '1win', false));
    expect([for (final p in d.draft) (p.order, p.isPick)], [(0, false), (1, true)]);
    final p = d.players.single;
    expect((p.name, p.radiant, p.kills, p.netWorth, p.items.first), ('Satanic', true, 4, 18591, 1));
    expect(data.itemsById[1]?.key, 'blink');
  });

  test('asks OpenDota at most once a minute unless forced', () async {
    final asked = <String>[];
    final feed = feedFor(asked: asked);
    await feed.load();
    await feed.load();
    expect(asked.where((p) => p == '/api/proMatches'), hasLength(1));
    await feed.load(force: true);
    expect(asked.where((p) => p == '/api/proMatches'), hasLength(2));
  });

  test('offline: the saved results, without live games', () async {
    final dir = Directory.systemTemp.createTempSync('tome_pro_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cache = File('${dir.path}/pro_matches.json');
    await feedFor(cache: cache).load();

    final offline = feedFor(online: false, cache: cache);
    final s = (await offline.load())!;
    expect(offline.offline, isTrue);
    expect(s.matches, hasLength(4));
    expect(s.live, isEmpty);
    expect(await feedFor(online: false).load(), isNull); // never loaded, nothing saved
  });

  test('search finds the page and tournaments by name', () {
    final index = SearchIndex.fromGameData(data);
    expect(index.search('tournaments').first.entry.ref, const EntryRef(EntryKind.pro, ''));
    expect(index.search('pro').first.entry.ref, const EntryRef(EntryKind.pro, ''));
    final t = SearchIndex.searchTournaments('blast', [(id: 1, name: 'BLAST SLAM IX', games: 3)]);
    expect(t.single.entry.ref, const EntryRef(EntryKind.pro, '1'));
    expect(SearchIndex.searchTournaments('axe', [(id: 1, name: 'BLAST SLAM IX', games: 3)]), isEmpty);
  });

  group('pages', () {
    late ProFeed saved;
    setUp(() {
      saved = ProFeed.instance;
      ProFeed.instance = feedFor();
    });
    tearDown(() => ProFeed.instance = saved);

    Future<void> show(WidgetTester tester, EntryRef ref, {OpenRef? onOpen}) async {
      tester.view.physicalSize = const Size(1400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DetailView(data: data, ref: ref, onOpen: onOpen ?? (_) {})),
      ));
      await tester.runAsync(() => ProFeed.instance.load());
      await tester.pump();
    }

    testWidgets('the overview: live games and series by tournament', (tester) async {
      final opened = <EntryRef>[];
      await show(tester, const EntryRef(EntryKind.pro, ''), onOpen: opened.add);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Tundra'), findsOneWidget);
      expect(find.text('Tundra +4.2k gold'), findsOneWidget);
      expect(find.text('BLAST SLAM IX'), findsWidgets);
      expect(find.text('  2 – 1  '), findsOneWidget);
      expect(find.text('DreamLeague Division 2'), findsOneWidget);

      await tester.tap(find.textContaining('Game 3: 1win'));
      expect(opened.single, const EntryRef(EntryKind.match, '3'));
      await tester.pumpWidget(const SizedBox()); // stop the refresh timer
    });

    testWidgets("a Dire lead under 1000: the leader's name and +481, not +-481", (tester) async {
      _live.first['radiant_lead'] = -481;
      addTearDown(() => _live.first['radiant_lead'] = 4200);
      await show(tester, const EntryRef(EntryKind.pro, ''));
      expect(find.text('Falcons +481 gold'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one tournament', (tester) async {
      await show(tester, const EntryRef(EntryKind.pro, '2'));
      expect(find.text('DreamLeague Division 2'), findsWidgets);
      expect(find.textContaining('PARIVISION'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a match page: result, draft and scoreboard', (tester) async {
      await show(tester, const EntryRef(EntryKind.match, '3'));
      await tester.runAsync(() => ProFeed.instance.match(3));
      await tester.pump();
      await tester.pump();
      expect(find.text('1win won'), findsOneWidget);
      expect(find.text('DRAFT'), findsOneWidget);
      expect(find.text('Satanic'), findsOneWidget);
      expect(find.text('4 / 4 / 18'), findsOneWidget);
      expect(find.text('18.6k'), findsOneWidget);
    });

    testWidgets('Pro matches comes first on the home list', (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: TomeHome(data: data, index: SearchIndex.fromGameData(data))));
      expect(find.text('Tournaments · live games and results'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
