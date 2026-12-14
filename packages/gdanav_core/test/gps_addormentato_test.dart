import 'package:gdanav_core/gdanav_core.dart';
import 'package:test/test.dart';

/* «Segna che sto ancora alla rotonda ma sono fermo nella strada che dovevo
 * girare, nel traffico.» A passo d'uomo il GPS del telefono ripete il punto
 * di quando ha rallentato; il tachimetro dell'auto dice la strada fatta.
 * Punti inventati. */
void main() {
  final t0 = DateTime.utc(2026, 3, 3, 9);
  DateTime fra(double s) => t0.add(Duration(milliseconds: (s * 1000).round()));
  const qui = Punto(41.2, 14.1);
  // Trenta centimetri più in là: lo stesso punto. Tre metri: un altro.
  const quasiQui = Punto(41.2000027, 14.1);
  const altrove = Punto(41.200027, 14.1);

  test('lo stesso punto mentre l\'auto fa strada: dopo cinque metri è vecchio', () {
    final g = GpsAddormentato();
    g.tachimetro(1.5, fra(0));
    expect(g.dorme(qui), isFalse, reason: 'la prima volta è un punto nuovo');
    expect(g.puntoNuovo, isTrue);
    for (var s = 1; s <= 3; s++) {
      g.tachimetro(1.5, fra(s.toDouble()));
      expect(g.dorme(s.isEven ? quasiQui : qui), isFalse, reason: 'a ${1.5 * s} m non ancora');
      expect(g.puntoNuovo, isFalse);
    }
    g.tachimetro(1.5, fra(4));
    expect(g.stradaDallAncora, closeTo(6, 1e-9));
    expect(g.dorme(qui), isTrue, reason: 'sei metri fatti, lo stesso punto');
    // Ferma: il tachimetro a zero, lo stesso punto. Resta vecchio: l'auto è sei metri più in là.
    g.tachimetro(0, fra(5));
    g.tachimetro(0, fra(30));
    expect(g.dorme(qui), isTrue);
    expect(g.stradaDallAncora, closeTo(7.5, 1e-9));
  });

  test('il GPS si sveglia: un punto nuovo non dorme, e da lì si riconta', () {
    final g = GpsAddormentato();
    g.dorme(qui);
    for (var s = 0; s <= 10; s++) {
      g.tachimetro(2, fra(s.toDouble()));
    }
    expect(g.dorme(qui), isTrue);
    expect(g.dorme(altrove), isFalse);
    expect(g.puntoNuovo, isTrue);
    expect(g.stradaDallAncora, 0);
    g.tachimetro(2, fra(11));
    expect(g.dorme(altrove), isFalse, reason: 'due metri soltanto');
  });

  test('al semaforo: l\'auto ferma e lo stesso punto, anche per minuti, è dove si è', () {
    final g = GpsAddormentato();
    g.tachimetro(6, fra(0));
    g.dorme(qui);
    // L'ultimo metro e mezzo prima di fermarsi.
    g.tachimetro(0, fra(0.25));
    for (var s = 1; s <= 180; s++) {
      g.tachimetro(0, fra(s.toDouble()));
      expect(g.dorme(qui), isFalse, reason: 'secondo $s');
    }
  });

  test('senza tachimetro, o col tachimetro che tace, non si conta strada', () {
    final g = GpsAddormentato();
    g.dorme(qui);
    for (var s = 1; s <= 60; s++) {
      expect(g.dorme(qui), isFalse);
    }
    // Una velocità, poi venti secondi di silenzio: in mezzo non si sa.
    g.tachimetro(10, fra(0));
    g.tachimetro(10, fra(20));
    expect(g.stradaDallAncora, 0);
    expect(g.dorme(qui), isFalse);
    // Il tachimetro dice che tace (`null`): fin lì conta, da lì no.
    g.tachimetro(null, fra(21));
    expect(g.stradaDallAncora, closeTo(10, 1e-9));
    g.tachimetro(10, fra(22));
    expect(g.stradaDallAncora, closeTo(10, 1e-9), reason: 'nel secondo di silenzio non si sa');
    g.tachimetro(10, fra(23));
    expect(g.stradaDallAncora, closeTo(20, 1e-9));
  });

  test('dimenticato, il punto di prima è di nuovo un punto nuovo', () {
    final g = GpsAddormentato();
    g.dorme(qui);
    for (var s = 0; s <= 10; s++) {
      g.tachimetro(2, fra(s.toDouble()));
    }
    expect(g.dorme(qui), isTrue);
    g.dimentica();
    expect(g.dorme(qui), isFalse);
    expect(g.puntoNuovo, isTrue);
  });

  group('la stima col tachimetro dell\'auto', () {
    test('a passo d\'uomo va avanti solo se la velocità è del tachimetro, e finché parla', () {
      final s = StimaSenzaGps();
      // Col GPS soltanto: a 1 m/s non si stima (da fermi il GPS dice qualche decimo).
      s.lettura(metri: 100, alle: fra(0), velocitaMs: 1);
      expect(s.stima(fra(5)), isFalse);
      expect(s.metri(fra(5)), 100);
      // Col tachimetro sì.
      s.lettura(metri: 100, alle: fra(0), velocitaMs: 1, dalTachimetro: true);
      expect(s.stima(fra(5)), isTrue);
      expect(s.metri(fra(5)), closeTo(105, 1e-9));
      // Il tachimetro dice zero: ferma.
      s.tachimetro(0, fra(5));
      expect(s.stima(fra(9)), isFalse);
      expect(s.metri(fra(9)), closeTo(105, 1e-9));
      // Riparte piano.
      s.tachimetro(0.8, fra(9));
      expect(s.stima(fra(14)), isTrue);
      expect(s.metri(fra(14)), closeTo(109, 1e-9));
      // Il tachimetro tace: la velocità che resta è vecchia, a passo d'uomo non ci si fida.
      s.tachimetroTace();
      expect(s.stima(fra(15)), isFalse);
      // Sotto 0,3 m/s nemmeno col tachimetro.
      s.tachimetro(0.2, fra(15));
      expect(s.stima(fra(16)), isFalse);
    });

    test('quando il GPS dorme la stima riparte subito da dove dice il tachimetro', () {
      final s = StimaSenzaGps();
      s.lettura(metri: 100, alle: fra(0), velocitaMs: 0, dalTachimetro: true);
      s.riparti(metri: 106, alle: fra(4), velocitaMs: 1.5);
      expect(s.stima(fra(4)), isTrue, reason: 'senza aspettare i due secondi');
      expect(s.metri(fra(4)), 106);
      expect(s.metri(fra(8)), closeTo(112, 1e-9));
      // E come ogni stima finisce: tre minuti dall'ultima lettura buona.
      expect(s.persa(fra(4 + 179)), isTrue);
    });
  });
}
