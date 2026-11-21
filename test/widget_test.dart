// Search tests. Run with: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:tome/data/models.dart';
import 'package:tome/search/search_index.dart';

SearchEntry _entry(EntryKind kind, String key, String name,
        {List<String> aliases = const [], int bonus = 0}) =>
    SearchEntry(
      ref: EntryRef(kind, key),
      name: name,
      subtitle: '',
      icon: null,
      aliases: aliases,
      kindBonus: bonus,
    );

void main() {
  final index = SearchIndex([
    _entry(EntryKind.hero, 'antimage', 'Anti-Mage', aliases: ['am', 'antimage'], bonus: 30),
    _entry(EntryKind.hero, 'ancient_apparition', 'Ancient Apparition', bonus: 30),
    _entry(EntryKind.hero, 'furion', "Nature's Prophet", aliases: ['furion', 'np'], bonus: 30),
    _entry(EntryKind.item, 'black_king_bar', 'Black King Bar', aliases: ['bkb'], bonus: 20),
    _entry(EntryKind.item, 'blink', 'Blink Dagger', aliases: ['dagger'], bonus: 20),
    _entry(EntryKind.ability, 'antimage_blink', 'Blink', aliases: ['Anti-Mage Blink', 'am Blink']),
    _entry(EntryKind.ability, 'invoker_sun_strike', 'Sun Strike', aliases: ['Invoker Sun Strike']),
  ]);

  String top(String q) => index.search(q).first.entry.ref.key;

  test('normalize strips punctuation', () {
    expect(normalize("Nature's Prophet"), 'natures prophet');
    expect(normalize('Anti-Mage'), 'anti mage');
  });

  test('aliases and initials', () {
    expect(top('bkb'), 'black_king_bar');
    expect(top('aa'), 'ancient_apparition');
    expect(top('np'), 'furion');
  });

  test('names with and without spaces', () {
    expect(top('antimage'), 'antimage');
    expect(top('anti mage'), 'antimage');
    expect(top('sunstrike'), 'invoker_sun_strike');
    expect(top('natures prophet'), 'furion');
  });

  test('hero + ability queries', () {
    expect(top('am blink'), 'antimage_blink');
  });

  test('typos still find the right thing', () {
    expect(top('blnk dagger'), 'blink');
    expect(top('ancient aparition'), 'ancient_apparition');
  });

  test('empty query returns nothing', () {
    expect(index.search('   '), isEmpty);
  });
}
