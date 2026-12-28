import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/auto/ponte_auto.dart';
import 'package:gdanav_app/componenti/cartelli_aree.dart';
import 'package:gdanav_app/schermate/statistiche_viaggio.dart';
import 'package:gdanav_app/stato/gestore_guida.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_app/stato/prossima_area.dart';
import 'package:gdanav_app/stato/scelte_avvisi.dart';
import 'package:gdanav_app/tema.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// Dal campo, davanti al navigatore di serie dell'auto: «riusciamo a farlo
/// così, le informazioni autogrill, e se clicchi ti fa vedere tutti quelli
/// lungo il tragitto»; «statistiche di viaggio così, aggiungendo i costi»,
/// «aggiungendo i km etc». Dati inventati.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strada = dritta(20).punti;
  // A destra (est) di chi va a nord, di [metri].
  Punto aDestra(Punto p, double metri) => Punto(p.lat, p.lon + metri / (111195 * 0.743));

  Future<(GestoreGuida, ProssimaArea, List<Punto>, StreamController<Punto>, void Function(Duration))> inGuida(
    WidgetTester tester, {
    int limite = 50,
  }) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(
      tester,
      km: 20,
      costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
        percorsi: (_) async => dritta(20).conLimiti(List.filled(20, limite)),
        colonnine: ColonnineFinte(),
        profilo: profilo,
        preferenze: preferenze,
      ),
    );
    a.auto.manuale.imposta(90);
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.18, 12))));
    final punti = (a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti;
    final posizioni = StreamController<Punto>.broadcast();
    addTearDown(posizioni.close);
    var ora = DateTime(2026, 10, 14, 10);
    final guida = GestoreGuida(
      viaggio: a.viaggio,
      auto: a.auto,
      posizioni: () => posizioni.stream,
      voce: VoceFinta(),
      avvisi: ScelteAvvisi(),
      orologio: () => ora,
    );
    addTearDown(guida.dispose);
    final area = ProssimaArea.di(
      guida,
      archivio: Future.value(
        ArchivioAree([
          AreaServizio(
            id: 'colle',
            punto: aDestra(strada[6], 150),
            nome: 'Colle Est',
            servizi: const {Servizio.diesel, Servizio.gpl, Servizio.ricarica, Servizio.ristorante},
          ),
          // Dall'altra parte: non è sul percorso.
          AreaServizio(id: 'colle-ovest', punto: aDestra(strada[6], -160), nome: 'Colle Ovest'),
          // Un'area di sosta: un parcheggio e basta, sui cartelli non va.
          AreaServizio(id: 'pini', punto: aDestra(strada[9], 60), sosta: true, servizi: const {Servizio.bagni}),
          AreaServizio(
            id: 'valle',
            punto: aDestra(strada[12], 120),
            nome: 'Valle Est',
            servizi: const {Servizio.benzina, Servizio.bar, Servizio.bagni},
          ),
          AreaServizio(id: 'nord', punto: aDestra(strada[17], 100), nome: 'Nord Est', servizi: const {Servizio.bar}),
        ]),
      ),
    );
    guida.avvia();
    return (guida, area, punti, posizioni, (Duration d) => ora = ora.add(d));
  }

  testWidgets('i cartelli delle prossime due aree, e toccandoli tutte quelle che restano', (tester) async {
    // In città, col limite a 50: i cartelli ci sono lo stesso, come
    // sull'auto, che li mostra già prima di entrare in autostrada.
    final (guida, area, punti, posizioni, _) = await inGuida(tester);
    Future<void> qui(Punto p) async {
      posizioni.add(p);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }

    await qui(punti[2]);
    await qui(Punto(punti[2].lat + 0.0003, punti[2].lon));
    expect(area.prossima, isNull, reason: 'la riga dell\'auto resta dell\'autostrada');
    expect(area.davanti.map((a) => a.area.id), ['colle', 'valle', 'nord']);
    expect(area.cartelli().map((a) => a.area.id), ['colle', 'valle']);
    expect(area.cartelli(1).map((a) => a.area.id), ['colle']);
    expect(area.mancano(area.davanti.first) / 1000, closeTo(4, 0.1));

    // Lo schermo dell'auto riceve le stesse aree, già scritte: i due
    // cartelli sopra la mappa e l'elenco di tutte.
    final perAuto = PonteAuto.areePerAuto(area);
    expect(perAuto['aree_rimaste'], 3);
    expect(perAuto['aree_cartelli'], 2);
    final inAuto = (perAuto['aree']! as List).cast<Map<String, Object?>>();
    expect(inAuto.map((a) => a['nome']), ['Colle Est', 'Valle Est', 'Nord Est']);
    expect(inAuto.first['distanza'], distanzaBreve(area.mancano(area.davanti.first)));
    expect(inAuto.first['servizi'], ['ricarica', 'parcheggio', 'carburante', 'ristorante']);
    expect(inAuto.first['carburanti'], 'GPL');
    expect(inAuto[1]['servizi'], ['parcheggio', 'carburante', 'bar', 'bagni']);
    expect(inAuto[1].containsKey('carburanti'), isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: area,
            builder: (_, _) => CartelliAree(area: area),
          ),
        ),
      ),
    );
    expect(find.byType(CartelloArea), findsNWidgets(2));
    expect(find.text('Colle Est'), findsOneWidget);
    expect(find.text('Valle Est'), findsOneWidget);
    expect(find.text('Nord Est'), findsNothing);
    // Il primo: la ricarica, il parcheggio, il distributore col GPL, il
    // ristorante; i km a destra.
    final primo = find.byKey(const ValueKey('cartello-colle'));
    for (final icona in [
      Icons.ev_station_rounded,
      Icons.local_parking_rounded,
      Icons.local_gas_station_rounded,
      Icons.restaurant_rounded,
    ]) {
      expect(find.descendant(of: primo, matching: find.byIcon(icona)), findsOneWidget);
    }
    expect(find.descendant(of: primo, matching: find.text('GPL')), findsOneWidget);
    expect(find.descendant(of: primo, matching: find.byIcon(Icons.wc_rounded)), findsNothing);
    expect(find.textContaining('4 km', findRichText: true), findsOneWidget);

    // Toccandoli: tutte quelle che restano, e «Nascondi».
    await tester.tap(find.byKey(const Key('cartelli-aree')));
    await tester.pumpAndSettle();
    expect(find.text('3 aree di servizio rimaste sul percorso'), findsOneWidget);
    final elenco = find.byKey(const Key('aree-sul-percorso'));
    expect(find.descendant(of: elenco, matching: find.byType(CartelloArea)), findsNWidgets(3));
    expect(find.descendant(of: elenco, matching: find.text('Nord Est')), findsOneWidget);

    // Passata la prima, l'elenco aperto la toglie da solo.
    await qui(Punto(punti[7].lat, punti[7].lon));
    await tester.pump();
    expect(area.davanti.map((a) => a.area.id), ['valle', 'nord']);
    expect(find.text('2 aree di servizio rimaste sul percorso'), findsOneWidget);
    expect(find.descendant(of: elenco, matching: find.text('Colle Est')), findsNothing);

    await tester.tap(find.byKey(const Key('nascondi-aree')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aree-sul-percorso')), findsNothing);
    expect(find.byType(CartelloArea), findsNWidgets(2), reason: 'restano i due cartelli: Valle e Nord');

    expect(areeRimaste(1), '1 area di servizio rimasta sul percorso');
    await tester.runAsync(guida.ferma);
    expect(area.davanti, isEmpty);
    expect(PonteAuto.areePerAuto(area), isEmpty, reason: 'finita la guida, sull\'auto niente cartelli');
  });

  testWidgets('le statistiche del viaggio: la strada, le velocità, la durata e i costi', (tester) async {
    final (guida, _, punti, posizioni, avanti) = await inGuida(tester, limite: 130);
    expect(guida.statistiche, isNull, reason: 'prima della prima posizione non c\'è niente da contare');
    // Quaranta secondi a 30 metri al secondo (108 all'ora), un attimo a
    // 130, poi dieci fermi. Dalla partenza: senza salti.
    var lat = punti[0].lat;
    Future<void> passo(double ms) async {
      posizioni.add(PuntoInMoto(lat, punti[0].lon, velocitaMs: ms, rotta: 0));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      avanti(const Duration(seconds: 1));
      lat += ms / 111320;
    }

    for (var i = 0; i < 40; i++) {
      await passo(30);
    }
    await passo(36); // un attimo a 130
    for (var i = 0; i < 10; i++) {
      await passo(0);
    }
    final s = guida.statistiche!;
    expect(s.massimaKmh, closeTo(129.6, 0.1));
    expect(StatisticheViaggio.kmh(s.massimaKmh), '130');
    expect(s.inMoto, const Duration(seconds: 40), reason: 'i dieci secondi fermi non sono movimento');
    expect(s.durata, const Duration(seconds: 51));
    expect(s.metri, closeTo(1236, 60));
    // Sul tempo in movimento, non su tutto: 111 all'ora, non 87.
    expect(s.mediaKmh, closeTo(s.metri / 40 * 3.6, 0.01));
    expect(s.mediaKmh, lessThan(s.massimaKmh!));
    expect(s.restantiM, closeTo(guida.avanzamento!.restantiM, 0.1));
    expect(s.quota, greaterThan(0));

    // Le stesse, scritte per lo schermo dell'auto.
    final perAuto = PonteAuto.statistichePerAuto(s);
    final (numero, unita) = s.distanza;
    expect(perAuto['distanza'], '$numero $unita');
    expect(perAuto['resta'], '${s.restante.$1} ${s.restante.$2}');
    expect(perAuto['massima'], '130 km/h');
    expect(perAuto['media'], '${StatisticheViaggio.kmh(s.mediaKmh)} km/h');
    expect(perAuto['durata'], s.finQui.durataTesto);
    expect(perAuto['costi'], [
      for (final (cosa, quanto) in s.costi) [cosa, quanto],
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(body: SchedaStatisticheViaggio(guida: guida)),
      ),
    );
    expect(find.text('Statistiche di viaggio'), findsOneWidget);
    expect(find.text('Distanza'), findsOneWidget);
    Finder dentro(String chiave, String testo) =>
        find.descendant(of: find.byKey(Key(chiave)), matching: find.textContaining(testo, findRichText: true));
    expect(dentro('velocita-massima', '130 km/h'), findsOneWidget);
    expect(dentro('durata', '00:00:51'), findsOneWidget);
    expect(dentro('velocita-media', 'km/h'), findsOneWidget);
    expect(dentro('strada-che-resta', 'km'), findsOneWidget);
    expect(find.text('Costi fin qui'), findsOneWidget);
    // Elettrica, col prezzo delle opzioni: l'energia consumata fin qui.
    expect(find.descendant(of: find.byKey(const Key('costi')), matching: find.text('Totale')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(guida.ferma);
    expect(guida.statistiche, isNull);
  });

  testWidgets('un cartello con tutto, stretto: le icone si stringono, e chi ascolta sente anche il parcheggio', (
    tester,
  ) async {
    const area = AreaServizio(
      id: 'tutto',
      punto: Punto(42, 12),
      nome: 'Valle dei Castagni Ovest',
      servizi: {
        Servizio.ricarica,
        Servizio.benzina,
        Servizio.gpl,
        Servizio.metano,
        Servizio.ristorante,
        Servizio.bar,
        Servizio.bagni,
        Servizio.market,
      },
    );
    final maniglia = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: const Scaffold(
          body: Center(
            child: SizedBox(width: 230, child: CartelloArea(area: area, metri: 128000)),
          ),
        ),
      ),
    );
    // Nessuna riga che esce dal cartello.
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.shopping_basket_rounded), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(CartelloArea)).label,
      allOf(contains('parcheggio'), contains('ricarica'), contains('carburante GPL e Metano'), contains('market')),
    );
    maniglia.dispose();
  });

  testWidgets("le icone dei cartelli per lo schermo dell'auto: una per servizio, e le statistiche", (tester) async {
    final icone = (await tester.runAsync(iconeCartelli))!;
    expect(icone.keys, [for (final s in ServizioCartello.values) 'cartello-${s.name}', immagineStatistiche]);
    // PNG veri, non vuoti.
    for (final png in icone.values) {
      expect(png.sublist(1, 4), [0x50, 0x4E, 0x47]);
      expect(png.length, greaterThan(100));
    }
  });
}
