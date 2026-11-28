import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/pro_matches.dart';
import 'detail_view.dart' show OpenRef;
import 'theme.dart';
import 'widgets.dart';



const _radiant = TomeColors.agility;
const _dire = TomeColors.strength;

/// "5 min ago", "3 h ago", "2 days ago".
String ago(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
}

/// "39:38", or "1:02:05" for long games.
String clock(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '${d.inMinutes}:$s';
}

/// "13.6k", "481".
String _k(int n) => n.abs() >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';

/// Loads [ProFeed.instance] and refreshes it every minute while shown.
mixin _Feed<T extends StatefulWidget> on State<T> {
  ProSnapshot? snapshot;
  bool loading = true;
  Timer? _timer;

  ProFeed get feed => ProFeed.instance;

  @override
  void initState() {
    super.initState();
    snapshot = feed.current;
    refresh();
    _timer = Timer.periodic(ProFeed.minInterval, (_) => refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> refresh({bool force = false}) async {
    if (mounted) setState(() => loading = true);
    final s = await feed.load(force: force);
    if (!mounted) return;
    setState(() {
      snapshot = s;
      loading = false;
    });
  }
}

/// Pro matches: games live now and recent results by tournament. [leagueId]
/// null shows every tournament (a few series each), else one in full.
class ProOverview extends StatefulWidget {
  const ProOverview({super.key, required this.data, required this.onOpen, this.leagueId});

  final GameData data;
  final OpenRef onOpen;
  final int? leagueId;

  @override
  State<ProOverview> createState() => _ProOverviewState();
}

class _ProOverviewState extends State<ProOverview> with _Feed {
  static const _seriesPerLeague = 4;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = snapshot;
    final one = widget.leagueId;
    final leagues = [
      for (final l in s?.leagues ?? const <ProLeague>[])
        if (one == null || l.id == one) l,
    ];
    final live = [
      for (final g in s?.live ?? const <LiveGame>[])
        if (one == null || g.leagueId == one) g,
    ];
    final names = {for (final l in s?.leagues ?? const <ProLeague>[]) l.id: l.name};
    final title = one == null ? 'Pro matches' : (names[one] ?? 'Tournament');

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(title, style: t.headlineSmall)),
        if (loading)
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        else
          IconButton(
            tooltip: 'Refresh',
            iconSize: 20,
            onPressed: () => refresh(force: true),
            icon: const Icon(Icons.refresh),
          ),
      ]),
      const SizedBox(height: 2),
      Text(
        s == null
            ? (loading ? 'Loading from OpenDota…' : "Couldn't reach OpenDota. Check your connection and try again.")
            : feed.offline
                ? 'Offline: results as of ${ago(s.fetched)}. Live games need a connection.'
                : 'From OpenDota · updated ${ago(s.fetched)}',
        style: t.bodySmall,
      ),
      if (live.isNotEmpty) ...[
        const SectionTitle('Live now'),
        for (final g in live) _LiveCard(game: g, league: names[g.leagueId], data: widget.data, onOpen: widget.onOpen),
        Text('Spectator games run ${clock(live.first.delay)} behind.', style: t.bodySmall),
      ],
      if (s != null) ...[
        SectionTitle(one == null ? 'Recent results' : 'Results'),
        if (leagues.isEmpty) Text('No recent games.', style: t.bodySmall),
        for (final l in leagues)
          _LeagueBlock(
            league: l,
            limit: one == null ? _seriesPerLeague : null,
            onOpen: widget.onOpen,
          ),
      ],
    ]);
  }
}

class _LeagueBlock extends StatelessWidget {
  const _LeagueBlock({required this.league, required this.limit, required this.onOpen});

  final ProLeague league;
  final int? limit;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final shown = limit == null ? league.series : league.series.take(limit!).toList();
    final more = league.series.length - shown.length;
    final openLeague = limit == null ? null : () => onOpen(EntryRef(EntryKind.pro, '${league.id}'));
    return InfoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: openLeague,
          child: Row(children: [
            Expanded(child: Text(league.name, style: t.titleMedium)),
            Text('${league.gameCount} games · ${ago(league.latest)}', style: t.bodySmall),
          ]),
        ),
        const SizedBox(height: 6),
        for (final s in shown) _SeriesTile(series: s, onOpen: onOpen),
        if (more > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: openLeague, child: Text('All ${league.series.length} series')),
          ),
      ]),
    );
  }
}

