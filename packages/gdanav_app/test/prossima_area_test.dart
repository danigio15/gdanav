import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/componenti/prossima_area.dart';
import 'package:gdanav_app/stato/gestore_guida.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_app/stato/prossima_area.dart';
import 'package:gdanav_app/stato/scelte_avvisi.dart';
import 'package:gdanav_app/tema.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// Dal campo: «sarebbe carino avere un'indicazione della prossima area di
/// servizio e/o area di sosta, magari con info su cosa c'è». In guida, su
/// una strada veloce: la prossima davanti, quanto manca, cosa c'è.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final strada = dritta(20).punti;
  // A destra (est) di chi va a nord, di [metri].
  Punto aDestra(Punto p, double metri) => Punto(p.lat, p.lon + metri / (111195 * 0.743));

  testWidgets('la prossima area davanti, dalla nostra parte, e poi la successiva', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    // Un'autostrada: il limite a 130 dappertutto.
    final a = await ambiente(
      tester,
      km: 20,
      costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
        percorsi: (_) async => dritta(20).conLimiti(List.filled(20, 130)),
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
    final guida = GestoreGuida(
      viaggio: a.viaggio,
      auto: a.auto,
      posizioni: () => posizioni.stream,
      voce: VoceFinta(),
      avvisi: ScelteAvvisi(),
    );
    addTearDown(guida.dispose);
    final area = ProssimaArea.di(
      guida,
      archivio: Future.value(
        ArchivioAree([
          AreaServizio(
            id: 'colle',
            punto: aDestra(strada[8], 150),
            nome: 'Colle Est',
            servizi: const {Servizio.diesel, Servizio.gpl, Servizio.ricarica, Servizio.bar},
          ),
          // La stessa per chi va al contrario: dall'altra parte, non si dice.
          AreaServizio(id: 'colle-ovest', punto: aDestra(strada[8], -160), nome: 'Colle Ovest'),
          AreaServizio(id: 'pini', punto: aDestra(strada[15], 60), sosta: true, servizi: const {Servizio.bagni}),
        ]),
      ),
    );
    guida.avvia();
    Future<void> qui(Punto p) async {
      posizioni.add(p);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }

    await qui(punti[2]);
    await qui(Punto(punti[2].lat + 0.0003, punti[2].lon));
    expect(area.prossima?.area.id, 'colle');
    expect(area.metri / 1000, closeTo(6, 0.1));
    expect(rigaArea(area.prossima!.area, area.metri), 'Area di servizio Colle Est · 6 km · ⛽ GPL ⚡ ☕');

    // Il riquadro: una riga sola.
    final riga = RigaProssimaArea(area: area.prossima!.area, metri: area.metri);
    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(body: riga),
      ),
    );
    expect(find.text('Colle Est'), findsOneWidget, reason: 'il cartello blu dice già cos\'è');
    expect(find.text('6 km'), findsOneWidget);
    expect(find.text('GPL'), findsOneWidget);
    expect(find.byIcon(Icons.ev_station_rounded), findsOneWidget);
    expect(find.byIcon(Icons.restaurant_rounded), findsNothing);

    // Passata: la prossima è la sosta coi bagni.
    await qui(Punto(punti[9].lat, punti[9].lon));
    expect(area.prossima?.area.titolo, 'Area di sosta');
    expect(rigaArea(area.prossima!.area, area.metri), endsWith('· 🚻'));

    // Dopo l'ultima: niente.
    await qui(Punto(punti[16].lat, punti[16].lon));
    expect(area.prossima, isNull);
    await tester.runAsync(guida.ferma);
    expect(area.prossima, isNull);
  });

  testWidgets('in città (limite a 50, senza autostrada) non si mostra', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester, km: 20);
    a.auto.manuale.imposta(90);
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.18, 12))));
    final punti = (a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti;
    final posizioni = StreamController<Punto>.broadcast();
    addTearDown(posizioni.close);
    final guida = GestoreGuida(
      viaggio: a.viaggio,
      auto: a.auto,
      posizioni: () => posizioni.stream,
      voce: VoceFinta(),
      avvisi: ScelteAvvisi(),
    );
    addTearDown(guida.dispose);
    final area = ProssimaArea.di(
      guida,
      archivio: Future.value(ArchivioAree([AreaServizio(id: 'x', punto: aDestra(strada[6], 100))])),
    );
    guida.avvia();
    for (final p in [punti[2], Punto(punti[2].lat + 0.0003, punti[2].lon)]) {
      posizioni.add(p);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(guida.avanzamento?.limiteKmh, 50);
    expect(area.prossima, isNull);
    await tester.runAsync(guida.ferma);
  });
}
