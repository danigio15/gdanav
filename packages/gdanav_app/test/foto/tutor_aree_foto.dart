/// Le fotografie del Tutor coi portali e della prossima area di servizio:
/// i riquadri da soli e la guida in autostrada, sul telefono e di traverso.
/// Non è una prova: è un attrezzo per guardare.
///
/// ```sh
/// cd packages/gdanav_app && flutter test --update-goldens test/foto/tutor_aree_foto.dart
/// ```
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/componenti/avvisi_in_guida.dart';
import 'package:gdanav_app/componenti/prossima_area.dart';
import 'package:gdanav_app/stato/gestore_posizione.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_app/stato/prossima_area.dart';
import 'package:gdanav_app/tema.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../aiuti.dart';

Future<void> _caratteri() async {
  final radice = Platform.environment['FLUTTER_ROOT'];
  if (radice == null || radice.isEmpty) return;
  final cartella = '$radice/bin/cache/artifacts/material_fonts';
  Future<ByteData> leggi(String nome) => File('$cartella/$nome').readAsBytes().then((b) => b.buffer.asByteData());
  for (final famiglia in ['Roboto', 'packages/gdanav_app/Roboto']) {
    final f = FontLoader(famiglia);
    for (final peso in ['Regular', 'Medium', 'Bold', 'Black']) {
      if (File('$cartella/Roboto-$peso.ttf').existsSync()) f.addFont(leggi('Roboto-$peso.ttf'));
    }
    await f.load();
  }
  if (File('$cartella/MaterialIcons-Regular.otf').existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(leggi('MaterialIcons-Regular.otf'))).load();
  }
}

final _dove = Platform.environment['FOTO_TUTOR'] ?? '../../../../collaudo/foto/tutor';

void main() {
  setUp(_caratteri);

  // Dati inventati.
  const colle = AreaServizio(
    id: 'a',
    punto: Punto(0, 0),
    nome: 'Colle Est',
    servizi: {Servizio.diesel, Servizio.benzina, Servizio.gpl, Servizio.ricarica, Servizio.bar, Servizio.bagni},
  );
  const lunga = AreaServizio(
    id: 'c',
    punto: Punto(0, 0),
    nome: 'Valle dei Castagni Ovest',
    servizi: {
      Servizio.carburante,
      Servizio.metano,
      Servizio.ricarica,
      Servizio.bar,
      Servizio.ristorante,
      Servizio.market,
      Servizio.bagni,
    },
  );

  for (final scuro in [false, true]) {
    final luce = scuro ? 'scuro' : 'chiaro';

    testWidgets('i riquadri ($luce)', (tester) async {
      tester.view
        ..physicalSize = const Size(390 * 2, 760 * 2)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      const tratto = TrattoTutor(id: 't', inizio: Punto(44, 11), fine: Punto(44.1, 11), limiteKmh: 130);
      Widget titolo(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Text(
          t,
          style: TextStyle(fontWeight: FontWeight.w700, color: scuro ? Colors.white70 : const Color(0xFF475569)),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: temaGdanav(scuro ? Brightness.dark : Brightness.light),
          home: Scaffold(
            backgroundColor: scuro ? const Color(0xFF1F2937) : const Color(0xFFDCE3EA),
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  titolo('Tutor dai portali: arriva'),
                  const AvvisoTutor(stato: TutorDavanti(tratto, 950)),
                  titolo('Appena entrati: la media dopo 15 secondi'),
                  const AvvisoTutor(stato: DentroTutor(tratto, mediaKmh: null, restantiM: 9400)),
                  titolo('Dentro, media sotto e sopra il limite'),
                  const AvvisoTutor(stato: DentroTutor(tratto, mediaKmh: 121, restantiM: 6200)),
                  const AvvisoTutor(stato: DentroTutor(tratto, mediaKmh: 137, restantiM: 1400)),
                  titolo('Prossima area, nelle info del viaggio, secondo l\'auto'),
                  for (final (auto, area, metri) in [
                    (const Alimentazione.elettrica(), colle, 12300.0),
                    (const Alimentazione.termica(Carburante.gpl), colle, 12300.0),
                    (const Alimentazione.termica(Carburante.benzina), lunga, 41000.0),
                    (const Alimentazione.plugin(Carburante.metano), lunga, 41000.0),
                  ])
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: RigaAreaDelViaggio(area: area, metri: metri, alimentazione: auto),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/riquadri-$luce.png'));
    });

    for (final (nome, lato) in [('telefono', const Size(390, 844)), ('tablet', const Size(1180, 820))]) {
      testWidgets('la guida in autostrada, $nome ($luce)', (tester) async {
        preparaPiattaforma(portachiavi: impostazioniComplete);
        tester.platformDispatcher.platformBrightnessTestValue = scuro ? Brightness.dark : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final strada = dritta(20).punti;
        var ora = DateTime(2026, 10, 14, 10);
        final a = await ambiente(
          tester,
          km: 20,
          orologioGuida: () => ora,
          autovelox: ArchivioAutovelox.leggi(
            ArchivioAutovelox.scrivi(
              const [],
              portali: [
                (strada[3].lat, strada[3].lon, 130, null, RuoloPortale.qualsiasi),
                (strada[12].lat, strada[12].lon, null, null, RuoloPortale.qualsiasi),
              ],
            ),
          ),
          costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
            percorsi: (_) async => dritta(20).conLimiti(List.filled(20, 130)),
            colonnine: ColonnineFinte(),
            profilo: profilo,
            preferenze: preferenze,
          ),
        );
        tester.view
          ..physicalSize = lato * 2
          ..devicePixelRatio = 2;
        ProssimaArea.di(
          a.guida,
          archivio: Future.value(
            ArchivioAree([
              AreaServizio(
                id: 'colle',
                punto: Punto(strada[16].lat, strada[16].lon + 0.0015),
                nome: colle.nome,
                servizi: colle.servizi,
              ),
            ]),
          ),
        );
        await tester.pumpWidget(a.app());
        a.auto.manuale.imposta(90);
        await tester.pump();
        await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.18, 12))));
        await tester.pumpAndSettle();
        final punti = (a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti;
        a.posizione.avvia();
        a.segnalazioni.avvia();
        a.gps.add(Lettura(punti[0]));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.tap(find.text('Avvia'));
        await tester.pumpAndSettle();
        var lat = punti[3].lat + 0.0005;
        for (var i = 0; i < 30; i++) {
          final p = Punto(lat, punti[0].lon);
          a.gps.add(Lettura(p, velocitaMs: 34, rotta: 0));
          a.posizioni.add(p);
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          ora = ora.add(const Duration(seconds: 1));
          lat += 34 / 111320;
        }
        await tester.pump(const Duration(milliseconds: 400));
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/guida-$nome-$luce.png'));
        await tester.runAsync(a.guida.ferma);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
