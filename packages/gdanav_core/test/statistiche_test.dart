import 'package:gdanav_core/gdanav_core.dart';
import 'package:test/test.dart';

/// Le statistiche del viaggio mentre lo si fa. Dal campo: «statistiche di
/// viaggio così, aggiungendo i costi», «aggiungendo i km etc».
void main() {
  test('appena partiti: pochi metri, il cronometro, e le velocità a zero', () {
    const s = StatisticheViaggio(
      finQui: RiepilogoViaggio(destinazione: 'Nord', durata: Duration(seconds: 9), metri: 16, elettrica: true),
      restantiM: 448000,
    );
    expect(s.distanza, ('16', 'm'));
    expect(s.restante, ('448', 'km'));
    expect(s.durataOrologio, '00:00:09');
    expect(StatisticheViaggio.kmh(s.massimaKmh), '0');
    expect(s.mediaKmh, isNull, reason: 'in nove secondi una media non c\'è');
    expect(StatisticheViaggio.kmh(s.mediaKmh), '0');
    expect(s.quota, closeTo(0, 0.001));
    expect(s.costi, isEmpty);
    expect(s.euroTotale, isNull);
  });

  test('a metà viaggio con la termica: i km, le velocità e i costi fin qui', () {
    const s = StatisticheViaggio(
      finQui: RiepilogoViaggio(
        destinazione: 'Nord',
        durata: Duration(hours: 1, minutes: 12, seconds: 40),
        metri: 98400,
        elettrica: false,
        litri: 6.1,
        euroAlLitro: 1.80,
        pedaggio: CostoPedaggio(euro: 7.4, km: 80, classe: ClassePedaggio.a, stimato: true),
      ),
      restantiM: 98400,
      massimaKmh: 131.6,
      // Dodici minuti fermi all'area di servizio: la media è su strada.
      inMoto: Duration(hours: 1),
    );
    expect(s.distanza, ('98', 'km'));
    expect(s.durataOrologio, '01:12:40');
    expect(s.quota, closeTo(0.5, 0.001));
    expect(StatisticheViaggio.kmh(s.massimaKmh), '132');
    expect(StatisticheViaggio.kmh(s.mediaKmh), '98');
    expect(s.costi, [('Pedaggio', '~7,40 €'), ('Carburante', '~10,98 €'), ('Totale', '~18,38 €')]);
  });

  test('senza il tempo in movimento la media è su tutta la durata', () {
    const s = StatisticheViaggio(
      finQui: RiepilogoViaggio(destinazione: 'Nord', durata: Duration(minutes: 30), metri: 12400, elettrica: true),
      restantiM: 0,
    );
    expect(s.distanza, ('12,4', 'km'));
    expect(StatisticheViaggio.kmh(s.mediaKmh), '25');
    expect(s.quota, 1);
  });

  test('la media non passa mai la massima (il GPS ha taciuto per un pezzo)', () {
    const s = StatisticheViaggio(
      finQui: RiepilogoViaggio(destinazione: 'Nord', durata: Duration(minutes: 20), metri: 30000, elettrica: true),
      restantiM: 1000,
      massimaKmh: 128,
      // Dieci minuti contati su venti: i metri direbbero 180 all'ora.
      inMoto: Duration(minutes: 10),
    );
    expect(StatisticheViaggio.kmh(s.mediaKmh), '128');
  });

  test('con l\'elettrica: la batteria della partenza e le ricariche, una per una', () {
    const soste = [
      RicaricaInViaggio(dove: 'Colle Est', kwh: 30, euroStimati: 19.5, euroPagati: 21),
      RicaricaInViaggio(dove: 'Nord', kwh: 12, euroStimati: 7.8),
    ];
    final s = StatisticheViaggio(
      finQui: RiepilogoViaggio(
        destinazione: 'Nord',
        durata: const Duration(hours: 3),
        metri: 300000,
        elettrica: true,
        kwh: 52,
        consumoStimato: false,
        energia: const CostoDellEnergia(
          kwhDaCasa: 10,
          euroCasa: 1.5,
          origine: PrezzoDiPartenza.ricarica,
          kwhDalleSoste: 42,
          euroSoste: 28.8,
          sosteStimate: true,
        ),
        soste: soste,
        pedaggio: const CostoPedaggio(euro: 22.1, km: 280, classe: ClassePedaggio.a, stimato: false),
      ),
      restantiM: 148000,
      massimaKmh: 128,
      inMoto: const Duration(hours: 2, minutes: 30),
    );
    expect(s.costi, [
      ('Pedaggio', '22,10 €'),
      ('Energia alla partenza', '~1,50 €'),
      ('Ricarica · Colle Est', '21,00 €'),
      ('Ricarica · Nord', '~7,80 €'),
      ('Totale', '~52,40 €'),
    ]);
    expect(StatisticheViaggio.kmh(s.mediaKmh), '120');
  });

  test('una sosta senza prezzo suo ha lo stesso la sua riga: il totale torna', () {
    // «Nord» non ha tariffa né spesa scritta: nel conto sta al prezzo delle
    // opzioni, e nel dettaglio le tocca quello che resta delle soste.
    final s = StatisticheViaggio(
      finQui: RiepilogoViaggio(
        destinazione: 'Nord',
        durata: const Duration(hours: 3),
        metri: 300000,
        elettrica: true,
        kwh: 52,
        consumoStimato: false,
        energia: const CostoDellEnergia(
          kwhDaCasa: 10,
          euroCasa: 1.5,
          origine: PrezzoDiPartenza.ricarica,
          kwhDalleSoste: 42,
          euroSoste: 27,
          sosteStimate: true,
        ),
        soste: const [
          RicaricaInViaggio(dove: 'Colle Est', kwh: 30, euroPagati: 21),
          RicaricaInViaggio(dove: 'Nord', kwh: 12),
        ],
      ),
      restantiM: 148000,
    );
    expect(s.costi, [
      ('Energia alla partenza', '~1,50 €'),
      ('Ricarica · Colle Est', '21,00 €'),
      ('Ricarica · Nord', '~6,00 €'),
      ('Totale', '~28,50 €'),
    ]);
  });
}
