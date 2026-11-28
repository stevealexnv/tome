// Pro matches from OpenDota's public API (api.opendota.com, no key; 60
// requests a minute, 3000 a day): recent results grouped by tournament and
// series, games being played now, and one match's draft and scoreboard.
// Public web data only: nothing here reads the game (see CLAUDE.md).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _api = 'https://api.opendota.com/api';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _str(Object? v) => v is String ? v.trim() : '';
DateTime _time(Object? v) => DateTime.fromMillisecondsSinceEpoch(_int(v) * 1000, isUtc: true);

/// One finished game from /proMatches.
class ProMatch {
  const ProMatch({
    required this.id,
    required this.start,
    required this.duration,
    required this.radiant,
    required this.dire,
    required this.radiantScore,
    required this.direScore,
    required this.radiantWin,
    required this.leagueId,
    required this.league,
    required this.seriesId,
    required this.seriesType,
  });

  final int id;
  final DateTime start;
  final Duration duration;
  final String radiant;
  final String dire;
  final int radiantScore;
  final int direScore;
  final bool radiantWin;
  final int leagueId;
  final String league;
  final int seriesId;

  /// 0 best of 1, 1 best of 3, 2 best of 5, 3 best of 2.
  final int seriesType;

  String get winner => radiantWin ? radiant : dire;

  static ProMatch? fromJson(Object? j) {
    if (j is! Map || j['match_id'] == null) return null;
    return ProMatch(
      id: _int(j['match_id']),
      start: _time(j['start_time']),
      duration: Duration(seconds: _int(j['duration'])),
      radiant: _str(j['radiant_name']).isEmpty ? 'Radiant' : _str(j['radiant_name']),
      dire: _str(j['dire_name']).isEmpty ? 'Dire' : _str(j['dire_name']),
      radiantScore: _int(j['radiant_score']),
      direScore: _int(j['dire_score']),
      radiantWin: j['radiant_win'] == true,
      leagueId: _int(j['leagueid']),
      league: _str(j['league_name']).isEmpty ? 'Unnamed league' : _str(j['league_name']),
      seriesId: _int(j['series_id']),
      seriesType: _int(j['series_type']),
    );
  }

  Map<String, Object?> toJson() => {
        'match_id': id,
        'start_time': start.millisecondsSinceEpoch ~/ 1000,
        'duration': duration.inSeconds,
        'radiant_name': radiant,
        'dire_name': dire,
        'radiant_score': radiantScore,
        'dire_score': direScore,
        'radiant_win': radiantWin,
        'leagueid': leagueId,
        'league_name': league,
        'series_id': seriesId,
        'series_type': seriesType,
      };
}

/// The games of one series between two teams, oldest first.
class ProSeries {
  ProSeries(this.games);
  final List<ProMatch> games;

  ProMatch get first => games.first;
  ProMatch get last => games.last;

  /// The two teams, in the order the first game named them.
  String get teamA => first.radiant;
  String get teamB => first.dire;

  int winsOf(String team) => games.where((g) => g.winner == team).length;

  /// "Bo3", or null when the data doesn't say.
  String? get format => switch (first.seriesType) {
        0 => 'Bo1',
        1 => 'Bo3',
        2 => 'Bo5',
        3 => 'Bo2',
        _ => null,
      };

  int get _needed => switch (first.seriesType) {
        1 => 2,
        2 => 3,
        _ => 1,
      };

  /// Someone has won it (a Bo2 is over after two games).
  bool get finished {
    if (first.seriesType == 3) return games.length >= 2;
    return winsOf(teamA) >= _needed || winsOf(teamB) >= _needed;
  }
}

/// One tournament's recent series, newest first.
class ProLeague {
  ProLeague(this.id, this.name, this.series);
  final int id;
  final String name;
  final List<ProSeries> series;

  DateTime get latest => series.first.last.start;
  int get gameCount => series.fold(0, (n, s) => n + s.games.length);

  /// Some team has a name. Small lobbies leave both as Radiant and Dire.
  bool get hasTeams => series.any((s) => s.teamA != 'Radiant' || s.teamB != 'Dire');
}

/// Groups matches into tournaments and series. Tournaments with named
/// teams come first, then those that played in the last day, then the
/// biggest: OpenDota marks nearly every league "professional", so this is
/// what puts BLAST Slam above a two-game league that happened to finish
/// later. Games with no series id are a series of their own.
List<ProLeague> groupMatches(Iterable<ProMatch> matches, {DateTime? now}) {
  final dayAgo = (now ?? DateTime.now()).subtract(const Duration(days: 1));
  int rank(ProLeague l) => (l.hasTeams ? 2 : 0) + (l.latest.isAfter(dayAgo) ? 1 : 0);
  final byLeague = <int, Map<int, List<ProMatch>>>{};
  final names = <int, String>{};
  for (final m in matches) {
    names[m.leagueId] = m.league;
    final key = m.seriesId != 0 ? m.seriesId : -m.id;
    byLeague.putIfAbsent(m.leagueId, () => {}).putIfAbsent(key, () => []).add(m);
  }
  final leagues = [
    for (final MapEntry(key: id, value: series) in byLeague.entries)
      ProLeague(id, names[id]!, [
        for (final games in series.values) ProSeries(games..sort((a, b) => a.start.compareTo(b.start))),
      ]..sort((a, b) => b.last.start.compareTo(a.last.start))),
  ]..sort((a, b) {
      final r = rank(b).compareTo(rank(a));
      if (r != 0) return r;
      final n = b.gameCount.compareTo(a.gameCount);
      return n != 0 ? n : b.latest.compareTo(a.latest);
    });
  return leagues;
}

