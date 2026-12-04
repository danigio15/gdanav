import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../geo/geo.dart';
import '../percorso/valhalla.dart';
import 'ritardo_traffico.dart';

/// Il traffico di adesso sul percorso, da TomTom: il percorso di Valhalla
/// si fa rifare a TomTom passando dagli stessi punti (`supportingPoints`),
/// col traffico; TomTom dice il ritardo e dove sono le code (le sezioni
/// `TRAFFIC`), che si riportano sui metri del nostro percorso. Una richiesta
/// per percorso (piano gratuito: 2.500 al giorno).
class TrafficoTomTom {
  TrafficoTomTom(this.chiave, {http.Client? client}) : _http = client ?? http.Client();

  final String chiave;
  final http.Client _http;

  /// Quanti punti al massimo si mandano: di più TomTom non ne vuole.
  static const massimoPunti = 1500;

  /// Il percorso coi tempi del traffico di adesso e le sue code; se TomTom
  /// non risponde, eccezione (chi chiama tiene il percorso com'era).
  ///
  /// Un percorso coi tempi del traffico già dentro e niente da cui
  /// ripartire ([PercorsoCalcolato.senzaTraffico] vuoto: quello di TomTom)
  /// torna com'è. Rileggerci sopra il traffico lo contava due volte: le code
  /// rallentavano tempi che le avevano già.
  Future<PercorsoCalcolato> applica(PercorsoCalcolato percorso) async {
    if (haGiaIlTraffico(percorso)) return percorso;
    final p = percorso.base;
    if (p.punti.length < 2) return p;
    final punti = _dirada(p.punti);
    final da = punti.first, a = punti.last;
    final uri = Uri.parse(
      'https://api.tomtom.com/routing/1/calculateRoute/${da.lat},${da.lon}:${a.lat},${a.lon}/json',
    ).replace(queryParameters: {
      'key': chiave,
      'traffic': 'true',
      'sectionType': 'traffic',
      'routeRepresentation': 'polyline',
      'computeTravelTimeFor': 'all',
      'travelMode': 'car',
    });
    final r = await _http
        .post(
          uri,
          headers: {'content-type': 'application/json'},
          body: jsonEncode({
            'supportingPoints': [
              for (final q in punti) {'latitude': q.lat, 'longitude': q.lon},
            ],
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('TomTom traffico: ${r.statusCode}');
    final json = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;
    // Le code per la mappa e i tempi dove sono; il ritardo di tutto il
    // percorso (code più rallentamento sparso) per l'arrivo.
    return p.conTraffico(codeDa(json, p.punti), totale: totaleDa(json));
  }

  /// I tempi di [p] vengono già col traffico dal motore dei percorsi
  /// (TomTom): non c'è un percorso senza traffico su cui rimetterlo.
  static bool haGiaIlTraffico(PercorsoCalcolato p) => p.trafficoVero && p.senzaTraffico == null;

  /// Quanto si perde in tutto per il traffico, dal sommario della prima
  /// rotta; `null` se la risposta non ha sommario.
  static Duration? totaleDa(Map<String, Object?> json) {
    final rotta = ((json['routes'] as List?) ?? const []).whereType<Map>().firstOrNull;
    final sommario = (rotta?['summary'] as Map?)?.cast<String, Object?>();
    return sommario == null ? null : ritardoDalSommario(sommario);
  }

  /// Le code della risposta di `calculateRoute`, in metri sul percorso di
  /// [nostri] punti.
  static List<Coda> codeDa(Map<String, Object?> json, List<Punto> nostri) {
    final rotta = ((json['routes'] as List?) ?? const []).whereType<Map>().firstOrNull;
    if (rotta == null) return const [];
    final loro = <Punto>[
      for (final leg in ((rotta['legs'] as List?) ?? const []).whereType<Map>())
        for (final q in ((leg['points'] as List?) ?? const []).whereType<Map>())
          Punto((q['latitude'] as num).toDouble(), (q['longitude'] as num).toDouble()),
    ];
    if (loro.isEmpty) return const [];
    final linea = Linea(nostri);
    double metri(int i) => linea.proietta(loro[i.clamp(0, loro.length - 1)]).lungoM;

    final code = <Coda>[];
    final sezioni = ((rotta['sections'] as List?) ?? const []).whereType<Map>().toList()
      ..sort((x, y) => ((x['startPointIndex'] as num?) ?? 0).compareTo((y['startPointIndex'] as num?) ?? 0));
    for (final s in sezioni) {
      if ('${s['sectionType']}' != 'TRAFFIC') continue;
      final i0 = (s['startPointIndex'] as num?)?.toInt(), i1 = (s['endPointIndex'] as num?)?.toInt();
      if (i0 == null || i1 == null || i1 <= i0) continue;
      final daM = metri(i0);
      final aM = metri(i1);
      if (aM <= daM) continue;
      final categoria = '${s['simpleCategory'] ?? ''}';
      final grandezza = (s['magnitudeOfDelay'] as num?)?.toInt() ?? 0;
      final ritardo = ((s['delayInSeconds'] as num?) ?? 0).round();
      final velocita = (s['effectiveSpeedInKmh'] as num?)?.toDouble();
      // Dove non si perde tempo e si va spediti (chiusure dall'altra parte)
      // non c'è niente da colorare. I lavori sì, anche se si scorre: «in
      // autostrada ho incontrato diversi tratti con lavori in corso ma non ho
      // mai avuto un avviso». Restano un rallentamento (il livello più
      // leggero), e la guida li dice a voce prima di arrivarci.
      final scorre = ritardo < 30 && (velocita == null || velocita >= 50);
      if (scorre && categoria != 'ROAD_WORK') continue;
      // «Chiusa» solo se lì non si passa davvero.
      final chiusa = categoria == 'ROAD_CLOSURE' && (velocita == null || velocita < 10);
      final livello = chiusa
          ? 4
          : scorre
              ? 1
              : math.max(
                  1,
                  math.min(
                      3, grandezza > 0 && grandezza < 4 ? grandezza : _livelloDaVelocita(velocita, ritardo, aM - daM)),
                );
      code.add(Coda(
        daM: daM,
        aM: aM,
        ritardo: Duration(seconds: ritardo),
        velocitaKmh: velocita,
        livello: livello,
        tipo: switch (categoria) {
          'ROAD_WORK' => 'Lavori',
          'ROAD_CLOSURE' => chiusa ? 'Strada chiusa' : 'Lavori',
          _ => null,
        },
      ));
    }
    return code;
  }

  /// Quanto è grave una coda di cui TomTom non dice la grandezza: dalla
  /// velocità, o dai secondi persi per chilometro.
  static int _livelloDaVelocita(double? kmh, int ritardo, double metri) {
    if (kmh != null) return kmh < 15 ? 3 : (kmh < 35 ? 2 : 1);
    final alKm = metri > 0 ? ritardo / (metri / 1000) : 0;
    return alKm > 120 ? 3 : (alKm > 40 ? 2 : 1);
  }

  /// Un punto ogni tanto, al più [massimoPunti], sempre il primo e l'ultimo.
  static List<Punto> _dirada(List<Punto> p) {
    if (p.length <= massimoPunti) return p;
    final passo = (p.length - 1) / (massimoPunti - 1);
    return [for (var k = 0; k < massimoPunti; k++) p[(k * passo).round().clamp(0, p.length - 1)]];
  }
}
