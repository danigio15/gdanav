import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/auto/ponte_auto.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_app/stato/strade_da_qui.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// Una strada finta lungo [punti], che dura [minuti] e consuma [kwh].
PercorsoCalcolato strada(List<Punto> punti, int minuti, double kwh) {
  final metri = Linea(punti).lunghezzaM;
  return PercorsoCalcolato(
    punti: punti,
    tratti: [Tratto(lunghezzaM: metri, velocitaKmh: metri / (minuti * 60) * 3.6)],
    manovre: const [],
    consumoTomTom: kwh,
  );
}

/// Da [a] a [b], un punto ogni cinquecento metri circa.
List<Punto> dritto(Punto a, Punto b) {
  final n = (distanzaM(a, b) / 500).ceil().clamp(1, 1000);
  return [for (var i = 0; i <= n; i++) Punto(a.lat + (b.lat - a.lat) * i / n, a.lon + (b.lon - a.lon) * i / n)];
}

/// Da [da] ad [a] girando di [dLon] gradi a est (o a ovest, negativo).
List<Punto> giro(Punto da, Punto a, double dLon) {
  final via = Punto((da.lat + a.lat) / 2, da.lon + dLon);
  return [...dritto(da, via), ...dritto(via, a).skip(1)];
}

/// Le tre strade del server finto, dalla più rapida: quella che gira a est
/// (la più rapida, la più lunga), quella a ovest che consuma meno, e la
/// dritta — la più corta, e la più lenta.
List<PercorsoCalcolato> tre(Punto da, Punto a) => [
  strada(giro(da, a, 0.05), 20, 5),
  strada(giro(da, a, -0.05), 24, 3.5),
  strada(dritto(da, a), 31, 4.9),
];