class _SeriesTile extends StatelessWidget {
  const _SeriesTile({required this.series, required this.onOpen});
  final ProSeries series;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final a = series.teamA, b = series.teamB;
    final wa = series.winsOf(a), wb = series.winsOf(b);
    TextStyle team(bool won) => TextStyle(
          fontSize: 14,
          fontWeight: won ? FontWeight.w700 : FontWeight.w500,
          color: won ? TomeColors.text : TomeColors.textMuted,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(child: Text(a, style: team(wa > wb), overflow: TextOverflow.ellipsis)),
          Text('  $wa – $wb  ', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          Flexible(child: Text(b, style: team(wb > wa), overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 10),
          Text(
            [
              ?series.format,
              if (!series.finished) 'in progress',
              ago(series.last.start),
            ].join(' · '),
            style: t.bodySmall,
          ),
        ]),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final (i, g) in series.games.indexed)
            Pill(
              'Game ${i + 1}: ${g.winner} · ${clock(g.duration)}',
              color: g.winner == a ? _radiant : TomeColors.mana,
              onTap: () => onOpen(EntryRef(EntryKind.match, '${g.id}')),
            ),
        ]),
      ]),
    );
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.game, required this.league, required this.data, required this.onOpen});
  final LiveGame game;
  final String? league;
  final GameData data;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final g = game;
    final lead = g.radiantLead;
    return InfoCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Pill('LIVE', color: TomeColors.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(league ?? 'League game', style: t.bodySmall, overflow: TextOverflow.ellipsis)),
          Text('${g.gameTime > Duration.zero ? clock(g.gameTime) : 'Draft or pre-game'} · ${g.spectators} watching',
              style: t.bodySmall),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(g.radiant, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _radiant))),
          Text('${g.radiantScore} – ${g.direScore}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Expanded(
            child: Text(g.dire,
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _dire)),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _HeroRow(ids: g.radiantHeroes, data: data, onOpen: onOpen),
          Expanded(
            child: Text(
              lead == 0 ? 'Even' : '${lead > 0 ? g.radiant : g.dire} +${_k(lead.abs())} gold',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: lead >= 0 ? _radiant : _dire, fontWeight: FontWeight.w600),
            ),
          ),
          _HeroRow(ids: g.direHeroes, data: data, onOpen: onOpen),
        ]),
      ]),
    );
  }
}

class _HeroRow extends StatelessWidget {
  const _HeroRow({required this.ids, required this.data, required this.onOpen});
  final List<int> ids;
  final GameData data;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final id in ids)
          if (data.heroesById[id] case final h?)
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Tooltip(
                message: h.name,
                child: InkWell(
                  onTap: () => onOpen(EntryRef(EntryKind.hero, h.key)),
                  child: GameImage(h.icon, width: 24, height: 24, radius: 4),
                ),
              ),
            ),
      ]);
}

/// One pro match: result, draft and scoreboard.
class MatchView extends StatefulWidget {
  const MatchView({super.key, required this.matchId, required this.data, required this.onOpen});
  final int matchId;
  final GameData data;
  final OpenRef onOpen;

  @override
  State<MatchView> createState() => _MatchViewState();
}

class _MatchViewState extends State<MatchView> {
  MatchDetail? _detail;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final d = await ProFeed.instance.match(widget.matchId);
    if (!mounted) return;
    setState(() {
      _detail = d;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = _detail;
    final m = ProFeed.instance.matchById(widget.matchId);
    final radiant = d?.radiant ?? m?.radiant ?? 'Radiant';
    final dire = d?.dire ?? m?.dire ?? 'Dire';
    final radiantWin = d?.radiantWin ?? m?.radiantWin;
    final league = d?.league ?? m?.league;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (league != null) Text(league, style: t.bodySmall),
      const SizedBox(height: 4),
      Row(children: [
        Flexible(child: Text(radiant, style: t.headlineSmall?.copyWith(color: _radiant))),
        Text('  vs  ', style: t.bodySmall),
        Flexible(child: Text(dire, style: t.headlineSmall?.copyWith(color: _dire))),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, children: [
        if (radiantWin != null) Pill('${radiantWin ? radiant : dire} won', color: radiantWin ? _radiant : _dire),
        if (d != null || m != null) ...[
          Pill('Kills ${d?.radiantScore ?? m!.radiantScore} – ${d?.direScore ?? m!.direScore}'),
          Pill('Duration ${clock(d?.duration ?? m!.duration)}',
              leading: const Icon(Icons.schedule, size: 13, color: TomeColors.textMuted)),
          Pill(ago(d?.start ?? m!.start)),
        ],
        Pill('Match ${widget.matchId}'),
      ]),
      if (d == null)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: _loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Row(children: [
                  Text("Couldn't load the draft and scoreboard from OpenDota.", style: t.bodySmall),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ]),
        )
      else ...[
        if (d.draft.isNotEmpty) ...[
          const SectionTitle('Draft'),
          _Draft(draft: d.draft, data: widget.data, onOpen: widget.onOpen, radiant: radiant, dire: dire),
        ],
        for (final side in [true, false])
          if (d.players.any((p) => p.radiant == side)) ...[
            SectionTitle(side ? radiant : dire),
            _Scoreboard(
              players: [for (final p in d.players) if (p.radiant == side) p],
              data: widget.data,
              onOpen: widget.onOpen,
            ),
          ],
      ],
    ]);
  }
}

