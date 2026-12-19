import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/song_name_overrides.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('song_name_overrides');
    Hive.init(directory.path);
    await Hive.openBox('user');
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    await Hive.box('user').clear();
    reloadSongNameOverridesFromStorage();
  });

  test('rename stores chosen name and keeps the original', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Mein Name',
      artist: 'Mein Artist',
      currentTitle: 'Original (Official Video)',
      currentArtist: 'Original Artist',
    );

    expect(displaySongTitle('abc', 'Original (Official Video)'), 'Mein Name');
    expect(displaySongArtist('abc', 'Original Artist'), 'Mein Artist');
    expect(hasSongNameOverride('abc'), isTrue);
    // Persisted in Hive, not only in memory.
    final stored = Hive.box('user').get('songNameOverrides') as Map;
    expect((stored['abc'] as Map)['originalTitle'],
        'Original (Official Video)');
  });

  test('renaming twice does not lose the true original', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Erster Name',
      artist: 'Artist',
      currentTitle: 'Original',
      currentArtist: 'Original Artist',
    );
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Zweiter Name',
      artist: 'Artist',
      currentTitle: 'Erster Name',
      currentArtist: 'Artist',
    );

    final removed = await removeSongNameOverride('abc');
    expect(removed?['originalTitle'], 'Original');
    expect(displaySongTitle('abc', 'Original'), 'Original');
    expect(hasSongNameOverride('abc'), isFalse);
  });

  test('renaming back to the original removes the override', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Mein Name',
      artist: 'Mein Artist',
      currentTitle: 'Original',
      currentArtist: 'Original Artist',
    );
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Original',
      artist: 'Original Artist',
      currentTitle: 'Mein Name',
      currentArtist: 'Mein Artist',
    );

    expect(hasSongNameOverride('abc'), isFalse);
  });

  test('applySongNameOverride writes the chosen name into a song map',
      () async {
    await setSongNameOverride(
      ytid: 'local:xyz',
      title: 'Lokaler Name',
      artist: 'Lokaler Artist',
      currentTitle: 'datei.mp3',
      currentArtist: '',
    );

    final song = {'ytid': 'local:xyz', 'title': 'datei.mp3', 'artist': ''};
    applySongNameOverride(song);
    expect(song['title'], 'Lokaler Name');
    expect(song['artist'], 'Lokaler Artist');

    final other = {'ytid': 'nope', 'title': 'Bleibt', 'artist': 'Bleibt'};
    applySongNameOverride(other);
    expect(other['title'], 'Bleibt');
  });

  test('artist is optional: empty keeps the original artist', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Nur Titel',
      artist: '  ',
      currentTitle: 'Original',
      currentArtist: 'Original Artist',
    );

    expect(displaySongTitle('abc', 'Original'), 'Nur Titel');
    expect(displaySongArtist('abc', 'Original Artist'), 'Original Artist');
    expect(hasSongNameOverride('abc'), isTrue);
  });

  test('renaming with unknown artist works by title alone', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Mein Name',
      artist: '',
      currentTitle: 'datei.mp3',
      currentArtist: '',
    );

    expect(displaySongTitle('abc', 'datei.mp3'), 'Mein Name');
    expect(displaySongArtist('abc', ''), '');
  });

  test('original name helpers ignore the chosen name', () async {
    await setSongNameOverride(
      ytid: 'abc',
      title: 'Mein Name',
      artist: 'Mein Artist',
      currentTitle: 'Original',
      currentArtist: 'Original Artist',
    );

    // Even if the stored copy already carries the chosen name (queue,
    // propagated lists), lyrics/stats get the original back.
    expect(originalSongTitle('abc', 'Mein Name'), 'Original');
    expect(originalSongArtist('abc', 'Mein Artist'), 'Original Artist');
    final song = {'ytid': 'abc', 'title': 'Mein Name', 'artist': 'Mein Artist'};
    applyOriginalSongName(song);
    expect(song['title'], 'Original');
    expect(song['artist'], 'Original Artist');
    expect(originalSongTitle('nope', 'Fallback'), 'Fallback');
  });
}