/// A tournament game being played now, from /live (league games only).
/// Spectators see it with a delay, so the numbers are a few minutes old.
class LiveGame {
  const LiveGame({
    required this.matchId,
    required this.leagueId,
    required this.radiant,
    required this.dire,
    required this.radiantScore,
    required this.direScore,
    required this.gameTime,
    required this.radiantLead,
    required this.spectators,
    required this.radiantHeroes,
    required this.direHeroes,
    required this.delay,
  });

  final int matchId;
  final int leagueId;
  final String radiant;
  final String dire;
  final int radiantScore;
  final int direScore;
  final Duration gameTime;

  /// Radiant's net worth lead; negative when Dire is ahead.
  final int radiantLead;
  final int spectators;
  final List<int> radiantHeroes;
  final List<int> direHeroes;
  final Duration delay;

  static LiveGame? fromJson(Object? j) {
    if (j is! Map) return null;
    if (_int(j['league_id']) == 0) return null; // pub games and lobbies
    if (_int(j['deactivate_time']) != 0) return null; // already over
    final players = (j['players'] as List?) ?? const [];
    List<int> heroes(int team) => [
          for (final p in players)
            if (p is Map && _int(p['team']) == team && _int(p['hero_id']) > 0) _int(p['hero_id']),
        ];
    return LiveGame(
      matchId: _int(j['match_id']),
      leagueId: _int(j['league_id']),
      radiant: _str(j['team_name_radiant']).isEmpty ? 'Radiant' : _str(j['team_name_radiant']),
      dire: _str(j['team_name_dire']).isEmpty ? 'Dire' : _str(j['team_name_dire']),
      radiantScore: _int(j['radiant_score']),
      direScore: _int(j['dire_score']),
      gameTime: Duration(seconds: _int(j['game_time'])),
      radiantLead: _int(j['radiant_lead']),
      spectators: _int(j['spectators']),
      radiantHeroes: heroes(0),
      direHeroes: heroes(1),
      delay: Duration(seconds: _int(j['delay'])),
    );
  }
}

/// One pick or ban, in draft order.
class DraftPick {
  const DraftPick({required this.heroId, required this.isPick, required this.radiant, required this.order});
  final int heroId;
  final bool isPick;
  final bool radiant;
  final int order;
}

/// One player's line on the scoreboard.
class MatchPlayer {
  const MatchPlayer({
    required this.name,
    required this.radiant,
    required this.heroId,
    required this.kills,
    required this.deaths,
    required this.assists,
    required this.netWorth,
    required this.gpm,
    required this.xpm,
    required this.lastHits,
    required this.denies,
    required this.level,
    required this.items,
    required this.neutral,
  });

  final String name;
  final bool radiant;
  final int heroId;
  final int kills, deaths, assists, netWorth, gpm, xpm, lastHits, denies, level;

  /// Item numbers in the six main slots (0 = empty), and the neutral item.
  final List<int> items;
  final int neutral;
}

/// One match's details from /matches/{id}.
class MatchDetail {
  const MatchDetail({
    required this.id,
    required this.radiant,
    required this.dire,
    required this.radiantWin,
    required this.duration,
    required this.start,
    required this.radiantScore,
    required this.direScore,
    required this.league,
    required this.draft,
    required this.players,
  });

  final int id;
  final String radiant;
  final String dire;
  final bool radiantWin;
  final Duration duration;
  final DateTime start;
  final int radiantScore;
  final int direScore;
  final String? league;
  final List<DraftPick> draft;
  final List<MatchPlayer> players;

