import 'package:flutter_test/flutter_test.dart';
import 'package:musify/services/song_name_overrides.dart';
import 'package:musify/utilities/song_filtering.dart';

void main() {
  tearDown(() => songNameOverrides.value = {});

  test('renamed song matches displayed and original name', () {
    songNameOverrides.value = {
      '1': {
        'title': 'Mein Name',
        'artist': 'Mein Artist',
        'originalTitle': 'Original (Official Video)',
        'originalArtist': 'Original Artist',
      },
    };
    final songs = [
      {'ytid': '1', 'title': 'Original (Official Video)', 'artist': 'x'},
      {'ytid': '2', 'title': 'Anderer Song', 'artist': 'y'},
    ];

    expect(filterSongsByQuery(songs, 'mein name').single['ytid'], '1');
    expect(filterSongsByQuery(songs, 'mein artist').single['ytid'], '1');
    expect(filterSongsByQuery(songs, 'original').single['ytid'], '1');
    expect(filterSongsByQuery(songs, 'anderer').single['ytid'], '2');
    expect(filterSongsByQuery(songs, '  '), songs);
  });
}
