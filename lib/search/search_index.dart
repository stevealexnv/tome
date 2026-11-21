// Instant, typo-tolerant search over heroes, items and abilities.
// Pure Dart: everything lives in memory, a query takes well under 5 ms.

import 'dart:math' as math;

import '../data/models.dart';

/// Common community names that the data itself doesn't contain.
const Map<String, List<String>> itemAliases = {
  'ultimate_scepter': ['aghs', 'aghanims', 'scepter'],
  'aghanims_shard': ['shard', 'aghs shard'],
  'cyclone': ['euls', 'eul'],
  'sphere': ['linkens', 'linken'],
  'sange_and_yasha': ['sny', 's&y'],
  'kaya_and_sange': ['kns', 'k&s'],
  'yasha_and_kaya': ['ynk', 'y&k'],
  'travel_boots': ['bots', 'boots of travel'],
  'travel_boots_2': ['bots 2'],
  'tpscroll': ['tp', 'teleport'],
  'flask': ['salve'],
  'magic_wand': ['wand'],
  'magic_stick': ['stick'],
  'invis_sword': ['sb'],
  'silver_edge': ['se'],
  'ethereal_blade': ['eb', 'eblade'],
  'greater_crit': ['daedalus', 'crit'],
  'lesser_crit': ['crystalys'],
  'bfury': ['battlefury', 'bf'],
  'vladmir': ['vlads', 'vladimir'],
  'smoke_of_deceit': ['smoke'],
  'ward_observer': ['obs', 'observer'],
  'ward_sentry': ['sentry', 'sentries'],
  'gem': ['gem of true sight'],
  'heart': ['heart of tarrasque'],
  'assault': ['ac', 'cuirass'],
  'monkey_king_bar': ['mkb'],
  'black_king_bar': ['bkb'],
  'blink': ['dagger'],
  'force_staff': ['force'],
  'hurricane_pike': ['pike'],
  'refresher': ['refresher orb'],
  'skadi': ['eye of skadi'],
  'desolator': ['deso'],
  'diffusal_blade': ['diffusal'],
  'mask_of_madness': ['mom'],
  'hand_of_midas': ['midas'],
  'power_treads': ['treads'],
  'phase_boots': ['phase'],
  'arcane_boots': ['arcanes'],
  'guardian_greaves': ['greaves'],
  'shivas_guard': ['shivas', 'shiva'],
  'manta': ['manta style'],
  'abyssal_blade': ['abyssal'],
  'basher': ['skull basher'],
  'harpoon': ['harpoon'],
  'octarine_core': ['octarine'],
  'aeon_disk': ['aeon'],
  'wind_waker': ['ww'],
  'gungir': ['gleipnir'],
};

class SearchEntry {
  SearchEntry({
    required this.ref,
    required this.name,
    required this.subtitle,
    required this.icon,
    required List<String> aliases,
    List<String> keywords = const [],
    this.kindBonus = 0,
  }) : _terms = [
          _Term(name, 0),
          for (final a in aliases) _Term(a, -20),
          for (final k in keywords) _Term(k, -150),
        ];

  final EntryRef ref;
  final String name;
  final String subtitle;
  final String? icon;
  final int kindBonus;
  final List<_Term> _terms;
}

class SearchResult {
  const SearchResult(this.entry, this.score);
  final SearchEntry entry;
  final int score;
}

class _Term {
  _Term(String text, this.penalty)
      : norm = normalize(text),
        compact = normalize(text).replaceAll(' ', '') {
    words = norm.split(' ').where((w) => w.isNotEmpty).toList();
    initials = words.map((w) => w[0]).join();
  }

  final String norm;
  final String compact;
  final int penalty;
  late final List<String> words;
  late final String initials;
}

/// Lowercase, apostrophes dropped, other punctuation turned into spaces.
/// "Nature's Prophet" -> "natures prophet", "Anti-Mage" -> "anti mage".
String normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"['’]"), '')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

class SearchIndex {
  SearchIndex(this.entries);

  final List<SearchEntry> entries;

