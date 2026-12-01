/// Le aree di servizio e di sosta di OpenStreetMap per l'archivio dentro
/// l'app (`packages/gdanav_app/assets/aree.json`), con quello che c'è dentro:
///
///     osmium tags-filter italy.osm.pbf nwr/highway=services,rest_area \
///         nwr/amenity=fuel,charging_station,cafe,bar,restaurant,fast_food,food_court,toilets \
///         nwr/shop=convenience,supermarket -o aree.osm.pbf
///     osmium export aree.osm.pbf -f geojsonseq --add-unique-id=type_id \
///         --geometry-types=point,polygon -o aree.geojsonseq
///     dart run tool/aree_osm.dart aree.json aree.geojsonseq [altri…]
///
/// Un'area è `highway=services` (di servizio) o `highway=rest_area` (di
/// sosta), segnata come contorno o come punto; un distributore, una
/// colonnina, un bar… è suo se cade dentro il contorno (o, per un'area
/// segnata come punto, a meno di [raggioPuntoM]). Anche i tag dell'area
/// stessa contano (`toilets=yes`).
///
/// In CI, insieme agli autovelox e alle colonnine, quando il commit contiene
/// «[colonnine]».
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:gdanav_core/gdanav_core.dart';

/// Un'area segnata solo come punto: quello che sta a meno di tanto è suo.
const raggioPuntoM = 150.0;

/// Un'area mentre si legge: il contorno (gli anelli, pari e dispari), o il
/// punto solo.
class AreaLetta {
  AreaLetta(this.id, this.tag, this.punto, this.anelli)
      : servizi = serviziDaTag(tag),
        sud = anelli.isEmpty ? punto.lat : anelli.expand((a) => a).map((p) => p.lat).reduce(math.min),
        nord = anelli.isEmpty ? punto.lat : anelli.expand((a) => a).map((p) => p.lat).reduce(math.max),
        ovest = anelli.isEmpty ? punto.lon : anelli.expand((a) => a).map((p) => p.lon).reduce(math.min),
        est = anelli.isEmpty ? punto.lon : anelli.expand((a) => a).map((p) => p.lon).reduce(math.max);

  final String id;
  final Map<String, Object?> tag;
  final Punto punto;
  final List<List<Punto>> anelli;
  final Set<Servizio> servizi;
  final double sud, nord, ovest, est;

  bool get sosta => tag['highway'] == 'rest_area';

  /// Se [p] è dentro.
  bool contiene(Punto p) {
    if (anelli.isEmpty) return distanzaM(punto, p) <= raggioPuntoM;
    if (p.lat < sud || p.lat > nord || p.lon < ovest || p.lon > est) return false;
    var dentro = false;
    for (final anello in anelli) {
      for (var i = 0, j = anello.length - 1; i < anello.length; j = i++) {
        final a = anello[i], b = anello[j];
        if ((a.lat > p.lat) != (b.lat > p.lat) && p.lon < (b.lon - a.lon) * (p.lat - a.lat) / (b.lat - a.lat) + a.lon) {
          dentro = !dentro;
        }
      }
    }
    return dentro;
  }

  /// Le celle di un centesimo di grado che tocca (allargate per un punto).
  Iterable<(int, int)> celle() sync* {
    final m = anelli.isEmpty ? raggioPuntoM / 111000 * 2 : 0.0;
    for (var r = ((sud - m) * 100).floor(); r <= ((nord + m) * 100).floor(); r++) {
      for (var c = ((ovest - m) * 100).floor(); c <= ((est + m) * 100).floor(); c++) {
        yield (r, c);
      }
    }
  }
}

/// Gli anelli di una geometria GeoJSON (Polygon o MultiPolygon); vuoto per
/// un punto.
List<List<Punto>> anelliDi(Map<String, Object?> g) {
  List<Punto> anello(List a) =>
      [for (final c in a.cast<List>()) Punto((c[1] as num).toDouble(), (c[0] as num).toDouble())];
  return switch (g['type']) {
    'Polygon' => [for (final a in (g['coordinates'] as List).cast<List>()) anello(a)],
    'MultiPolygon' => [
        for (final poligono in (g['coordinates'] as List).cast<List>())
          for (final a in poligono.cast<List>()) anello(a),
      ],
    _ => const [],
  };
}