class _Draft extends StatelessWidget {
  const _Draft({required this.draft, required this.data, required this.onOpen, required this.radiant, required this.dire});
  final List<DraftPick> draft;
  final GameData data;
  final OpenRef onOpen;
  final String radiant, dire;

  @override
  Widget build(BuildContext context) {
    Widget side(bool isRadiant) {
      final picks = draft.where((p) => p.radiant == isRadiant);
      return Row(children: [
        SizedBox(
          width: 90,
          child: Text(isRadiant ? radiant : dire,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: isRadiant ? _radiant : _dire)),
        ),
        Expanded(
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final p in picks)
              if (data.heroesById[p.heroId] case final h?)
                Tooltip(
                  message: '${p.isPick ? 'Pick' : 'Ban'} ${p.order + 1}: ${h.name}',
                  child: InkWell(
                    onTap: () => onOpen(EntryRef(EntryKind.hero, h.key)),
                    child: Opacity(
                      opacity: p.isPick ? 1 : 0.35,
                      child: GameImage(h.img, width: p.isPick ? 56 : 40, height: p.isPick ? 32 : 23, radius: 4),
                    ),
                  ),
                ),
          ]),
        ),
      ]);
    }

    return Column(children: [
      side(true),
      const SizedBox(height: 6),
      side(false),
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: Text('Faded: bans. Hover for the draft order.', style: Theme.of(context).textTheme.bodySmall),
      ),
    ]);
  }
}

class _Scoreboard extends StatelessWidget {
  const _Scoreboard({required this.players, required this.data, required this.onOpen});
  final List<MatchPlayer> players;
  final GameData data;
  final OpenRef onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const num = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600);
    Widget cell(String s, double w, {TextStyle style = num}) =>
        SizedBox(width: w, child: Text(s, style: style, textAlign: TextAlign.right));

    Widget item(int id, {double w = 30}) {
      final i = data.itemsById[id];
      if (i == null) return SizedBox(width: w + 2);
      return Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Tooltip(
          message: i.name,
          child: InkWell(
            onTap: () => onOpen(EntryRef(EntryKind.item, i.key)),
            child: GameImage(i.img, width: w, height: 22, radius: 3),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SizedBox(width: 200),
          cell('Lvl', 34, style: t.bodySmall!),
          cell('K / D / A', 84, style: t.bodySmall!),
          cell('LH / DN', 70, style: t.bodySmall!),
          cell('Net worth', 72, style: t.bodySmall!),
          cell('GPM / XPM', 86, style: t.bodySmall!),
          const SizedBox(width: 16),
          Text('Items', style: t.bodySmall),
        ]),
        for (final p in players)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              SizedBox(
                width: 200,
                child: Row(children: [
                  if (data.heroesById[p.heroId] case final h?)
                    Tooltip(
                      message: h.name,
                      child: InkWell(
                        onTap: () => onOpen(EntryRef(EntryKind.hero, h.key)),
                        child: GameImage(h.img, width: 46, height: 26, radius: 4),
                      ),
                    )
                  else
                    const SizedBox(width: 46),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p.name, overflow: TextOverflow.ellipsis, style: num)),
                ]),
              ),
              cell('${p.level}', 34),
              cell('${p.kills} / ${p.deaths} / ${p.assists}', 84),
              cell('${p.lastHits} / ${p.denies}', 70),
              cell(_k(p.netWorth), 72, style: num.copyWith(color: TomeColors.gold)),
              cell('${p.gpm} / ${p.xpm}', 86),
              const SizedBox(width: 16),
              for (final id in p.items) item(id),
              const SizedBox(width: 6),
              item(p.neutral, w: 22),
            ]),
          ),
      ]),
    );
  }
}