  factory SearchIndex.fromGameData(GameData data) {
    final entries = <SearchEntry>[];

    for (final h in data.heroes.values) {
      entries.add(SearchEntry(
        ref: EntryRef(EntryKind.hero, h.key),
        name: h.name,
        subtitle: 'Hero · ${h.primaryAttrName} · ${h.attackType}',
        icon: h.icon,
        aliases: [...h.aliases, h.key.replaceAll('_', ' ')],
        keywords: h.roles,
        kindBonus: 30,
      ));
    }

    for (final i in data.items.values) {
      entries.add(SearchEntry(
        ref: EntryRef(EntryKind.item, i.key),
        name: i.name,
        subtitle: i.cost > 0 ? 'Item · ${i.cost} gold' : 'Item · neutral or special',
        icon: i.img,
        aliases: [...?itemAliases[i.key], i.key.replaceAll('_', ' ')],
        kindBonus: 20,
      ));
    }

    for (final a in data.abilities.values) {
      final hero = data.heroes[a.heroKey];
      final keywords = <String>[
        if (a.piercesSpellImmunity?.startsWith('Yes') ?? false) ...[
          'pierces bkb',
          'pierces spell immunity',
        ],
        if (a.dispellable == 'No') 'undispellable',
        if (a.isInnate) 'innate',
      ];
      entries.add(SearchEntry(
        ref: EntryRef(EntryKind.ability, a.key),
        name: a.name,
        subtitle: hero == null ? 'Ability' : 'Ability · ${hero.name}',
        icon: a.img,
        // "am blink" or "anti mage blink" finds Anti-Mage's Blink.
        aliases: [
          if (hero != null) '${hero.name} ${a.name}',
          if (hero != null)
            for (final al in hero.aliases) '$al ${a.name}',
        ],
        keywords: keywords,
      ));
    }

    return SearchIndex(entries);
  }

  List<SearchResult> search(String query, {int limit = 50}) {
    final q = normalize(query);
    if (q.isEmpty) return const [];
    final qCompact = q.replaceAll(' ', '');
    final qWords = q.split(' ');

    final results = <SearchResult>[];
    for (final e in entries) {
      var best = 0;
      for (final t in e._terms) {
        final s = _score(q, qCompact, qWords, t);
        if (s > 0 && s - t.penalty.abs() > best) best = s - t.penalty.abs();
      }
      if (best > 0) results.add(SearchResult(e, best + e.kindBonus));
    }

    results.sort((a, b) {
      final c = b.score.compareTo(a.score);
      if (c != 0) return c;
      final l = a.entry.name.length.compareTo(b.entry.name.length);
      return l != 0 ? l : a.entry.name.compareTo(b.entry.name);
    });
    return results.length > limit ? results.sublist(0, limit) : results;
  }

  static int _score(String q, String qc, List<String> qWords, _Term t) {
    if (t.compact.isEmpty) return 0;
    if (t.norm == q || t.compact == qc) return 1000;
    if (t.compact.startsWith(qc)) return 900 - math.min(t.compact.length - qc.length, 50);
    if (qWords.length == 1 && t.words.any((w) => w.startsWith(q))) return 760;
    if (qc.length >= 2 && t.initials.startsWith(qc)) return 720;
    if (qWords.length > 1 && _allWordsPrefix(qWords, t.words)) return 700;
    if (qc.length >= 3 && t.compact.contains(qc)) return 600;

    // Typo tolerance: compare against the start of the term.
    if (qc.length >= 4) {
      final head = t.compact.substring(0, math.min(t.compact.length, qc.length));
      final d = _editDistance(qc, head);
      if (d == 1) return 450;
      if (d == 2 && qc.length >= 7) return 380;
      for (final w in t.words) {
        if (w.length < 4) continue;
        final wh = w.substring(0, math.min(w.length, qc.length));
        if (_editDistance(qc, wh) == 1) return 420;
      }
    }

    if (qc.length >= 3) {
      final s = _subsequenceScore(qc, t.compact);
      if (s > 0) return s;
    }
    return 0;
  }

  static bool _allWordsPrefix(List<String> qWords, List<String> words) {
    var from = 0;
    for (final qw in qWords) {
      if (qw.isEmpty) continue;
      var found = false;
      for (var i = from; i < words.length; i++) {
        if (words[i].startsWith(qw)) {
          from = i + 1;
          found = true;
          break;
        }
      }
      if (!found) return false;
    }
    return true;
  }

  /// All query letters appear in order. Tighter matches score higher.
  static int _subsequenceScore(String q, String text) {
    var ti = 0, first = -1, last = 0;
    for (var qi = 0; qi < q.length; qi++) {
      final idx = text.indexOf(q[qi], ti);
      if (idx < 0) return 0;
      if (first < 0) first = idx;
      last = idx;
      ti = idx + 1;
    }
    final span = last - first + 1;
    if (span > q.length * 3) return 0; // too scattered to be meaningful
    return 300 + (100 * q.length ~/ span) - math.min(first, 40);
  }

  /// Optimal string alignment distance (Levenshtein + adjacent swaps).
  static int _editDistance(String a, String b) {
    final n = a.length, m = b.length;
    if ((n - m).abs() > 2) return 3;
    final d = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = 0; i <= n; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= m; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var v = math.min(math.min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + cost);
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
          v = math.min(v, d[i - 2][j - 2] + 1);
        }
        d[i][j] = v;
      }
    }
    return d[n][m];
  }
}
