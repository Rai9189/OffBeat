import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/romanizer.dart';

void main() {
  test('romaji lyrics are recognised', () {
    expect(
      looksLikeRomaji(const [
        'Tsubuyaita kotoba ga genjitsu ni naru you ni',
        'Negai tsuzukeru nara nan demo dekiru sa',
        'Tatakai no kazu dake sono chikara te ni ireru',
        'Nando datte tachiagare',
        'Asai nemuri sameta you ni kizuku',
        'Michi no tsuyosa hashiri nagara sagashiateru',
        "Saigo no kirifuda, kitto issho ni shin'ya made",
      ]),
      isTrue,
    );
  });

  test('English lyrics are not romaji', () {
    expect(
      looksLikeRomaji(const [
        'I walked along the river when the night was cold',
        'And every light was fading on the road back home',
        'You told me that tomorrow we would make it right',
        'So hold on to the morning and the stars tonight',
      ]),
      isFalse,
    );
  });

  test('a few words are not enough to tell', () {
    expect(looksLikeRomaji(const ['Sayonara', 'Arigatou']), isFalse);
  });

  test('lyrics already in Japanese are not romaji', () {
    expect(
      looksLikeRomaji([
        for (var i = 0; i < 10; i++) 'negai tsuzukeru nara 願い続けるなら',
      ]),
      isFalse,
    );
  });
}
