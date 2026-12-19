import 'package:flutter_test/flutter_test.dart';
import 'package:musify/utilities/sport_mode.dart';

void main() {
  group('isSportPlaybackStarted', () {
    test('old song still playing is not a sport start', () {
      expect(
        isSportPlaybackStarted(
          previousQueueSongIds: {1, 2},
          currentQueueSongId: 1,
          currentYtid: 'sport-song',
          sportYtids: {'sport-song'},
          hasActivePlayback: true,
        ),
        isFalse,
      );
    });

    test('new queue entry from the sport playlist, active: started', () {
      expect(
        isSportPlaybackStarted(
          previousQueueSongIds: {1, 2},
          currentQueueSongId: 3,
          currentYtid: 'sport-song',
          sportYtids: {'sport-song', 'other'},
          hasActivePlayback: true,
        ),
        isTrue,
      );
    });

    test('new entry but not playing/loading yet: not started', () {
      expect(
        isSportPlaybackStarted(
          previousQueueSongIds: {1},
          currentQueueSongId: 2,
          currentYtid: 'sport-song',
          sportYtids: {'sport-song'},
          hasActivePlayback: false,
        ),
        isFalse,
      );
    });

    test('active song outside the sport playlist: not started', () {
      expect(
        isSportPlaybackStarted(
          previousQueueSongIds: {1},
          currentQueueSongId: 2,
          currentYtid: 'manual-song',
          sportYtids: {'sport-song'},
          hasActivePlayback: true,
        ),
        isFalse,
      );
    });
  });
}