/* ── Il tasto «percorsi» in guida ───────────────────────────────────────────
 *
 * «Sul lato sinistro devi mettere il tasto con ricalcola percorso e mostrare
 * i vari percorsi veloci breve energy saver.» In guida le strade si chiedono
 * da dove si è e si elencano; il viaggio cambia solo toccandone una, senza
 * passare da «Calcolo» (la linea non sparisce), come «Prendila». */
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const nord = Luogo(nome: 'Nord', posizione: Punto(42.18, 12));
  const partenza = Punto(42.0, 12);

  /// Il server finto: tre strade fra cui scegliere; [rotto] lo fa cadere.
  CostruisciPianificatore conStrade({bool Function()? rotto, bool Function()? senzaAltre}) =>
      (_, profilo, preferenze, _) {
        if (rotto?.call() ?? false) throw StateError('il server dei percorsi non risponde');
        return PianificatoreViaggio(
          percorsi: (tappe) async => strada(dritto(tappe.first, tappe.last), 31, 4.9),
          alternative: (da, a) async => (senzaAltre?.call() ?? false) ? [strada(dritto(da, a), 31, 4.9)] : tre(da, a),
          colonnine: ColonnineFinte(),
          profilo: profilo,
          preferenze: preferenze,
        );
      };

  /// Nessuna proposta dalla guida: serve solo ad avere i consumi delle strade.
  Future<List<PercorsoCalcolato>> nessunaProposta(
    List<Punto> davanti, {
    required bool eco,
    ModelloConsumoTomTom? consumo,
    List<Rettangolo> evita = const [],
    OpzioniPercorso opzioni = const OpzioniPercorso(),
  }) async => [strada(davanti, 20, 5)];

  Future<Ambiente> inGuida(WidgetTester tester, {CostruisciPianificatore? costruisci}) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester, km: 20, strade: nessunaProposta, costruisci: costruisci ?? conStrade());
    a.auto.manuale.imposta(80);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(nord));
    expect(a.viaggio.stato, isA<ViaggioPronto>());
    a.guida.avvia();
    a.posizioni.add(partenza);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    expect(a.guida.avanzamento, isNotNull);
    return a;
  }

  group('quale strada è quella di adesso, e quale la più breve', () {
    final strade = tre(partenza, nord.posizione);
    const piuIndietro = Punto(41.98, 12);

    test('la strada che sta sopra quella di adesso è quella in uso, anche se adesso parte da più indietro', () {
      final adesso = strada(
        [...dritto(piuIndietro, partenza), ...giro(partenza, nord.posizione, -0.05).skip(1)],
        30,
        4,
      );
      expect(stradaInUso(strade, adesso), 1);
      expect(stradaInUso(strade, strada(dritto(piuIndietro, nord.posizione), 30, 4)), 2);
    });

    test('nessuna, se quella di adesso non è fra le proposte', () {
      expect(stradaInUso(strade, strada(giro(partenza, nord.posizione, 0.12), 30, 4)), -1);
      expect(stradaInUso(strade, strada(const [partenza], 1, 0)), -1);
      expect(stradaInUso(const [], strade.first), -1);
    });

    test('«più breve» è quella con meno chilometri, se non è già la più rapida o quella a risparmio', () {
      final etichette = etichetteStrade(strade, (p) => p.consumoTomTom!);
      expect(etichette, [EtichettaStrada.piuRapida, EtichettaStrada.risparmia, EtichettaStrada.piuLenta]);
      expect(stradaPiuBreve(strade, etichette), 2);
    });

    test(
      'niente «più breve» se la più corta è la più rapida, o quella a risparmio, o i chilometri sono gli stessi',
      () {
        // La dritta è anche la più rapida.
        final rapidaCorta = [
          strada(dritto(partenza, nord.posizione), 15, 5),
          strada(giro(partenza, nord.posizione, 0.05), 24, 4.9),
        ];
        expect(stradaPiuBreve(rapidaCorta, etichetteStrade(rapidaCorta, (p) => p.consumoTomTom!)), isNull);
        // La dritta è quella che risparmia: ha già il suo nome.
        final ecoCorta = [
          strada(giro(partenza, nord.posizione, 0.05), 20, 5),
          strada(dritto(partenza, nord.posizione), 24, 3.5),
        ];
        final e = etichetteStrade(ecoCorta, (p) => p.consumoTomTom!);
        expect(e[1], EtichettaStrada.risparmia);
        expect(stradaPiuBreve(ecoCorta, e), isNull);
        // Cento metri in meno su venti chilometri: sulla riga si leggono gli stessi km.
        final quasi = [
          strada(giro(partenza, nord.posizione, 0.004), 20, 5),
          strada(dritto(partenza, nord.posizione), 24, 4.9),
        ];
        expect((quasi[0].lunghezzaM / 1000).round(), (quasi[1].lunghezzaM / 1000).round());
        expect(stradaPiuBreve(quasi, etichetteStrade(quasi, (p) => p.consumoTomTom!)), isNull);
        // Una strada sola non è «più breve» di niente.
        expect(stradaPiuBreve([strade.first], const [EtichettaStrada.piuRapida]), isNull);
      },
    );
  });

  testWidgets('le strade da qui si elencano senza toccare il viaggio, e quella di adesso è segnata', (tester) async {
    final a = await inGuida(tester);
    final prima = a.viaggio.stato as ViaggioPronto;
    final linea = a.guida.strada;
    final stati = <StatoViaggio>[];
    void ascolta() => stati.add(a.viaggio.stato);
    a.viaggio.addListener(ascolta);
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    a.viaggio.removeListener(ascolta);
    expect(t.strade, hasLength(3));
    expect(t.perche, isNull);
    expect(t.ricalcolato, isFalse);
    // Si era partiti sulla più rapida, la prima.
    expect(t.inUso, 0);
    expect(a.viaggio.stato, same(prima), reason: 'elencare le strade non cambia il viaggio');
    expect(stati, isEmpty, reason: 'né «Calcolo» né un viaggio nuovo');
    expect(a.guida.strada, same(linea));
    expect(a.guida.ricalcolando, isFalse);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('una strada toccata in guida si prende senza passare da «Calcolo»', (tester) async {
    final a = await inGuida(tester);
    final prima = a.viaggio.stato as ViaggioPronto;
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    final stati = <StatoViaggio>[];
    void ascolta() => stati.add(a.viaggio.stato);
    a.viaggio.addListener(ascolta);
    final presa = await tester.runAsync(() => a.guida.prendiStradaDaQui(t.strade[2]));
    a.viaggio.removeListener(ascolta);
    expect(presa, isTrue);
    expect(stati.whereType<Calcolo>(), isEmpty, reason: 'in guida il viaggio non deve sparire dallo schermo');
    final dopo = a.viaggio.stato as ViaggioPronto;
    expect(dopo, isNot(same(prima)));
    expect(dopo.viaggio.percorso.punti, t.strade[2].punti);
    expect(a.guida.strada?.punti, t.strade[2].punti, reason: 'la guida segue la strada nuova');
    expect(a.guida.attiva, isTrue);
    expect(a.guida.ricalcolando, isFalse);
    expect(a.voce.frasi, contains('Cambio strada.'));
    // Adesso quella in uso è lei.
    final poi = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    expect(poi.inUso, 2);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('una strada che non si calcola lascia il viaggio, la guida e le soste scelte di prima', (tester) async {
    var rotto = false;
    final a = await inGuida(tester, costruisci: conStrade(rotto: () => rotto));
    final prima = a.viaggio.stato as ViaggioPronto;
    final linea = a.guida.strada;
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    a.viaggio.obbligate.add('colonnina-scelta');
    rotto = true;
    final presa = await tester.runAsync(() => a.guida.prendiStradaDaQui(t.strade[1]));
    expect(presa, isFalse);
    expect(a.viaggio.stato, same(prima), reason: 'niente «Errore» né «Calcolo»: resta il viaggio di prima');
    expect(a.guida.strada, same(linea));
    expect(a.viaggio.obbligate, {'colonnina-scelta'});
    expect(a.guida.attiva, isTrue);
    expect(a.guida.ricalcolando, isFalse);
    // E se il server non risponde le strade non si elencano: lo si dice.
    final senza = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    expect(senza.strade, isEmpty);
    expect(senza.perche, SenzaStrade.errore);
    expect(senza.ricalcolato, isFalse);
    expect(a.viaggio.stato, same(prima));
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('senza altre strade resta quella di adesso, rifatta da dove si è e senza «Calcolo»', (tester) async {
    var sola = false;
    final a = await inGuida(tester, costruisci: conStrade(senzaAltre: () => sola));
    final prima = a.viaggio.stato as ViaggioPronto;
    sola = true;
    final stati = <StatoViaggio>[];
    void ascolta() => stati.add(a.viaggio.stato);
    a.viaggio.addListener(ascolta);
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    a.viaggio.removeListener(ascolta);
    expect(t.strade, isEmpty);
    expect(t.perche, SenzaStrade.una);
    expect(t.ricalcolato, isTrue);
    expect(stati.whereType<Calcolo>(), isEmpty);
    expect(a.viaggio.stato, isNot(same(prima)));
    expect(a.viaggio.stato, isA<ViaggioPronto>());
    expect(a.guida.attiva, isTrue);
    expect(a.guida.ricalcolando, isFalse);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('con una tappa in mezzo non si propongono strade, e lo si dice', (tester) async {
    final a = await inGuida(tester);
    a.viaggio.tappa = const Luogo(nome: 'Tappa', posizione: Punto(42.1, 12.01));
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    expect(t.strade, isEmpty);
    expect(t.perche, SenzaStrade.tappe);
    expect(PonteAuto.frasePercorsi(t.perche, t.ricalcolato), contains('tappe'));
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('finita la guida non c\'è niente da elencare né da prendere', (tester) async {
    final a = await inGuida(tester);
    final t = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    await tester.runAsync(a.guida.ferma);
    final prima = a.viaggio.stato;
    expect(await tester.runAsync(() => a.guida.prendiStradaDaQui(t.strade[1])), isFalse);
    expect(a.viaggio.stato, same(prima));
    final dopo = (await tester.runAsync(a.guida.cercaStradeDaQui))!;
    expect(dopo.strade, isEmpty);
    expect(dopo.perche, SenzaStrade.niente);
  });

  group("dall'auto", () {
    const canale = MethodChannel('gdanav/schermo_auto');

    /// Una chiamata dell'auto, con la risposta del telefono. Tutto dentro
    /// `runAsync`: la risposta arriva col tempo vero, non con quello finto
    /// della prova.
    Future<Object?> chiama(WidgetTester tester, String metodo, [Object? argomenti]) {
      final messaggero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      return tester.runAsync<Object?>(() async {
        final fatto = Completer<Object?>();
        await messaggero.handlePlatformMessage(
          'gdanav/schermo_auto',
          const StandardMethodCodec().encodeMethodCall(MethodCall(metodo, argomenti)),
          (r) {
            // Un errore del telefono arriva come busta d'errore: la prova
            // deve cadere, non restare appesa.
            try {
              fatto.complete(r == null ? null : const StandardMethodCodec().decodeEnvelope(r));
            } catch (e, s) {
              fatto.completeError(e, s);
            }
          },
        );
        return fatto.future;
      });
    }

    Future<(Ambiente, PonteAuto)> conPonte(WidgetTester tester, {CostruisciPianificatore? costruisci}) async {
      final messaggero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messaggero.setMockMethodCallHandler(canale, (_) async => null);
      addTearDown(() => messaggero.setMockMethodCallHandler(canale, null));
      final a = await inGuida(tester, costruisci: costruisci);
      final ponte = PonteAuto(viaggio: a.viaggio, guida: a.guida, posizione: a.posizione, canale: canale)..avvia();
      addTearDown(ponte.ferma);
      return (a, ponte);
    }

    testWidgets('l\'elenco arriva coi nomi — più rapida, risparmia energia, più breve — e quella in uso', (
      tester,
    ) async {
      final (a, _) = await conPonte(tester);
      final r = await chiama(tester, 'percorsi_in_guida') as Map;
      expect(r['id'], isA<String>());
      expect(r['in_uso'], 0);
      expect(r['messaggio'], isNull);
      final voci = (r['voci'] as List).cast<Map>();
      expect([for (final v in voci) v['nome']], ['Più rapida', 'Risparmia energia', 'Più breve']);
      expect([for (final v in voci) v['eco']], [false, true, false]);
      expect([for (final v in voci) v['durata_s']], [20 * 60, 24 * 60, 31 * 60]);
      expect(voci[2]['km'], '20 km');
      expect(voci[0]['km'], isNot('20 km'));
      expect(voci[1]['consumo'], '3,5 kWh');
      expect(voci[1]['risparmio'], '−1,5 kWh');
      // La batteria all'arrivo: chi consuma meno arriva con di più.
      final arrivi = [for (final v in voci) v['arrivo'] as int?];
      expect(arrivi[0], a.guida.batteriaArrivo!.round());
      expect(arrivi[1]!, greaterThan(arrivi[0]!));
      expect(arrivi[2]!, greaterThanOrEqualTo(arrivi[0]!));
      await tester.runAsync(a.guida.ferma);
    });

    testWidgets('la strada toccata si prende; un elenco vecchio o di un altro numero non vale', (tester) async {
      final (a, ponte) = await conPonte(tester);
      var ora = DateTime(2026, 3, 1, 10);
      ponte.oraPercorsi = () => ora;
      final prima = a.viaggio.stato as ViaggioPronto;
      final r = await chiama(tester, 'percorsi_in_guida') as Map;
      // Un altro numero: non è l'elenco che l'auto ha davanti.
      expect(await chiama(tester, 'prendi_percorso', {'id': 'percorsi-0', 'indice': 1}), 'scaduta');
      expect(await chiama(tester, 'prendi_percorso', {'id': r['id'], 'indice': 7}), 'scaduta');
      // Troppo tempo: le strade partivano da dove si era allora.
      ora = ora.add(const Duration(minutes: 4));
      expect(await chiama(tester, 'prendi_percorso', {'id': r['id'], 'indice': 1}), 'scaduta');
      expect(a.viaggio.stato, same(prima));
      // L'elenco nuovo vale.
      final nuovo = await chiama(tester, 'percorsi_in_guida') as Map;
      expect(nuovo['id'], isNot(r['id']));
      expect(await chiama(tester, 'prendi_percorso', {'id': nuovo['id'], 'indice': 1}), 'presa');
      final dopo = a.viaggio.stato as ViaggioPronto;
      expect(dopo, isNot(same(prima)));
      expect(dopo.viaggio.percorso.punti, tre(partenza, nord.posizione)[1].punti);
      expect(a.guida.attiva, isTrue);
      // Presa: quell'elenco è finito, un secondo tocco non rifà niente.
      expect(await chiama(tester, 'prendi_percorso', {'id': nuovo['id'], 'indice': 2}), 'scaduta');
      expect(a.viaggio.stato, same(dopo));
      await tester.runAsync(a.guida.ferma);
    });

    testWidgets('senza altre strade arriva il messaggio, e finita la guida un tocco non fa niente', (tester) async {
      var sola = false;
      final (a, _) = await conPonte(tester, costruisci: conStrade(senzaAltre: () => sola));
      final elenco = await chiama(tester, 'percorsi_in_guida') as Map;
      sola = true;
      final r = await chiama(tester, 'percorsi_in_guida') as Map;
      expect(r['voci'], isEmpty);
      expect(r['in_uso'], -1);
      expect(
        r['messaggio'],
        'Per questo viaggio non ci sono altre strade. Resti su quella di adesso, ricalcolata da qui.',
      );
      // L'elenco di prima non vale più: ne è stato chiesto un altro.
      expect(await chiama(tester, 'prendi_percorso', {'id': elenco['id'], 'indice': 1}), 'scaduta');
      await tester.runAsync(a.guida.ferma);
      expect(await chiama(tester, 'prendi_percorso', {'id': elenco['id'], 'indice': 1}), 'no');
      final finita = await chiama(tester, 'percorsi_in_guida') as Map;
      expect(finita['voci'], isEmpty);
      expect(finita['messaggio'], 'La guida non è attiva.');
    });
  });
}
