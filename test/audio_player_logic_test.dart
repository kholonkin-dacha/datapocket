import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/services/music_volume_service.dart';
import 'package:datapocket/utils/audio_files.dart';

void main() {
  group('VolumeAccumulator', () {
    test('starts at the given percent (clamped to 0…100)', () {
      expect(VolumeAccumulator().percent, 100);
      expect(VolumeAccumulator(initialPercent: 150).percent, 100);
      expect(VolumeAccumulator(initialPercent: -10).percent, 0);
    });

    test('increases by the configured step', () {
      final acc = VolumeAccumulator(initialPercent: 50);
      expect(acc.increase(), 52);
      expect(acc.increase(), 54);
    });

    test('decreases by the configured step', () {
      final acc = VolumeAccumulator(initialPercent: 50);
      expect(acc.decrease(), 48);
      expect(acc.decrease(), 46);
    });

    test('clamps at 100 and 0', () {
      final acc = VolumeAccumulator(initialPercent: 99);
      expect(acc.increase(), 100);
      expect(acc.increase(), 100);

      acc.reset(1);
      expect(acc.decrease(), 0);
      expect(acc.decrease(), 0);
    });

    test('accumulates many small steps', () {
      final acc = VolumeAccumulator(initialPercent: 0);
      for (var i = 0; i < 10; i++) {
        acc.increase();
      }
      expect(acc.percent, 20);
    });
  });

  group('formatDuration', () {
    test('formats under an hour as mm:ss', () {
      expect(formatDuration(Duration.zero), '00:00');
      expect(formatDuration(const Duration(seconds: 5)), '00:05');
      expect(formatDuration(const Duration(seconds: 65)), '01:05');
      expect(formatDuration(const Duration(minutes: 12, seconds: 34)),
          '12:34');
    });

    test('formats an hour or more as h:mm:ss', () {
      expect(formatDuration(const Duration(hours: 1)), '1:00:00');
      expect(
        formatDuration(const Duration(hours: 1, minutes: 1, seconds: 1)),
        '1:01:01',
      );
    });

    test('clamps negative durations to zero', () {
      expect(formatDuration(const Duration(seconds: -30)), '00:00');
    });
  });

  group('isAudioFile', () {
    test('recognises supported extensions case-insensitively', () {
      expect(isAudioFile('/music/song.mp3'), isTrue);
      expect(isAudioFile('/music/SONG.MP3'), isTrue);
      expect(isAudioFile('/music/song.flac'), isTrue);
      expect(isAudioFile('C:\\music\\song.wav'), isTrue);
      expect(isAudioFile('/music/song.ogg'), isTrue);
      expect(isAudioFile('/music/song.m4a'), isTrue);
    });

    test('rejects other files and names without an extension', () {
      expect(isAudioFile('/docs/report.pdf'), isFalse);
      expect(isAudioFile('/music/cover.jpg'), isFalse);
      expect(isAudioFile('/music/README'), isFalse);
    });
  });

  group('audioTracksIn', () {
    test('keeps only audio files, in order, with derived titles', () {
      final tracks = audioTracksIn([
        '/music/one.mp3',
        '/music/cover.jpg',
        '/music/two.flac',
        '/music/README',
      ]);

      expect(tracks.length, 2);
      expect(tracks[0].path, '/music/one.mp3');
      expect(tracks[0].title, 'one');
      expect(tracks[1].path, '/music/two.flac');
      expect(tracks[1].title, 'two');
    });
  });
}
