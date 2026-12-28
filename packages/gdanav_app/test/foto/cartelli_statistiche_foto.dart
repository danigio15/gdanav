/// Le fotografie dei cartelli verdi delle aree di servizio, dell'elenco di
/// tutte quelle che restano sul percorso e delle statistiche del viaggio:
/// i pezzi da soli e dentro la guida, sul telefono. Non è una prova: è un
/// attrezzo per guardare.
///
/// ```sh
/// cd packages/gdanav_app && flutter test --update-goldens test/foto/cartelli_statistiche_foto.dart
/// ```
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/componenti/cartelli_aree.dart';
import 'package:gdanav_app/schermate/statistiche_viaggio.dart';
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

final _dove = Platform.environment['FOTO_CARTELLI'] ?? '../../../../collaudo/foto/cartelli';

// Dati inventati.
const _servizi = <(String, Set<Servizio>)>[
  ('Colle Est', {Servizio.ricarica, Servizio.diesel, Servizio.benzina, Servizio.ristorante}),
  ('Valle Est', {Servizio.ricarica, Servizio.carburante, Servizio.ristorante, Servizio.bagni}),
  ('Pineta Est', {Servizio.ricarica, Servizio.diesel, Servizio.gpl, Servizio.bar}),
  ('Lago Est', {Servizio.benzina, Servizio.diesel, Servizio.metano, Servizio.ristorante, Servizio.market}),
  ('Nord Est', {Servizio.ricarica, Servizio.carburante, Servizio.bar, Servizio.bagni}),
];

void main() {
  setUp(_caratteri);

  // Le icone bianche dei cartelli come le riceve lo schermo dell'auto: le
  // usa la fotografia del pannello dell'auto (`PannelloAutoFoto.kt`).
  testWidgets("le icone dei cartelli per lo schermo dell'auto", (tester) async {
    final icone = (await tester.runAsync(iconeCartelli))!;
    final dove = Directory('$_dove/icone-auto')..createSync(recursive: true);
    for (final MapEntry(:key, :value) in icone.entries) {
      File('${dove.path}/$key.png').writeAsBytesSync(value);
    }
  });

  for (final scuro in [false, true]) {
    final luce = scuro ? 'scuro' : 'chiaro';

    testWidgets('i cartelli e le statistiche da soli ($luce)', (tester) async {
      tester.view
        ..physicalSize = const Size(390 * 2, 800 * 2)
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      Widget titolo(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(
          t,
          style: TextStyle(fontWeight: FontWeight.w700, color: scuro ? Colors.white70 : const Color(0xFF475569)),
        ),
      );
      const statistiche = StatisticheViaggio(
        finQui: RiepilogoViaggio(
          destinazione: 'Nord',
          durata: Duration(hours: 2, minutes: 14, seconds: 37),
          metri: 228400,
          elettrica: true,
          kwh: 41.2,
          consumoStimato: false,
          energia: CostoDellEnergia(
            kwhDaCasa: 29.2,
            euroCasa: 4.38,
            origine: PrezzoDiPartenza.ricarica,
            kwhDalleSoste: 12,
            euroSoste: 8.4,
            sosteStimate: false,
          ),
          soste: [RicaricaInViaggio(dove: 'Colle Est', kwh: 12, euroStimati: 7.8, euroPagati: 8.4)],
          pedaggio: CostoPedaggio(euro: 17.6, km: 210, classe: ClassePedaggio.a, stimato: false),
        ),
        restantiM: 219600,
        massimaKmh: 131,
        inMoto: Duration(hours: 1, minutes: 58),
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: temaGdanav(scuro ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  titolo('Le prossime due aree di servizio'),
                  for (final (i, (nome, servizi)) in _servizi.take(2).indexed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: CartelloArea(
                        area: AreaServizio(id: '$i', punto: const Punto(0, 0), nome: nome, servizi: servizi),
                        metri: [28000.0, 57000.0][i],
                      ),
                    ),
                  titolo('Statistiche di viaggio'),
                  const VistaStatisticheViaggio(statistiche: statistiche),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/pezzi-$luce.png'));
    });

    for (final cosa in ['guida', 'elenco', 'statistiche']) {
      testWidgets('nella guida: $cosa ($luce)', (tester) async {
        preparaPiattaforma(portachiavi: impostazioniComplete);
        tester.platformDispatcher.platformBrightnessTestValue = scuro ? Brightness.dark : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final strada = dritta(60).punti;
        var ora = DateTime(2026, 10, 14, 10);
        final a = await ambiente(
          tester,
          km: 60,
          orologioGuida: () => ora,
          costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
            percorsi: (_) async => dritta(60).conLimiti(List.filled(60, 130)),
            colonnine: ColonnineFinte(),
            profilo: profilo,
            preferenze: preferenze,
          ),
        );
        tester.view
          ..physicalSize = const Size(390, 844) * 2
          ..devicePixelRatio = 2;
        ProssimaArea.di(
          a.guida,
          archivio: Future.value(
            ArchivioAree([
              for (final (i, (nome, servizi)) in _servizi.indexed)
                AreaServizio(
                  id: 'area-$i',
                  punto: Punto(strada[12 + i * 10].lat, strada[12 + i * 10].lon + 0.0015),
                  nome: nome,
                  servizi: servizi,
                ),
            ]),
          ),
        );
        await tester.pumpWidget(a.app());
        a.auto.manuale.imposta(90);
        await tester.pump();
        await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.54, 12))));
        await tester.pumpAndSettle();
        final punti = (a.viaggio.stato as ViaggioPronto).viaggio.percorso.punti;
        a.posizione.avvia();
        a.segnalazioni.avvia();
        a.gps.add(Lettura(punti[0]));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.tap(find.text('Avvia'));
        await tester.pumpAndSettle();
        var lat = punti[0].lat + 0.0005;
        for (var i = 0; i < 95; i++) {
          final p = Punto(lat, punti[0].lon);
          a.gps.add(Lettura(p, velocitaMs: 34, rotta: 0));
          a.posizioni.add(PuntoInMoto(lat, punti[0].lon, velocitaMs: 34, rotta: 0));
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          ora = ora.add(const Duration(seconds: 1));
          lat += 34 / 111320;
        }
        await tester.pump(const Duration(milliseconds: 400));
        if (cosa == 'elenco') {
          await tester.tap(find.byKey(const Key('cartelli-aree')));
          await tester.pumpAndSettle();
        } else if (cosa == 'statistiche') {
          await tester.tap(find.byKey(const Key('apri-statistiche')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/$cosa-$luce.png'));
        if (cosa != 'guida') {
          Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
          await tester.pump(const Duration(milliseconds: 600));
        }
        await tester.runAsync(a.guida.ferma);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