/// Il punto di una geometria: il punto stesso, o il mezzo del primo anello.
Punto? puntoDi(Map<String, Object?> g) {
  if (g['type'] == 'Point') {
    final c = (g['coordinates'] as List).cast<num>();
    return Punto(c[1].toDouble(), c[0].toDouble());
  }
  final anelli = anelliDi(g);
  if (anelli.isEmpty || anelli.first.isEmpty) return null;
  final a = anelli.first;
  return Punto(
      a.map((p) => p.lat).reduce((x, y) => x + y) / a.length, a.map((p) => p.lon).reduce((x, y) => x + y) / a.length);
}

/// Legge le righe dell'estratto e mette insieme le aree con quello che c'è
/// dentro.
class EstrattoAree {
  final aree = <AreaLetta>[];
  final _cose = <(Punto, Set<Servizio>)>[];

  /// Quello che si è già letto: gli estratti a pezzi ripetono quello che sta
  /// sul confine fra due pezzi, e un'area (o il suo bar) non si conta due volte.
  final _visti = <String>{};

  void leggi(String riga) {
    final testo = riga.replaceAll('\u001e', '').trim();
    if (testo.isEmpty) return;
    final f = jsonDecode(testo) as Map<String, Object?>;
    final tag = ((f['properties'] as Map?) ?? const {}).cast<String, Object?>();
    final g = (f['geometry'] as Map?)?.cast<String, Object?>();
    if (g == null) return;
    final p = puntoDi(g);
    if (p == null) return;
    final id = f['id'];
    if (id != null && !_visti.add('$id')) return;
    if (tag['highway'] == 'services' || tag['highway'] == 'rest_area') {
      if (tag['access'] == 'private' || tag['access'] == 'no') return;
      aree.add(AreaLetta('${f['id'] ?? aree.length}', tag, p, anelliDi(g)));
    } else {
      final s = serviziDaTag(tag);
      if (s.isNotEmpty) _cose.add((p, s));
    }
  }

  /// Le aree finite, con i loro servizi.
  List<AreaServizio> risolvi() {
    final celle = <(int, int), List<AreaLetta>>{};
    for (final a in aree) {
      for (final c in a.celle()) {
        (celle[c] ??= []).add(a);
      }
    }
    for (final (p, s) in _cose) {
      for (final a in celle[((p.lat * 100).floor(), (p.lon * 100).floor())] ?? const <AreaLetta>[]) {
        if (a.contiene(p)) a.servizi.addAll(s);
      }
    }
    // La stessa area segnata come punto e come contorno: il contorno.
    final contorni = [
      for (final a in aree)
        if (a.anelli.isNotEmpty) a
    ];
    final tenute = [
      for (final a in aree)
        if (a.anelli.isNotEmpty ||
            !contorni.any((c) => c.sosta == a.sosta && (c.contiene(a.punto) || distanzaM(c.punto, a.punto) < 300)))
          a,
    ];
    return [
      for (final (i, a) in tenute.indexed)
        AreaServizio(
          id: 'area-$i',
          punto: a.punto,
          sosta: a.sosta,
          nome: ((a.tag['name:it'] ?? a.tag['name']) as String?)?.trim() ?? '',
          servizi: a.servizi,
        ),
    ];
  }
}

Future<void> main(List<String> argomenti) async {
  final estratto = EstrattoAree();
  for (final percorso in argomenti.skip(1)) {
    final righe = File(percorso).openRead().transform(utf8.decoder).transform(const LineSplitter());
    await for (final riga in righe) {
      estratto.leggi(riga);
    }
  }
  final aree = estratto.risolvi();
  // Lo stesso posto da due paesi vicini (gli estratti si sovrappongono).
  final visti = <String>{};
  final tutte = [
    for (final a in aree)
      if (visti.add('${a.punto.lat.toStringAsFixed(4)},${a.punto.lon.toStringAsFixed(4)}')) a,
  ];
  final testo = ArchivioAree.scrivi(tutte);
  await File(argomenti.first).writeAsString(testo);
  final servizio = tutte.where((a) => !a.sosta).length;
  stdout.writeln('::notice title=Aree::$servizio di servizio '
      '(${tutte.where((a) => !a.sosta && a.carburante).length} col carburante), '
      '${tutte.length - servizio} di sosta, ${testo.length ~/ 1024} kB');
  if (tutte.length < 100) {
    stdout.writeln('::error title=Aree::troppo poche, qualcosa non va');
    exitCode = 1;
  }
}
