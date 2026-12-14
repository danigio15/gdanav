import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/sorgenti/sorgente_gdahome.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// Una strada dritta verso nord di [km] che parte da [da] (punti inventati).
PercorsoCalcolato dritta(Punto da, int km) {
  final punti = [for (var i = 0; i <= km; i++) Punto(da.lat + i * 0.009, da.lon)];
  final linea = Linea(punti);
  return PercorsoCalcolato(
    punti: punti,
    tratti: [
      for (var i = 1; i < punti.length; i++)
        Tratto(lunghezzaM: linea.cumulate[i] - linea.cumulate[i - 1], velocitaKmh: 50),
    ],
    manovre: const [],
  );
}

/* Dal campo, in coda a una rotonda: «segna che sto ancora alla rotonda ma
 * sono fermo nella strada che dovevo girare, nel traffico». A passo d'uomo il
 * GPS del telefono ripete il punto di quando ha rallentato; l'auto, col suo
 * tachimetro, dice quanta strada fa. */
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({Ambiente a, SorgenteGdahome casa, Linea linea, DateTime Function() ora})> parti(WidgetTester tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final ora = tester.binding.clock.now;
    final casa = SorgenteGdahome();
    final a = await ambiente(
      tester,
      km: 20,
      orologioGuida: ora,
      gdahome: casa,
      costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
        percorsi: (t) async => dritta(t.first, 20),
        colonnine: ColonnineFinte(),
        profilo: profilo,
        preferenze: preferenze,
      ),
    );
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(90);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.18, 12))));
    await tester.pumpAndSettle();
    a.guida.avvia();
    await tester.pump();
    final linea = Linea((a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti);
    return (a: a, casa: casa, linea: linea, ora: ora);
  }

  testWidgets('in coda a passo d\'uomo il GPS ripete lo stesso punto: si va avanti coi metri del tachimetro', (
    tester,
  ) async {
    final (:a, :casa, :linea, :ora) = await parti(tester);
    var metri = 1000.0;
    // Il cruscotto dell'auto dice la velocità (qui dalla casa, come da Android Auto).
    Future<void> tachimetro(double ms) async {
      casa.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 90, velocitaKmh: ms * 3.6));
      await tester.pump();
    }

    Future<void> gps(double a_, double v) async {
      final p = _a(linea, a_);
      a.posizioni.add(PuntoInMoto(p.lat, p.lon, rotta: 0, velocitaMs: v, alle: ora(), precisioneM: 6));
      await tester.pump();
    }

    await tachimetro(8);
    expect(a.auto.velocitaAuto(), closeTo(28.8, 0.01), reason: 'la prova ha il tachimetro');
    // Cinque secondi a trenta all'ora, col GPS sveglio.
    for (var i = 0; i < 5; i++) {
      await tachimetro(8);
      await gps(metri, 8);
      await tester.pump(const Duration(seconds: 1));
      metri += 8;
    }
    // La coda: mezzo minuto a passo d'uomo (1,5 m/s). Il GPS dice sempre il
    // punto di quando si è rallentato.
    final fermo = metri;
    await gps(fermo, 0);
    for (var i = 0; i < 30; i++) {
      await tachimetro(1.5);
      await tester.pump(const Duration(seconds: 1));
      metri += 1.5;
      await gps(fermo, 0);
    }
    await tester.pump(const Duration(seconds: 1));
    final inCoda = a.guida.avanzamento!.percorsiM;
    expect(metri - fermo, closeTo(45, 0.1));
    expect(a.guida.gpsAddormentato, isTrue);
    expect(
      (inCoda - metri).abs(),
      lessThan(2.5),
      reason: 'l\'auto è a $metri m, la guida a $inCoda (il GPS dice $fermo)',
    );
    expect(a.guida.avanzamento!.posizioneSulPercorso, isNotNull);

    // Ferma nel traffico: il tachimetro dice zero, il GPS ripete ancora il
    // punto vecchio. Né avanti da sola, né indietro a quel punto.
    for (var i = 0; i < 20; i++) {
      await tachimetro(0);
      await tester.pump(const Duration(seconds: 1));
      await gps(fermo, 0);
    }
    final daFerma = a.guida.avanzamento!.percorsiM;
    expect((daFerma - inCoda).abs(), lessThan(2), reason: 'ferma: era a $inCoda, adesso a $daFerma');

    // Il GPS si sveglia e dice dove si è: si torna a lui.
    await tachimetro(3);
    await gps(metri + 2, 3);
    expect(a.guida.gpsAddormentato, isFalse);
    expect((a.guida.avanzamento!.percorsiM - (metri + 2)).abs(), lessThan(1));
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('al semaforo (tachimetro a zero) lo stesso punto ripetuto è dove si è', (tester) async {
    final (:a, :casa, :linea, :ora) = await parti(tester);
    var metri = 1000.0;
    Future<void> giro(double ms, double dove) async {
      casa.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 90, velocitaKmh: ms * 3.6));
      await tester.pump();
      final p = _a(linea, dove);
      a.posizioni.add(PuntoInMoto(p.lat, p.lon, rotta: 0, velocitaMs: ms, alle: ora(), precisioneM: 6));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    for (var i = 0; i < 5; i++) {
      await giro(8, metri);
      metri += 8;
    }
    for (var i = 0; i < 40; i++) {
      await giro(0, metri);
      expect(a.guida.gpsAddormentato, isFalse, reason: 'secondo $i');
      expect(a.guida.stimaSenzaGps, isFalse, reason: 'secondo $i');
    }
    expect((a.guida.avanzamento!.percorsiM - metri).abs(), lessThan(1));
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('a passo d\'uomo col GPS che tace e il tachimetro che parla: la guida va avanti', (tester) async {
    final (:a, :casa, :linea, :ora) = await parti(tester);
    var metri = 1000.0;
    Future<void> tachimetro(double ms) async {
      casa.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 90, velocitaKmh: ms * 3.6));
      await tester.pump();
    }

    for (var i = 0; i < 5; i++) {
      await tachimetro(8);
      final p = _a(linea, metri);
      a.posizioni.add(PuntoInMoto(p.lat, p.lon, rotta: 0, velocitaMs: 8, alle: ora(), precisioneM: 6));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      metri += 8;
    }
    // (L'ultima lettura era di un secondo fa, a 8 m/s: l'auto è a [metri].)
    final prima = metri;
    // Venti secondi a 1 m/s senza una lettura.
    for (var i = 0; i < 20; i++) {
      await tachimetro(1);
      await tester.pump(const Duration(seconds: 1));
    }
    final fatti = a.guida.avanzamento!.percorsiM - prima;
    expect(a.guida.stimaSenzaGps, isTrue);
    expect(fatti, closeTo(20, 3), reason: 'venti metri a passo d\'uomo: $fatti');
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('senza il tachimetro dell\'auto non cambia niente: lo stesso punto è una lettura come le altre', (
    tester,
  ) async {
    final (:a, casa: _, :linea, :ora) = await parti(tester);
    Future<void> gps(double dove) async {
      final p = _a(linea, dove);
      a.posizioni.add(PuntoInMoto(p.lat, p.lon, rotta: 0, velocitaMs: 0, alle: ora(), precisioneM: 6));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    for (var i = 0; i < 40; i++) {
      await gps(1040);
    }
    expect(a.guida.gpsAddormentato, isFalse);
    expect((a.guida.avanzamento!.percorsiM - 1040).abs(), lessThan(1));
    await tester.runAsync(a.guida.ferma);
  });
}

Punto _a(Linea l, double metri) {
  final c = l.cumulate;
  var i = 1;
  while (i < c.length - 1 && c[i] < metri) {
    i++;
  }
  final t = ((metri - c[i - 1]) / (c[i] - c[i - 1])).clamp(0.0, 1.0);
  final a = l.punti[i - 1], b = l.punti[i];
  return Punto(a.lat + t * (b.lat - a.lat), a.lon + t * (b.lon - a.lon));
}