  static MatchDetail? fromJson(Object? j) {
    if (j is! Map || j['match_id'] == null) return null;
    String team(String side, String fallback) {
      final t = j['${side}_team'];
      final name = t is Map ? _str(t['name']) : '';
      return name.isEmpty ? fallback : name;
    }

    final league = j['league'];
    return MatchDetail(
      id: _int(j['match_id']),
      radiant: team('radiant', 'Radiant'),
      dire: team('dire', 'Dire'),
      radiantWin: j['radiant_win'] == true,
      duration: Duration(seconds: _int(j['duration'])),
      start: _time(j['start_time']),
      radiantScore: _int(j['radiant_score']),
      direScore: _int(j['dire_score']),
      league: league is Map && _str(league['name']).isNotEmpty ? _str(league['name']) : null,
      draft: [
        for (final p in (j['picks_bans'] as List?) ?? const [])
          if (p is Map)
            DraftPick(
              heroId: _int(p['hero_id']),
              isPick: p['is_pick'] == true,
              radiant: _int(p['team']) == 0,
              order: _int(p['order']),
            ),
      ]..sort((a, b) => a.order.compareTo(b.order)),
      players: [
        for (final p in (j['players'] as List?) ?? const [])
          if (p is Map)
            MatchPlayer(
              name: [_str(p['name']), _str(p['personaname'])].firstWhere((s) => s.isNotEmpty, orElse: () => 'Anonymous'),
              radiant: p['isRadiant'] == true || (p['isRadiant'] == null && _int(p['player_slot']) < 128),
              heroId: _int(p['hero_id']),
              kills: _int(p['kills']),
              deaths: _int(p['deaths']),
              assists: _int(p['assists']),
              netWorth: _int(p['net_worth']),
              gpm: _int(p['gold_per_min']),
              xpm: _int(p['xp_per_min']),
              lastHits: _int(p['last_hits']),
              denies: _int(p['denies']),
              level: _int(p['level']),
              items: [for (var i = 0; i < 6; i++) _int(p['item_$i'])],
              neutral: _int(p['item_neutral']),
            ),
      ],
    );
  }
}

/// What the pro matches page shows.
class ProSnapshot {
  ProSnapshot({required this.matches, required this.live, required this.fetched});
  final List<ProMatch> matches;
  final List<LiveGame> live;

  /// When this came from OpenDota.
  final DateTime fetched;

  late final List<ProLeague> leagues = groupMatches(matches);
}

/// Loads and caches pro matches. Results are saved to disk so the page
/// still shows the last ones offline; live games are never saved, they'd
/// be stale.
class ProFeed {
  /// [client] and [cacheFile] are for tests.
  ProFeed({http.Client? client, this.cacheFile}) : _client = client ?? http.Client();

  final http.Client _client;
  final Future<File?> Function()? cacheFile;

  /// The one the app uses (tests swap it). Results are saved as
  /// pro_matches.json in the app support folder.
  static ProFeed instance = ProFeed(
    cacheFile: () async => File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}pro_matches.json'),
  );

  /// Asking more often than this returns what Tome already has.
  static const minInterval = Duration(minutes: 1);

  ProSnapshot? _snapshot;
  Future<ProSnapshot?>? _loading;
  final _details = <int, MatchDetail>{};

  ProSnapshot? get current => _snapshot;

  /// The newest matches: from OpenDota when the last fetch is older than
  /// [minInterval] (or [force]), else the copy in memory. Offline, the
  /// saved copy (with no live games). Null when there's nothing at all.
  Future<ProSnapshot?> load({bool force = false}) {
    final s = _snapshot;
    if (!force && s != null && DateTime.now().difference(s.fetched) < minInterval) return Future.value(s);
    return _loading ??= _fetch().whenComplete(() => _loading = null);
  }

  /// True when the last [load] couldn't reach OpenDota.
  bool offline = false;

  Future<ProSnapshot?> _fetch() async {
    try {
      final (pro, live) = await (_getJson('$_api/proMatches'), _getJson('$_api/live').catchError((_) => null)).wait;
      if (pro is! List) throw const FormatException('proMatches');
      final matches = [for (final m in pro) ?ProMatch.fromJson(m)];
      final liveGames = [
        if (live is List)
          for (final g in live) ?LiveGame.fromJson(g),
      ];
      final shown = {for (final m in matches) m.id};
      liveGames.removeWhere((g) => shown.contains(g.matchId)); // finished meanwhile
      _snapshot = ProSnapshot(matches: matches, live: liveGames, fetched: DateTime.now());
      offline = false;
      await _save(_snapshot!);
      return _snapshot;
    } catch (_) {
      offline = true;
      return _snapshot ??= await _readSaved();
    }
  }

  Future<Object?> _getJson(String url) async {
    final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw HttpException('${res.statusCode}', uri: Uri.parse(url));
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// One match's draft and scoreboard; kept in memory once loaded (a
  /// finished match never changes). Null if OpenDota can't be reached.
  Future<MatchDetail?> match(int id) async {
    if (_details[id] case final d?) return d;
    try {
      final d = MatchDetail.fromJson(await _getJson('$_api/matches/$id'));
      if (d != null) _details[id] = d;
      return d;
    } catch (_) {
      return null;
    }
  }

  /// A match from the current results, for its page's header.
  ProMatch? matchById(int id) => _snapshot?.matches.where((m) => m.id == id).firstOrNull;

  Future<void> _save(ProSnapshot s) async {
    try {
      final f = await cacheFile?.call();
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({
        'fetched': s.fetched.toUtc().toIso8601String(),
        'matches': [for (final m in s.matches) m.toJson()],
      }));
    } catch (_) {}
  }

  Future<ProSnapshot?> _readSaved() async {
    try {
      final f = await cacheFile?.call();
      if (f == null || !await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map;
      return ProSnapshot(
        matches: [for (final m in j['matches'] as List) ?ProMatch.fromJson(m)],
        live: const [],
        fetched: DateTime.parse(j['fetched'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}
