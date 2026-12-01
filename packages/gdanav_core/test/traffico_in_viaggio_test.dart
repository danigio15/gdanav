import 'dart:convert';

import 'package:gdanav_core/gdanav_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/* ── «Sto bloccato nel traffico ma la linea è verde» ─────────────────────
 *
 * Coi percorsi di TomTom le code arrivavano solo alla partenza: in viaggio
 * il traffico non si rileggeva (si sarebbe sommato due volte), e la coda in
 * cui si era entrati dopo non c'era. Qui i conti: la strada che resta
 * rifatta da TomTom e rimessa sul percorso in uso, e la coda vista
 * dall'auto ferma su una strada veloce. Strade e luoghi inventati. */

/// Una strada dritta verso nord di [km], un punto ogni cento metri, con i
/// tempi di TomTom (traffico dentro) a [kmh].
PercorsoCalcolato dirittaTomTom(double km, {double kmh = 100, double lat0 = 44, List<Coda> code = const []}) {
  final n = (km * 10).round();
  final punti = [for (var i = 0; i <= n; i++) Punto(lat0 + i * 0.0009, 10)];
  final linea = Linea(punti);
  return PercorsoCalcolato(
    punti: punti,
    tratti: [
      for (var i = 1; i < punti.length; i++)
        Tratto(lunghezzaM: linea.cumulate[i] - linea.cumulate[i - 1], velocitaKmh: kmh),
    ],
    manovre: [
      Manovra(istruzione: 'Parti', lunghezzaM: linea.lunghezzaM, secondi: 0, inizio: 0, tipo: 1),
    ],
    code: code,
    ritardoTraffico: code.fold(Duration.zero, (t, c) => t + c.ritardo),
    trafficoVero: true,
  );
}

/// Una rotta come le manda TomTom, sui [punti]: [secondi] in tutto (e
/// [senzaTraffico] senza), e una coda dal punto [codaDa] al punto [codaA].
Map<String, Object?> rottaFinta(
  List<Punto> punti, {
  required double secondi,
  required double senzaTraffico,
  int codaDa = 0,
  int codaA = 15,
  int ritardoCoda = 360,
}) {
  final lunghezza = Linea(punti).lunghezzaM;
  return {
    'routes': [
      {
        'summary': {
          'lengthInMeters': lunghezza.round(),
          'travelTimeInSeconds': secondi.round(),
          'noTrafficTravelTimeInSeconds': senzaTraffico.round(),
          'trafficDelayInSeconds': ritardoCoda,
        },
        'legs': [
          {
            'points': [
              for (final p in punti) {'latitude': p.lat, 'longitude': p.lon},
            ],
          },
        ],
        'sections': [
          {
            'sectionType': 'TRAFFIC',
            'startPointIndex': codaDa,
            'endPointIndex': codaA,
            'simpleCategory': 'JAM',
            'magnitudeOfDelay': 3,
            'delayInSeconds': ritardoCoda,
            'effectiveSpeedInKmh': 4,
          },
        ],
        'guidance': {
          'instructions': [
            {
              'pointIndex': 0,
              'routeOffsetInMeters': 0,
              'travelTimeInSeconds': 0,
              'maneuver': 'DEPART',
              'message': 'Parti'
            },
            {
              'pointIndex': punti.length - 1,
              'routeOffsetInMeters': lunghezza.round(),
              'travelTimeInSeconds': secondi.round(),
              'maneuver': 'ARRIVE',
              'message': 'Sei arrivato',
            },
          ],
        },
      },
    ],
  };
}

