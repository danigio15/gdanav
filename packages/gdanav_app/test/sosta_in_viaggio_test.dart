import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/auto/ponte_auto.dart';
import 'package:gdanav_app/sorgenti/sorgente_gdahome.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_app/stato/viaggio_in_corso.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/* Dal campo: «non riconosce se mi sono fermato ad una sosta precedente e non
 * fa inserire il costo della ricarica per calcolare il costo del viaggio;
 * inoltre se mi fermo all'autogrill scompare il percorso alla ripartenza, e
 * anche il pedaggio».
 *
 * Spenta l'auto, Android Auto chiude la sessione e la libreria manda da sé
 * un «ferma la navigazione»: il viaggio si annullava, e con lui il pedaggio
 * e la ricarica fatta lì. Adesso il viaggio resta, in sosta; la ricarica si
 * riconosce anche dal solo salto della batteria, dovunque sia fatta; la
 * spesa si scrive anche sull'auto; e se intanto Android chiude l'app, il
 * viaggio salvato si riprende. */
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canale = MethodChannel('gdanav/schermo_auto');
  const nord = Luogo(nome: 'Nord', posizione: Punto(46.5, 12));

  Future<void> aspetta(WidgetTester tester, [int ms = 60]) async {
    await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await tester.pump();
  }

  var letture = 0;
  // Ogni lettura dell'auto è più nuova di quella di prima.
  StatoAuto leggo(double batteria, {bool? inCarica}) => StatoAuto(
    sorgente: TipoSorgente.gdahome,
    letto: DateTime.now().add(Duration(seconds: ++letture)),
    batteria: batteria,
    inCarica: inCarica,
  );

  List<Sosta> soste(Ambiente a) => (a.viaggio.stato as ViaggioPronto).viaggio.piano!.soste;
  List<Punto> strada(Ambiente a) => (a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti;

  /// In viaggio verso Nord con l'auto di casa all'80%, già oltre il primo
  /// chilometro.
  Future<(Ambiente, SorgenteGdahome)> inViaggio(WidgetTester tester, {bool daSolo = true}) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final casa = SorgenteGdahome();
    addTearDown(casa.dispose);
    casa.chiedi = (_) async => const <String, Object?>{};
    final a = await ambiente(tester, gdahome: casa);
    casa.manda(leggo(80));
    await tester.pump();
    await tester.runAsync(() => a.viaggio.cambiaOpzioni(OpzioniPercorso(ricalcoloAutomatico: daSolo)));
    await tester.runAsync(() => a.viaggio.vaiA(nord));
    expect(a.viaggio.stato, isA<ViaggioPronto>());
    a.guida.avvia();
    await aspetta(tester);
    a.posizioni.add(strada(a)[5]);
    await aspetta(tester);
    return (a, casa);
  }

  testWidgets('auto spenta all\'autogrill: il viaggio resta, in sosta, col suo pedaggio', (tester) async {
    final (a, _) = await inViaggio(tester);
    final percorso = (a.viaggio.stato as ViaggioPronto).viaggio.percorso;
    final fatti = a.guida.avanzamento!.percorsiM;
    expect(fatti, greaterThan(1000));

    a.guida.sospendi();
    expect(a.guida.inSosta, isTrue);
    expect(a.guida.attiva, isTrue);
    expect(a.guida.muto, isTrue);
    // Il percorso è quello di prima, e la meta anche.
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso, same(percorso));
    expect(a.viaggio.destinazione?.posizione, nord.posizione);

    // A piedi verso il bar: la guida non si sposta e non ricalcola.
    a.posizioni.add(Punto(strada(a)[5].lat, strada(a)[5].lon + 0.002));
    a.posizioni.add(const PuntoInMoto(42.05, 12.002, velocitaMs: 1.4));
    await aspetta(tester);
    expect(a.guida.avanzamento!.percorsiM, fatti);
    expect(a.guida.inSosta, isTrue);
    expect(a.guida.ricalcolando, isFalse);

    // Torna lo schermo dell'auto: si riparte.
    a.guida.riprendi();
    expect(a.guida.inSosta, isFalse);
    expect(a.guida.muto, isFalse);
    a.posizioni.add(strada(a)[8]);
    await aspetta(tester);
    expect(a.guida.avanzamento!.percorsiM, greaterThan(fatti));
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso, same(percorso));
  });

  testWidgets('senza lo schermo dell\'auto si riparte da sé, appena si va di nuovo', (tester) async {
    final (a, _) = await inViaggio(tester);
    a.guida.sospendi();
    // Una lettura veloce sola non basta (un salto del GPS); due sì.
    a.posizioni.add(PuntoInMoto(strada(a)[6].lat, strada(a)[6].lon, velocitaMs: 14));
    await aspetta(tester, 20);
    expect(a.guida.inSosta, isTrue);
    a.posizioni.add(PuntoInMoto(strada(a)[7].lat, strada(a)[7].lon, velocitaMs: 14));
    await aspetta(tester);
    expect(a.guida.inSosta, isFalse);
    expect(a.guida.attiva, isTrue);
  });

  testWidgets('ricarica a una sosta prima di quella in programma: riconosciuta dal salto della batteria', (
    tester,
  ) async {
    final (a, casa) = await inViaggio(tester);
    final prima = soste(a).first.colonnina;
    final arrivoPrima = soste(a).first.batteriaArrivo;
    // Ci si ferma prima: all'«Area 60», che non era la sosta in programma.
    expect(prima.id, isNot('c60'));
    a.posizioni.add(strada(a)[60]);
    await aspetta(tester);
    casa.manda(leggo(62));
    await tester.pump();
    a.guida.sospendi();

    // L'auto, spenta, non dice «in carica»: alla riaccensione dice solo 95%.
    casa.manda(leggo(95));
    await tester.pump();
    final r = a.guida.ricaricheInViaggio.single;
    expect(r.dove, 'Area 60');
    expect(r.kwh, closeTo(0.33 * a.auto.veicolo.capacitaUtileKwh, 0.01));
    expect(a.guida.daChiedere, 0);
    // In sosta non si ricalcola: lo si fa ripartendo, con la batteria di adesso.
    expect(a.guida.ricalcolando, isFalse);

    a.guida.riprendi();
    await aspetta(tester, 150);
    // Le soste sono rifatte dal 95%: alla sosta in programma si arriva con
    // più batteria di prima, e non c'è niente da proporre.
    final dopo = a.viaggio.stato as ViaggioPronto;
    expect(dopo.batteriaPartenza, 95);
    final ancora = soste(a).where((x) => x.colonnina.id == prima.id);
    expect(ancora.isEmpty || ancora.single.batteriaArrivo > arrivoPrima + 10, isTrue);
    expect(a.guida.proposta, isNull);
    expect(a.guida.attiva, isTrue);
  });

  testWidgets('la sosta scelta a mano non resta obbligata dopo una ricarica fatta prima', (tester) async {
    final (a, casa) = await inViaggio(tester, daSolo: false);
    final scelta = soste(a).first.colonnina.id;
    await tester.runAsync(() => a.viaggio.fermatiA(scelta));
    await aspetta(tester);
    expect(a.viaggio.obbligate, {scelta});

    a.posizioni.add(strada(a)[60]);
    await aspetta(tester);
    casa.manda(leggo(62));
    await tester.pump();
    a.guida.sospendi();
    casa.manda(leggo(95));
    await tester.pump();
    expect(a.guida.ricaricheInViaggio, hasLength(1));
    expect(a.viaggio.obbligate, isEmpty);
    // Chi non vuole ricalcoli da soli se lo sente chiedere, ripartendo.
    a.guida.riprendi();
    await aspetta(tester);
    expect(a.guida.proposta, 'Hai ricaricato: ricalcolo le soste?');
  });

  testWidgets('la batteria che sale di poco, o in marcia dopo tanta strada, non è una ricarica', (tester) async {
    final (a, casa) = await inViaggio(tester);
    casa.manda(leggo(70));
    await tester.pump();
    // Tre punti in più: una discesa, una lettura ballerina.
    casa.manda(leggo(73));
    await tester.pump();
    expect(a.guida.ricaricheInViaggio, isEmpty);
    // Venti chilometri dopo, in marcia, una lettura più alta: non ci si è fermati.
    a.posizioni.add(strada(a)[30]);
    await aspetta(tester);
    casa.manda(leggo(84));
    await tester.pump();
    expect(a.guida.ricaricheInViaggio, isEmpty);
  });

  testWidgets('l\'auto: la sessione che finisce mette in sosta, e la spesa si scrive da lì', (tester) async {
    final messaggero = tester.binding.defaultBinaryMessenger;
    final chiamate = <MethodCall>[];
    messaggero.setMockMethodCallHandler(canale, (c) async {
      chiamate.add(c);
      return null;
    });
    addTearDown(() => messaggero.setMockMethodCallHandler(canale, null));
    final (a, casa) = await inViaggio(tester);
    final ponte = PonteAuto(viaggio: a.viaggio, guida: a.guida, posizione: a.posizione, canale: canale)..avvia();
    addTearDown(ponte.ferma);
    await tester.pump();

    Future<Object?> dallAuto(String metodo, Object? argomenti) async {
      Object? risposta;
      await tester.runAsync(
        () => messaggero.handlePlatformMessage(
          'gdanav/schermo_auto',
          const StandardMethodCodec().encodeMethodCall(MethodCall(metodo, argomenti)),
          (dati) => risposta = dati == null ? null : const StandardMethodCodec().decodeEnvelope(dati),
        ),
      );
      await aspetta(tester);
      return risposta;
    }

    a.posizioni.add(strada(a)[60]);
    await aspetta(tester);
    casa.manda(leggo(62));
    await tester.pump();

    // Auto spenta: prima il viaggio si annullava («ferma»).
    await dallAuto('sessione_finita', null);
    expect(a.guida.inSosta, isTrue);
    expect(a.guida.attiva, isTrue);
    expect(a.viaggio.stato, isA<ViaggioPronto>());

    casa.manda(leggo(95));
    await aspetta(tester);
    // La domanda arriva all'auto: quale ricarica, dove, quanti kWh.
    final domanda = chiamate.lastWhere((c) => c.method == 'ricarica').arguments as Map;
    expect(domanda['i'], 0);
    expect(domanda['dove'], 'Area 60');
    expect(domanda['kwh'], closeTo(a.guida.ricaricheInViaggio.single.kwh, 1e-9));

    // Riaccesa l'auto si riparte.
    await dallAuto('in_auto', {'si': true});
    expect(a.guida.inSosta, isFalse);

    // Un importo che non è un importo non passa; quello giusto sì.
    expect(await dallAuto('paga_ricarica', {'i': 0, 'euro': -3}), isFalse);
    expect(await dallAuto('paga_ricarica', {'i': 4, 'euro': 18.5}), isFalse);
    expect(await dallAuto('paga_ricarica', {'i': 0, 'euro': 18.5}), isTrue);
    expect(a.guida.ricaricheInViaggio.single.euroPagati, 18.5);
    expect(a.guida.daChiedere, isNull);
    // E la domanda sull'auto si chiude.
    expect(chiamate.lastWhere((c) => c.method == 'ricarica').arguments, isEmpty);
  });

  testWidgets('l\'app chiusa durante la sosta: il viaggio salvato si riprende, col conto di prima', (tester) async {
    final (a, casa) = await inViaggio(tester);
    a.posizioni.add(strada(a)[60]);
    await aspetta(tester);
    casa.manda(leggo(62));
    await tester.pump();
    a.guida.sospendi();
    casa.manda(leggo(95));
    await tester.pump();
    a.guida.pagaRicarica(0, 21);
    await aspetta(tester);

    final salvato = await tester.runAsync(a.archivio.viaggioInCorso);
    final v = ViaggioInCorso.daJson(salvato)!;
    expect(v.destinazione.posizione, nord.posizione);
    expect(v.destinazione.nome, 'Nord');
    expect(v.inSosta, isTrue);
    expect(v.metri, closeTo(60000, 1500));
    expect(v.ricariche.single.euroPagati, 21);

    // «Fine» lo cancella: non c'è più niente da riprendere.
    await tester.runAsync(a.guida.ferma);
    a.viaggio.annulla();
    await aspetta(tester);
    expect(await tester.runAsync(a.archivio.viaggioInCorso), isNull);
    expect(await tester.runAsync(a.guida.riprendiIlViaggioSalvato), isFalse);

    // L'app chiusa da Android, invece, lo lascia lì: riaperta, si riprende.
    await tester.runAsync(() => a.archivio.salvaViaggioInCorso(salvato));
    expect(await tester.runAsync(a.guida.riprendiIlViaggioSalvato), isTrue);
    await aspetta(tester);
    expect(a.guida.attiva, isTrue);
    expect(a.guida.inSosta, isFalse);
    expect(a.viaggio.destinazione?.posizione, nord.posizione);
    expect(a.guida.ricaricheInViaggio.single.euroPagati, 21);
    expect(a.voce.frasi, contains('Riprendo il viaggio verso Nord.'));

    // All'arrivo il riepilogo è di tutto il viaggio: anche la strada di prima.
    a.posizioni.add(strada(a)[2]);
    await aspetta(tester);
    a.posizioni.add(strada(a).last);
    await aspetta(tester);
    await tester.pumpAndSettle();
    final r = a.guida.riepilogo!;
    expect(r.soste.single.euroPagati, 21);
    expect(r.metri, greaterThan(v.metri));
  });

  test('il viaggio salvato: si rilegge uguale, e vale solo finché è fresco', () {
    final ora = DateTime(2026, 5, 4, 12);
    ViaggioInCorso v({required bool inSosta, required Duration fa}) => ViaggioInCorso(
      destinazione: nord,
      tappe: const [Luogo(nome: 'Colle Est', posizione: Punto(43, 12))],
      obbligate: const ['c180'],
      partitoAlle: ora.subtract(const Duration(hours: 2)),
      salvatoAlle: ora.subtract(fa),
      metri: 61000,
      euroPedaggio: 7.4,
      pedaggioStimato: true,
      batteriaInizio: 80,
      batteria: 62,
      ricariche: const [RicaricaInViaggio(dove: 'Area 60', kwh: 20, euroStimati: 12)],
      daChiedere: 0,
      inSosta: inSosta,
      massimaKmh: 131.5,
      secondiInMoto: 5400,
    );
    final letto = ViaggioInCorso.daJson(v(inSosta: true, fa: const Duration(minutes: 40)).aJson())!;
    expect(letto.destinazione.posizione, nord.posizione);
    expect(letto.destinazione.nome, 'Nord');
    expect(letto.tappe.single.nome, 'Colle Est');
    expect(letto.obbligate, ['c180']);
    expect(letto.metri, 61000);
    expect(letto.euroPedaggio, 7.4);
    expect(letto.pedaggioStimato, isTrue);
    expect(letto.batteria, 62);
    expect(letto.ricariche.single.kwh, 20);
    expect(letto.ricariche.single.euroStimati, 12);
    expect(letto.daChiedere, 0);
    // Le statistiche del viaggio non ripartono da zero dopo la sosta.
    expect(letto.massimaKmh, 131.5);
    expect(letto.secondiInMoto, 5400);
    // Un viaggio salvato prima delle statistiche: senza, non sbagliato.
    final senza = (jsonDecode(v(inSosta: true, fa: Duration.zero).aJson()) as Map<String, dynamic>)
      ..remove('massima')
      ..remove('in_moto');
    final vecchio = ViaggioInCorso.daJson(jsonEncode(senza));
    expect(vecchio, isNotNull);
    expect(vecchio?.massimaKmh, isNull);
    expect(vecchio?.secondiInMoto, 0);

    // Una sosta: un pranzo, una ricarica lunga. Il giorno dopo no.
    expect(letto.vale(ora), isTrue);
    expect(v(inSosta: true, fa: const Duration(hours: 7)).vale(ora), isFalse);
    // Lasciato in marcia: solo se è appena successo.
    expect(v(inSosta: false, fa: const Duration(minutes: 5)).vale(ora), isTrue);
    expect(v(inSosta: false, fa: const Duration(minutes: 40)).vale(ora), isFalse);
    // Già alla meta non si riprende.
    expect(letto.vale(ora, qui: const Punto(46.5005, 12)), isFalse);
    expect(letto.vale(ora, qui: const Punto(43, 12)), isTrue);
    // Scritto male non è un viaggio.
    expect(ViaggioInCorso.daJson('{"destinazione": 3}'), isNull);
    expect(ViaggioInCorso.daJson('non è json'), isNull);
    expect(ViaggioInCorso.daJson(null), isNull);
  });
}
