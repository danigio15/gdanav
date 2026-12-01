import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/auto/ponte_auto.dart';
import 'package:gdanav_app/mappa/ponte_3d.dart';
import 'package:gdanav_app/stato/gestore_guida.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_core/gdanav_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'aiuti.dart';

/* ── «Sto bloccato nel traffico ma la linea è verde» ─────────────────────
 *
 * Coi percorsi di TomTom il traffico non si rileggeva mai in viaggio: le
 * code nate dopo la partenza, e quella in cui si era entrati, non c'erano.
 * Adesso ogni due minuti (uno se si va piano o c'è una coda vicina) si
 * chiede a TomTom la strada che resta, e le sue code e i suoi tempi vanno al
 * posto di quelli davanti: il nastro, il «+N min», l'arrivo, la scena 3D e
 * l'auto. E fermi su una strada veloce la coda la si vede subito. */

/// Un percorso come quelli di TomTom (tempi col traffico dentro, niente da
/// cui ripartire) sulla strada dritta di [km] delle prove, coi [limiti].
PercorsoCalcolato tomtomDritta(int km, {int? limite}) {
  final base = dritta(km);
  return PercorsoCalcolato(
    punti: base.punti,
    tratti: base.tratti,
    manovre: [
      Manovra(
        istruzione: 'Parti',
        lunghezzaM: base.lunghezzaM,
        secondi: base.durata.inSeconds.toDouble(),
        inizio: 0,
        tipo: 1,
      ),
    ],
    limiti: limite == null ? base.limiti : List.filled(km, limite),
    trafficoVero: true,
  );
}

/// TomTom finto: rifà la strada passando dai punti che gli si mandano, a
/// 120 all'ora più [ritardo] secondi in una coda ferma dal punto zero (dove
/// si è) al primo punto dopo. [storta]: fa un'altra strada, a est. [cancello]:
/// risponde solo quando lo si apre.
class TomTomFinto {
  TomTomFinto({this.ritardo = 360});

  int ritardo;
  var storta = false;
  Completer<void>? cancello;
  final chieste = <http.Request>[];

  ClienteTomTom get cliente => ClienteTomTom('prova', client: MockClient(_risponde));