void main() {
  group('la strada che resta, rifatta da TomTom', () {
    test('si chiede passando dai suoi punti, col traffico, e la coda in cui si è parte da dove si è', () async {
      final percorso = dirittaTomTom(20);
      final davanti = restoDelPercorso(percorso, 5000);
      final chieste = <http.Request>[];
      final client = MockClient((r) async {
        chieste.add(r);
        return http.Response(jsonEncode(rottaFinta(davanti, secondi: 900, senzaTraffico: 540)), 200);
      });
      final rifatto = await ClienteTomTom('prova', client: client).trafficoDavanti(davanti);
      expect(chieste, hasLength(1));
      final r = chieste.single;
      expect(r.method, 'POST');
      final q = r.url.queryParametersAll;
      expect(q['computeTravelTimeFor'], ['all']);
      expect(q['traffic'], ['true']);
      expect(q['sectionType'], contains('traffic'));
      expect(q['maxAlternatives'], isNull, reason: 'una strada sola, la stessa');
      final appoggio = (jsonDecode(r.body) as Map)['supportingPoints'] as List;
      expect(appoggio, hasLength(davanti.length));
      expect(appoggio.length, lessThanOrEqualTo(ClienteTomTom.puntiDiAppoggio));
      // La coda dalla sezione che comincia al punto zero: sotto l'auto.
      expect(rifatto!.code.single.daM, 0);
      expect(rifatto.code.single.livello, 3);
      expect(rifatto.ritardoTraffico, const Duration(minutes: 6));
    });

    test('una strada lunga si rimanda diradata, entro i punti che TomTom accetta', () async {
      final percorso = dirittaTomTom(120);
      final davanti = restoDelPercorso(percorso, 1000);
      expect(davanti.length, greaterThan(ClienteTomTom.puntiDiAppoggio));
      late List appoggio;
      final client = MockClient((r) async {
        appoggio = (jsonDecode(r.body) as Map)['supportingPoints'] as List;
        return http.Response(jsonEncode(rottaFinta(davanti, secondi: 5000, senzaTraffico: 4000)), 200);
      });
      await ClienteTomTom('prova', client: client).trafficoDavanti(davanti);
      expect(appoggio, hasLength(ClienteTomTom.puntiDiAppoggio));
      expect((appoggio.last as Map)['latitude'], davanti.last.lat);
    });
  });

  group('conTrafficoDavanti', () {
    // Partiti senza code: 20 km a 100 all'ora, dodici minuti. Dopo cinque km
    // TomTom dice una coda ferma di un chilometro e mezzo proprio lì.
    final inUso = dirittaTomTom(20, code: [
      const Coda(daM: 2000, aM: 3000, ritardo: Duration(minutes: 2), livello: 2),
    ]);
    final fatti = 5000.0;
    final davanti = restoDelPercorso(inUso, fatti);
    final rifatto = ClienteTomTom.leggi(
      (rottaFinta(davanti, secondi: 900, senzaTraffico: 540)['routes'] as List).first as Map<String, Object?>,
    );

    test('le code nuove sono in metri del percorso in uso, dal punto in cui si è', () {
      final p = conTrafficoDavanti(inUso, rifatto, percorsiM: fatti)!;
      expect(p.punti, same(inUso.punti), reason: 'la strada è la stessa');
      // Quella di prima, dietro, non c'è più; quella nuova parte da qui.
      expect(p.code, hasLength(1));
      expect(p.code.single.daM, closeTo(fatti, 1));
      expect(p.code.single.aM, closeTo(fatti + Linea(davanti.sublist(0, 16)).lunghezzaM, 5));
      expect(p.code.single.livello, 3);
      expect(p.trafficoDaM, fatti);
      expect(p.ritardoTraffico, const Duration(minutes: 6));
      expect(p.trafficoVero, isTrue);
      expect(TrafficoTomTom.haGiaIlTraffico(p), isTrue, reason: 'resta un percorso coi tempi di TomTom');
    });

    test('i tempi dietro restano, quelli davanti sono di TomTom: l\'arrivo si sposta una volta sola', () {
      final p = conTrafficoDavanti(inUso, rifatto, percorsiM: fatti)!;
      final dietro = Duration(seconds: (fatti / (100 / 3.6)).round());
      expect(p.durata.inSeconds, closeTo((dietro + const Duration(seconds: 900)).inSeconds, 2));
      // Riletto di nuovo con la stessa risposta: non si somma niente.
      final ancora = conTrafficoDavanti(p, rifatto, percorsiM: fatti)!;
      expect(ancora.durata.inSeconds, closeTo(p.durata.inSeconds, 1));
      expect(ancora.code, hasLength(1));
      // La guida, da dove si è: quindici minuti che restano, sei di traffico.
      final g = Guida(p);
      final a = g.aggiorna(Punto(inUso.punti[50].lat, inUso.punti[50].lon));
      expect(a.restante.inSeconds, closeTo(900, 5));
      expect(a.ritardoTraffico.inSeconds, closeTo(360, 5));
    });

    test('il rallentamento sparso vale da dove lo si è riletto, non da tutto il viaggio', () {
      // Sei minuti nella coda e due sparsi lungo il resto.
      final conSparso = ClienteTomTom.leggi(
        (rottaFinta(davanti, secondi: 1020, senzaTraffico: 540)['routes'] as List).first as Map<String, Object?>,
      );
      expect(conSparso.ritardoTraffico, const Duration(minutes: 8));
      final p = conTrafficoDavanti(inUso, conSparso, percorsiM: fatti)!;
      final a = Guida(p).aggiorna(Punto(inUso.punti[50].lat, inUso.punti[50].lon));
      expect(a.ritardoTraffico.inSeconds, closeTo(480, 5));
    });

    test('TomTom ha preso un\'altra strada: non si tocca niente', () {
      // A metà si sposta di un chilometro a est e poi torna.
      final storta = [
        for (final (i, q) in davanti.indexed) i > 40 && i < 90 ? Punto(q.lat, q.lon + 0.012) : q,
      ];
      final altra = ClienteTomTom.leggi(
        (rottaFinta(storta, secondi: 900, senzaTraffico: 540)['routes'] as List).first as Map<String, Object?>,
      );
      expect(conTrafficoDavanti(inUso, altra, percorsiM: fatti), isNull);
      // Un pezzo solo della strada (si ferma a metà): neanche.
      final corta = ClienteTomTom.leggi(
        (rottaFinta(davanti.sublist(0, 60), secondi: 500, senzaTraffico: 300)['routes'] as List).first
            as Map<String, Object?>,
      );
      expect(conTrafficoDavanti(inUso, corta, percorsiM: fatti), isNull);
    });

    test('un percorso col traffico rimesso sopra (Valhalla) non si tocca qui', () {
      final valhalla = dirittaTomTom(20).conTraffico(const []);
      expect(valhalla.senzaTraffico, isNotNull);
      expect(conTrafficoDavanti(valhalla, rifatto, percorsiM: fatti), isNull);
    });
  });

  group('strada veloce', () {
    test('dal limite: a 90 sì, a 50 (in città, un semaforo) no', () {
      final p = dirittaTomTom(2);
      final veloce = PercorsoCalcolato(punti: p.punti, tratti: p.tratti, manovre: p.manovre, limiti: [
        for (var i = 0; i < p.punti.length - 1; i++) i < 10 ? 50 : 90,
      ]);
      expect(stradaVeloce(veloce, 500), isFalse);
      expect(stradaVeloce(veloce, 1500), isTrue);
    });

    test('dal nome o dal numero della strada, anche col limite basso', () {
      final p = dirittaTomTom(2);
      PercorsoCalcolato con(String strada, String verso) => PercorsoCalcolato(
            punti: p.punti,
            tratti: p.tratti,
            manovre: [
              Manovra(istruzione: '', lunghezzaM: 2000, secondi: 300, inizio: 0, tipo: 8, strada: strada, verso: verso),
            ],
            limiti: List.filled(p.punti.length - 1, 50),
          );
      expect(stradaVeloce(con('Tangenziale Est', ''), 800), isTrue);
      expect(stradaVeloce(con('', 'A99/E99 · Uscita Nord'), 800), isTrue);
      expect(stradaVeloce(con('Via dei Tigli', ''), 800), isFalse);
    });

    test('senza limiti, dalla velocità della manovra', () {
      final p = dirittaTomTom(2);
      PercorsoCalcolato a(double secondi) => PercorsoCalcolato(
            punti: p.punti,
            tratti: p.tratti,
            manovre: [Manovra(istruzione: '', lunghezzaM: 2000, secondi: secondi, inizio: 0, tipo: 8)],
          );
      expect(stradaVeloce(a(90), 500), isTrue, reason: '80 all\'ora');
      expect(stradaVeloce(a(300), 500), isFalse, reason: '24 all\'ora');
    });
  });

  group('la coda vista dall\'auto', () {
    final t0 = DateTime(2026, 11, 2, 8);
    Coda? passo(CodaVistaDallAuto v, int secondi, double kmh, double m,
            {List<Coda> code = const [], bool veloce = true, double lunghezza = 20000}) =>
        v.aggiorna(
          alle: t0.add(Duration(seconds: secondi)),
          velocitaKmh: kmh,
          percorsiM: m,
          lunghezzaPercorsoM: lunghezza,
          code: code,
          stradaVeloce: veloce,
        );

    test('fermi da più di un minuto su una strada veloce: una coda corta sotto l\'auto', () {
      final v = CodaVistaDallAuto();
      for (var s = 0; s < 70; s += 5) {
        expect(passo(v, s, 4, 5000 + s / 10), isNull, reason: 'dopo $s secondi è presto');
      }
      final c = passo(v, 80, 3, 5008)!;
      expect(c.vistaDallAuto, isTrue);
      expect(c.livello, 3);
      expect(c.ritardo, Duration.zero, reason: 'quanto si perde non si sa: l\'arrivo non cambia');
      expect(c.daM, lessThanOrEqualTo(5008));
      expect(c.aM, closeTo(5008 + 250, 1));
      // Finché non cambia niente è la stessa: niente da rimandare.
      expect(passo(v, 85, 2, 5009), same(c));
    });

    test('a un semaforo in città no', () {
      final v = CodaVistaDallAuto();
      for (var s = 0; s <= 120; s += 5) {
        expect(passo(v, s, 0, 800, veloce: false), isNull);
      }
    });

    test('se il traffico dice già una coda lì davanti, vale quella', () {
      final v = CodaVistaDallAuto();
      const vera = [Coda(daM: 5100, aM: 6000, ritardo: Duration(minutes: 4), livello: 3)];
      for (var s = 0; s <= 120; s += 5) {
        expect(passo(v, s, 2, 5000, code: vera), isNull);
      }
      // Una coda lontana (dopo i trecento metri) non conta.
      const lontana = [Coda(daM: 9000, aM: 9500, ritardo: Duration(minutes: 1))];
      final w = CodaVistaDallAuto();
      for (var s = 0; s < 80; s += 5) {
        passo(w, s, 2, 5000, code: lontana);
      }
      expect(passo(w, 80, 2, 5000, code: lontana), isNotNull);
    });

    test('a strappi resta, ripartiti davvero sparisce', () {
      final v = CodaVistaDallAuto();
      for (var s = 0; s <= 80; s += 5) {
        passo(v, s, 3, 5000);
      }
      expect(v.coda, isNotNull);
      // Pochi secondi a 20 all'ora, poi di nuovo fermi: è ancora coda.
      expect(passo(v, 85, 20, 5020), isNotNull);
      expect(passo(v, 90, 4, 5040), isNotNull);
      // A 40 all'ora per un quarto di minuto: ripartiti.
      expect(passo(v, 100, 40, 5100), isNotNull);
      expect(passo(v, 110, 45, 5220), isNotNull);
      expect(passo(v, 116, 45, 5290), isNull);
      expect(v.coda, isNull);
    });

    test('prima della coda un rallentamento breve non azzera il conto', () {
      final v = CodaVistaDallAuto();
      for (var s = 0; s <= 40; s += 5) {
        passo(v, s, 3, 5000);
      }
      passo(v, 45, 15, 5010);
      for (var s = 50; s <= 75; s += 5) {
        passo(v, s, 3, 5030);
      }
      expect(passo(v, 80, 3, 5030), isNotNull);
    });

    test('avanzando piano la si sposta avanti con l\'auto', () {
      final v = CodaVistaDallAuto();
      for (var s = 0; s <= 80; s += 5) {
        passo(v, s, 3, 5000);
      }
      final prima = v.coda!;
      final dopo = passo(v, 140, 8, 5200)!;
      expect(dopo, isNot(same(prima)));
      expect(dopo.aM, greaterThan(5400));
      expect(dopo.daM, lessThanOrEqualTo(5200));
    });
  });
}
