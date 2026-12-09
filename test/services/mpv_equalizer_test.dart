import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/mpv_equalizer.dart';

void main() {
  group('equalizerFilter', () {
    test('is empty when every band is flat', () {
      expect(equalizerFilter([0, 0, 0, 0, 0]), '');
      expect(equalizerFilter([]), '');
    });

    test('converts to planar first, skips flat bands, labels the levels', () {
      expect(
        equalizerFilter([300, 0, -250, 0, 0]),
        '@offbeat-eq-300_0_m250_0_0-f:format=format=floatp,'
        '@offbeat-eq-300_0_m250_0_0:lavfi=['
        'equalizer=f=60:t=o:w=2:g=3.00,'
        'equalizer=f=910:t=o:w=2:g=-2.50]',
      );
    });

    test('presets have one level per band', () {
      expect(
        MpvEqualizer.presetLevels,
        hasLength(MpvEqualizer.presetNames.length),
      );
      for (final levels in MpvEqualizer.presetLevels) {
        expect(levels, hasLength(MpvEqualizer.frequencies.length));
      }
    });
  });

  group('withEqualizer', () {
    final eq = equalizerFilter([300, 0, 0, 0, 0]);
    final other = equalizerFilter([0, 0, 0, 0, 600]);
    const tempo = 'scaletempo=scale=%10%1.00000000';
    // How mpv hands our filter back: labels kept, lavfi rewritten.
    final eqAsMpvShowsIt = eq.replaceFirst(
      'lavfi=[equalizer=f=60:t=o:w=2:g=3.00]',
      'lavfi=graph=%30%equalizer=f=60:t=o:w=2:g=3.00',
    );

    test('adds it to an empty chain', () => expect(withEqualizer('', eq), eq));

    test('adds it after what media_kit set (speed and pitch)', () {
      expect(withEqualizer(tempo, eq), '$tempo,$eq');
    });

    test('leaves a chain alone that already has it, as mpv shows it', () {
      expect(
        withEqualizer('$tempo,$eqAsMpvShowsIt', eq),
        '$tempo,$eqAsMpvShowsIt',
      );
      expect(withEqualizer(eqAsMpvShowsIt, eq), eqAsMpvShowsIt);
    });

    test('swaps an old one for the new one', () {
      expect(withEqualizer('$tempo,$eqAsMpvShowsIt', other), '$tempo,$other');
    });

    test('takes it out when flat', () {
      expect(withEqualizer('$tempo,$eqAsMpvShowsIt', ''), tempo);
      expect(withEqualizer(eqAsMpvShowsIt, ''), '');
      expect(withEqualizer(tempo, ''), tempo);
    });
  });
}