  Future<http.Response> _risponde(http.Request r) async {
    chieste.add(r);
    if (cancello case final c?) await c.future;
    final appoggio = ((jsonDecode(r.body) as Map)['supportingPoints'] as List).cast<Map>();
    final punti = [
      for (final (i, p) in appoggio.indexed)
        Punto(
          (p['latitude'] as num).toDouble(),
          (p['longitude'] as num).toDouble() + (storta && i > 0 && i < appoggio.length - 1 ? 0.03 : 0),
        ),
    ];
    final lunghezza = Linea(punti).lunghezzaM;
    final senza = lunghezza / (120 / 3.6);
    final rotta = {
      'summary': {
        'lengthInMeters': lunghezza.round(),
        'travelTimeInSeconds': (senza + ritardo).round(),
        'noTrafficTravelTimeInSeconds': senza.round(),
        'trafficDelayInSeconds': ritardo,
      },
      'legs': [
        {
          'points': [
            for (final p in punti) {'latitude': p.lat, 'longitude': p.lon},
          ],
        },
      ],
      'sections': [
        if (ritardo > 0)
          {
            'sectionType': 'TRAFFIC',
            'startPointIndex': 0,
            'endPointIndex': 1,
            'simpleCategory': 'JAM',
            'magnitudeOfDelay': 3,
            'delayInSeconds': ritardo,
            'effectiveSpeedInKmh': 5,
          },
      ],
      'guidance': {
        'instructions': [
          {
            'pointIndex': 0,
            'routeOffsetInMeters': 0,
            'travelTimeInSeconds': 0,
            'maneuver': 'DEPART',
            'message': 'Parti',
          },
          {
            'pointIndex': punti.length - 1,
            'routeOffsetInMeters': lunghezza.round(),
            'travelTimeInSeconds': (senza + ritardo).round(),
            'maneuver': 'ARRIVE',
            'message': 'Sei arrivato',
          },
        ],
      },
    };
    return http.Response(
      jsonEncode({
        'routes': [rotta],
      }),
      200,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canale = MethodChannel('gdanav/schermo_auto');

  /// Un ambiente con un viaggio di TomTom pronto, l'orologio finto della
  /// guida e TomTom finto.
  Future<({Ambiente a, TomTomFinto tomtom, void Function(Duration) avanti, DateTime Function() ora})> pronti(
    WidgetTester tester, {
    int? limite,
  }) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    var adesso = DateTime(2026, 11, 2, 8);
    final percorso = tomtomDritta(20, limite: limite);
    final a = await ambiente(
      tester,
      km: 20,
      orologioGuida: () => adesso,
      costruisci: (_, profilo, preferenze, _) => PianificatoreViaggio(
        percorsi: (_) async => percorso,
        colonnine: ColonnineFinte(),
        profilo: profilo,
        preferenze: preferenze,
      ),
    );
    final tomtom = TomTomFinto();
    a.viaggio.tomtom = tomtom.cliente;
    a.auto.manuale.imposta(90);
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(42.18, 12))));
    expect(TrafficoTomTom.haGiaIlTraffico((a.viaggio.stato as ViaggioPronto).viaggio.percorso), isTrue);
    return (a: a, tomtom: tomtom, avanti: (Duration d) => adesso = adesso.add(d), ora: () => adesso);
  }

  /// Una lettura del GPS a [km] dalla partenza, a [ms] metri al secondo.
  Future<void> lettura(WidgetTester tester, Ambiente a, DateTime alle, double km, {double ms = 30}) async {
    a.posizioni.add(PuntoInMoto(42 + km * 0.009, 12, rotta: 0, velocitaMs: ms, alle: alle, precisioneM: 5));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump();
  }

  testWidgets('ogni due minuti la strada che resta da TomTom: la coda nuova, i minuti e l\'arrivo, una volta sola', (
    tester,
  ) async {
    final p = await pronti(tester);
    final a = p.a, tomtom = p.tomtom;
    final prima = a.viaggio.stato as ViaggioPronto;
    expect(prima.viaggio.percorso.code, isEmpty);

    // Fuori dalla guida niente richieste.
    await tester.runAsync(a.guida.aggiornaTraffico);
    expect(tomtom.chieste, isEmpty);

    a.guida.avvia();
    await lettura(tester, a, p.ora(), 0.5);
    p.avanti(const Duration(seconds: 60));
    await lettura(tester, a, p.ora(), 0.6);
    p.avanti(const Duration(seconds: 59));
    await lettura(tester, a, p.ora(), 0.7);
    expect(tomtom.chieste, isEmpty, reason: 'prima dei due minuti non si chiede');
    expect(a.guida.minutiDiTraffico, 0);
    final arrivoPrima = a.guida.arrivoAlle!;

    p.avanti(const Duration(seconds: 1));
    await lettura(tester, a, p.ora(), 0.7);
    expect(tomtom.chieste, hasLength(1));
    // La stessa strada da dove si è, coi tempi di tutto e le code.
    final q = tomtom.chieste.single.url.queryParametersAll;
    expect(q['computeTravelTimeFor'], ['all']);
    expect(q['sectionType'], contains('traffic'));
    final appoggio = (jsonDecode(tomtom.chieste.single.body) as Map)['supportingPoints'] as List;
    expect((appoggio.first as Map)['latitude'], closeTo(42 + 0.7 * 0.009, 1e-4));

    final dopo = a.viaggio.stato as ViaggioPronto;
    expect(dopo, isNot(same(prima)));
    final percorso = dopo.viaggio.percorso;
    expect(percorso.punti, same(prima.viaggio.percorso.punti), reason: 'la strada è la stessa');
    // La coda in cui si è: comincia sotto l'auto, al metro di adesso.
    final fatti = a.guida.avanzamento!.percorsiM;
    expect(percorso.code.single.daM, closeTo(fatti, 15));
    expect(percorso.code.single.livello, 3);
    expect(a.guida.minutiDiTraffico, 6);
    expect(a.guida.arrivoAlle!.difference(arrivoPrima).inSeconds, closeTo(360, 30));
    final durataDopo = percorso.durata;
    expect((durataDopo - prima.viaggio.percorso.durata).inSeconds, closeTo(360, 30));

    // Con la coda a due passi si rilegge ogni minuto.
    expect(a.guida.intervalloTrafficoAdesso, GestoreGuida.intervalloTrafficoVicino);
    p.avanti(const Duration(seconds: 30));
    await lettura(tester, a, p.ora(), 0.75);
    expect(tomtom.chieste, hasLength(1));
    p.avanti(const Duration(seconds: 30));
    await lettura(tester, a, p.ora(), 0.8);
    expect(tomtom.chieste, hasLength(2));
    // Stessa coda, stessi minuti: niente si somma.
    final ancora = (a.viaggio.stato as ViaggioPronto).viaggio.percorso;
    expect(ancora.code, hasLength(1));
    expect((ancora.durata - durataDopo).inSeconds.abs(), lessThan(30));
    expect(a.guida.minutiDiTraffico, 6);
    expect((a.viaggio.stato as ViaggioPronto).arrivoAlle!.difference(dopo.arrivoAlle!).inSeconds.abs(), lessThan(30));

    // La coda è finita: zero minuti, il nastro torna libero.
    tomtom.ritardo = 0;
    p.avanti(const Duration(seconds: 60));
    await lettura(tester, a, p.ora(), 0.9);
    expect(tomtom.chieste, hasLength(3));
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso.code, isEmpty);
    expect(a.guida.minutiDiTraffico, 0);
    expect(a.guida.intervalloTrafficoAdesso, GestoreGuida.intervalloTraffico);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('piano da mezzo minuto: si rilegge ogni minuto', (tester) async {
    final p = await pronti(tester);
    final a = p.a, tomtom = p.tomtom;
    tomtom.ritardo = 0;
    a.guida.avvia();
    await lettura(tester, a, p.ora(), 0.5, ms: 3);
    expect(a.guida.intervalloTrafficoAdesso, GestoreGuida.intervalloTraffico);
    p.avanti(const Duration(seconds: 30));
    await lettura(tester, a, p.ora(), 0.55, ms: 3);
    expect(a.guida.intervalloTrafficoAdesso, GestoreGuida.intervalloTrafficoVicino);
    p.avanti(const Duration(seconds: 29));
    await lettura(tester, a, p.ora(), 0.6, ms: 3);
    expect(tomtom.chieste, isEmpty);
    p.avanti(const Duration(seconds: 1));
    await lettura(tester, a, p.ora(), 0.6, ms: 3);
    expect(tomtom.chieste, hasLength(1));
    // Si riparte: di nuovo ogni due minuti.
    await lettura(tester, a, p.ora(), 0.7, ms: 30);
    expect(a.guida.intervalloTrafficoAdesso, GestoreGuida.intervalloTraffico);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('una richiesta alla volta, e se TomTom fa un\'altra strada non si tocca niente', (tester) async {
    final p = await pronti(tester);
    final a = p.a, tomtom = p.tomtom;
    a.guida.avvia();
    await lettura(tester, a, p.ora(), 0.5);
    tomtom.cancello = Completer<void>();
    final uno = a.guida.aggiornaTraffico();
    final due = a.guida.aggiornaTraffico();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    expect(tomtom.chieste, hasLength(1), reason: 'mai due insieme');
    // Nemmeno quella del giro dei due minuti, finché la prima è in volo.
    p.avanti(const Duration(minutes: 3));
    await lettura(tester, a, p.ora(), 0.6);
    expect(tomtom.chieste, hasLength(1));
    tomtom.cancello!.complete();
    await tester.runAsync(() => Future.wait([uno, due]));
    expect(tomtom.chieste, hasLength(1));
    tomtom.cancello = null;

    final prima = a.viaggio.stato as ViaggioPronto;
    tomtom.storta = true;
    await tester.runAsync(a.guida.aggiornaTraffico);
    expect(tomtom.chieste, hasLength(2));
    expect(a.viaggio.stato, same(prima), reason: 'un\'altra strada: resta il traffico di prima');
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('le code nuove arrivano alla scena 3D e all\'auto', (tester) async {
    final chiamate = <MethodCall>[];
    final messaggero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messaggero.setMockMethodCallHandler(canale, (c) async {
      chiamate.add(c);
      return null;
    });
    addTearDown(() => messaggero.setMockMethodCallHandler(canale, null));
    final p = await pronti(tester);
    final a = p.a;
    final ponte = PonteAuto(viaggio: a.viaggio, guida: a.guida, posizione: a.posizione, canale: canale)..avvia();
    addTearDown(ponte.ferma);
    var notifiche = 0;
    a.viaggio.addListener(() => notifiche++);
    a.guida.avvia();
    await lettura(tester, a, p.ora(), 0.5);
    final primaGuida = chiamate.lastWhere((c) => c.method == 'guida').arguments as Map;
    expect(primaGuida['traffico_minuti'], 0);
    expect(primaGuida.containsKey('striscia'), isFalse);

    await tester.runAsync(a.guida.aggiornaTraffico);
    expect(notifiche, greaterThan(0), reason: 'chi ascolta il viaggio (la scena 3D) lo rimanda');
    final v = (a.viaggio.stato as ViaggioPronto).viaggio;
    // La scena 3D: il percorso con la coda, in metri del percorso, rossa.
    final scena = msgPercorso(v);
    final code = (scena['code'] as List).cast<List>();
    expect(code, hasLength(1));
    expect(code.single[0], closeTo(500, 20));
    expect(code.single[2], 3);
    // L'auto: le code sulla mappa, i minuti e la striscia.
    await lettura(tester, a, p.ora(), 0.51);
    final sorgenti = chiamate.lastWhere((c) => c.method == 'sorgenti').arguments as Map;
    final sullaMappa = jsonDecode((sorgenti['dati'] as Map)['gdanav-code'] as String) as Map;
    expect(sullaMappa['features'] as List, hasLength(1));
    final guida = chiamate.lastWhere((c) => c.method == 'guida').arguments as Map;
    expect(guida['traffico_minuti'], 6);
    expect(guida['striscia'], isNotNull);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('fermi in tangenziale senza code: la coda vista dall\'auto, finché non si riparte', (tester) async {
    final p = await pronti(tester, limite: 90);
    final a = p.a, tomtom = p.tomtom;
    // TomTom non sa ancora niente.
    tomtom.ritardo = 0;
    a.guida.avvia();
    for (var s = 0; s <= 70; s += 10) {
      await lettura(tester, a, p.ora(), 5, ms: 1);
      p.avanti(const Duration(seconds: 10));
    }
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso.code, isEmpty, reason: 'un minuto non basta');
    p.avanti(const Duration(seconds: 10));
    await lettura(tester, a, p.ora(), 5.001, ms: 1);
    final percorso = (a.viaggio.stato as ViaggioPronto).viaggio.percorso;
    final vista = percorso.code.single;
    expect(vista.vistaDallAuto, isTrue);
    expect(vista.livello, 3);
    final fatti = a.guida.avanzamento!.percorsiM;
    expect(vista.daM, lessThanOrEqualTo(fatti));
    expect(vista.aM, greaterThan(fatti + 200));
    // Il nastro (scena 3D) la colora, l'arrivo non cambia.
    expect((msgPercorso((a.viaggio.stato as ViaggioPronto).viaggio)['code'] as List), hasLength(1));
    expect(a.guida.minutiDiTraffico, 0);

    // Ripartiti: dopo un quarto di minuto sparisce.
    for (var s = 0; s <= 20; s += 5) {
      p.avanti(const Duration(seconds: 5));
      await lettura(tester, a, p.ora(), 5.1 + s * 0.012, ms: 12);
    }
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso.code, isEmpty);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets('fermi a un semaforo in città: niente coda', (tester) async {
    // La strada delle prove: la prima metà in città, a 50.
    final p = await pronti(tester);
    final a = p.a;
    p.tomtom.ritardo = 0;
    a.guida.avvia();
    for (var s = 0; s <= 120; s += 10) {
      await lettura(tester, a, p.ora(), 2, ms: 0);
      p.avanti(const Duration(seconds: 10));
    }
    expect((a.viaggio.stato as ViaggioPronto).viaggio.percorso.code, isEmpty);
    await tester.runAsync(a.guida.ferma);
  });
}
