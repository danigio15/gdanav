import 'package:gdanav_core/gdanav_core.dart';
import 'package:test/test.dart';

import '../tool/aree_osm.dart';

/// La prossima area di servizio (o di sosta) sul percorso, e cosa c'è.
/// Dati inventati, in mezzo al mare.
void main() {
  // Una strada dritta verso nord, 60 km: un punto ogni chilometro circa.
  final punti = [for (var i = 0; i <= 60; i++) Punto(40 + i * 0.009, 20)];
  final linea = Linea(punti);
  // Di lato, di [metri]: a destra (est) andando a nord se positivi.
  Punto aLato(Punto p, double metri) => Punto(p.lat, p.lon + metri / (111195 * 0.766));

  AreaServizio area(String id, Punto p, {bool sosta = false, Set<Servizio> servizi = const {}, String nome = ''}) =>
      AreaServizio(id: id, punto: p, sosta: sosta, servizi: servizi, nome: nome);

  test('la prossima davanti, dalla nostra parte; quella dell\'altra carreggiata no', () {
    final archivio = ArchivioAree([
      area('nostra', aLato(punti[12], 120), nome: 'Colle Est', servizi: {Servizio.benzina, Servizio.bar}),
      // La stessa area per chi va al contrario: dall'altra parte.
      area('altra', aLato(punti[12], -140), nome: 'Colle Ovest'),
      // Un'area «a ponte», sopra la strada: serve tutti e due.
      area('ponte', aLato(punti[30], -10), nome: 'Ponte'),
      area('sosta', aLato(punti[40], 80), sosta: true, servizi: {Servizio.bagni}),
      // Su un'altra strada, a due chilometri.
      area('lontana', aLato(punti[20], 2000)),
    ]);
    final lungo = archivio.lungo(linea);
    expect(lungo.map((a) => a.area.id), ['nostra', 'ponte', 'sosta']);

    final prima = prossimaArea(lungo, 3000)!;
    expect(prima.area.id, 'nostra');
    expect((prima.metri - 3000) / 1000, closeTo(linea.cumulate[12] / 1000 - 3, 0.05));
    expect(prima.area.titolo, 'Area di servizio Colle Est');
    // Appena passata: la prossima.
    expect(prossimaArea(lungo, linea.cumulate[12] + 200)!.area.id, 'ponte');
    expect(prossimaArea(lungo, linea.cumulate[30] + 200)!.area.titolo, 'Area di sosta');
    // Troppo lontana: niente.
    expect(prossimaArea(lungo, 0, entroM: 5000), isNull);
    expect(prossimaArea(lungo, linea.cumulate[41]), isNull);

    // «Se clicchi ti fa vedere tutti quelli lungo il tragitto»: tutte quelle
    // davanti, non solo la prossima; passata un'area, non c'è più.
    expect(areeDavanti(lungo, 3000).map((a) => a.area.id), ['nostra', 'ponte', 'sosta']);
    expect(areeDavanti(lungo, 3000, vale: (a) => !a.sosta).map((a) => a.area.id), ['nostra', 'ponte']);
    expect(areeDavanti(lungo, linea.cumulate[12] + 200).map((a) => a.area.id), ['ponte', 'sosta']);
    expect(areeDavanti(lungo, linea.cumulate[41]), isEmpty);
  });

  test('solo su strade a carreggiate separate', () {
    expect(aCarreggiateSeparate(limiteKmh: 130), isTrue);
    expect(aCarreggiateSeparate(limiteKmh: 110), isTrue);
    expect(aCarreggiateSeparate(limiteKmh: 90, velocitaStradaKmh: 95), isTrue, reason: 'un cantiere a 90');
    expect(aCarreggiateSeparate(limiteKmh: 50, velocitaStradaKmh: 40), isFalse);
    expect(aCarreggiateSeparate(), isFalse);
  });

  test('cosa offre, dai tag', () {
    expect(serviziDaTag({'amenity': 'fuel', 'fuel:diesel': 'yes', 'fuel:octane_95': 'yes', 'fuel:lpg': 'yes'}),
        {Servizio.benzina, Servizio.diesel, Servizio.gpl});
    expect(serviziDaTag({'amenity': 'fuel'}), {Servizio.carburante});
    expect(serviziDaTag({'amenity': 'fuel', 'hgv': 'only'}), isEmpty, reason: 'solo camion');
    expect(serviziDaTag({'amenity': 'charging_station'}), {Servizio.ricarica});
    expect(serviziDaTag({'amenity': 'fast_food'}), {Servizio.ristorante});
    expect(serviziDaTag({'amenity': 'cafe'}), {Servizio.bar});
    expect(serviziDaTag({'highway': 'rest_area', 'toilets': 'yes'}), {Servizio.bagni});
    expect(serviziDaTag({'amenity': 'toilets', 'access': 'private'}), isEmpty);
    final a = area('a', const Punto(0, 0), servizi: {Servizio.diesel, Servizio.metano, Servizio.gpl});
    expect(a.carburante, isTrue);
    expect(a.carburantiSpeciali, ['GPL', 'Metano']);
    expect(area('b', const Punto(0, 0), nome: 'Area di servizio Pini').titolo, 'Area di servizio Pini');
  });

  test("l'archivio va e torna", () {
    final testo = ArchivioAree.scrivi([
      area('x', const Punto(40.1, 20.1), nome: 'Rovo', servizi: {Servizio.ricarica, Servizio.ristorante}),
      area('y', const Punto(40.2, 20.1), sosta: true),
    ]);
    final a = ArchivioAree.leggi(testo);
    expect(a.quante, 2);
    final x = a.vicine(const Punto(40.1, 20.1), 1000).single;
    expect((x.nome, x.sosta), ('Rovo', false));
    expect(x.servizi, {Servizio.ricarica, Servizio.ristorante});
    expect(a.vicine(const Punto(40.2, 20.1), 1000).single.sosta, isTrue);
  });

  test("dall'estratto: quello che sta dentro l'area è suo", () {
    final e = EstrattoAree();
    String poligono(double lat, double lon, double lato) =>
        '{"type":"Polygon","coordinates":[[[$lon,$lat],[${lon + lato},$lat],[${lon + lato},${lat + lato}],'
        '[$lon,${lat + lato}],[$lon,$lat]]]}';
    String punto(double lat, double lon) => '{"type":"Point","coordinates":[$lon,$lat]}';
    for (final riga in [
      '\u001e{"type":"Feature","id":"w1","geometry":${poligono(40.0, 20.0, 0.004)},'
          '"properties":{"highway":"services","name":"Colle Est"}}',
      // Dentro: un distributore con GPL, una colonnina, un bar.
      '{"type":"Feature","id":"n2","geometry":${punto(40.001, 20.001)},'
          '"properties":{"amenity":"fuel","fuel:diesel":"yes","fuel:lpg":"yes"}}',
      '{"type":"Feature","id":"w3","geometry":${poligono(40.002, 20.002, 0.0005)},'
          '"properties":{"amenity":"charging_station"}}',
      '{"type":"Feature","id":"n4","geometry":${punto(40.003, 20.003)},"properties":{"amenity":"cafe"}}',
      // Fuori, poco più in là: un ristorante che non è dell'area.
      '{"type":"Feature","id":"n5","geometry":${punto(40.006, 20.001)},"properties":{"amenity":"restaurant"}}',
      // Un'area di sosta come punto, coi bagni accanto.
      '{"type":"Feature","id":"n6","geometry":${punto(40.1, 20.1)},"properties":{"highway":"rest_area"}}',
      '{"type":"Feature","id":"n7","geometry":${punto(40.1005, 20.1)},"properties":{"amenity":"toilets"}}',
      // La stessa area di servizio anche come punto: una sola.
      '{"type":"Feature","id":"n8","geometry":${punto(40.002, 20.002)},"properties":{"highway":"services"}}',
    ]) {
      e.leggi(riga);
    }
    final aree = e.risolvi();
    expect(aree, hasLength(2));
    final servizio = aree.firstWhere((a) => !a.sosta);
    expect(servizio.nome, 'Colle Est');
    expect(servizio.servizi, {Servizio.diesel, Servizio.gpl, Servizio.ricarica, Servizio.bar});
    expect(aree.firstWhere((a) => a.sosta).servizi, {Servizio.bagni});
  });

  test('gli estratti a pezzi ripetono le aree sul confine: si contano una volta', () {
    final e = EstrattoAree();
    const righe = [
      '{"type":"Feature","id":"n1","geometry":{"type":"Point","coordinates":[20.0,40.0]},'
          '"properties":{"highway":"services","name":"Confine"}}',
      '{"type":"Feature","id":"n2","geometry":{"type":"Point","coordinates":[20.0005,40.0]},'
          '"properties":{"amenity":"cafe"}}',
    ];
    for (final riga in [...righe, ...righe]) {
      e.leggi(riga);
    }
    final aree = e.risolvi();
    expect(aree, hasLength(1));
    expect(aree.single.servizi, {Servizio.bar});
  });

  test('la prossima area secondo l\'alimentazione: colonnine all\'elettrica, il suo carburante alla termica', () {
    // «Se ho auto elettrica mi devi dire le colonnine, non se ha GPL o diesel.»
    final archivio = ArchivioAree([
      // In autostrada OpenStreetMap spesso segna solo il gasolio: la benzina c'è lo stesso.
      area('pompa', aLato(punti[5], 100), servizi: {Servizio.diesel, Servizio.bar}),
      area('gpl', aLato(punti[15], 100), servizi: {Servizio.benzina, Servizio.gpl}),
      area('presa', aLato(punti[25], 100), servizi: {Servizio.ricarica}),
      area('sosta', aLato(punti[35], 100), sosta: true, servizi: {Servizio.bagni}),
    ]);
    final lungo = archivio.lungo(linea);
    String? prima(Alimentazione auto) => prossimaArea(lungo, 0, serve: (a) => serveAllAuto(a, auto))?.area.id;
    expect(prima(const Alimentazione.elettrica()), 'presa');
    expect(prima(const Alimentazione.termica(Carburante.gpl)), 'gpl');
    expect(prima(const Alimentazione.termica(Carburante.metano)), isNull);
    expect(prima(const Alimentazione.termica(Carburante.diesel)), 'pompa');
    expect(prima(const Alimentazione.termica(Carburante.benzina)), 'pompa');
    // Un distributore di cui non si sa cosa vende vale per benzina e gasolio, non per il GPL.
    final ignoto = area('ignoto', aLato(punti[5], 100), servizi: {Servizio.carburante});
    expect(serveAllAuto(ignoto, const Alimentazione.termica(Carburante.benzina)), isTrue);
    expect(serveAllAuto(ignoto, const Alimentazione.termica(Carburante.gpl)), isFalse);
    // La plug-in: la pompa o la presa, la prima che viene.
    expect(prima(const Alimentazione.plugin(Carburante.benzina)), 'pompa');
    expect(
        prossimaArea(lungo, lungo.first.metri + 500,
            serve: (a) => serveAllAuto(a, const Alimentazione.plugin(Carburante.metano)))?.area.id,
        'presa');
  });
}
