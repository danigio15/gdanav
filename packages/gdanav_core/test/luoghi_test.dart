import 'dart:convert';
import 'dart:io';

import 'package:gdanav_core/gdanav_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

// Scritto sul formato GeoJSON documentato di Photon: da qui il servizio vero
// non si raggiunge.
Map<String, Object?> esempio() =>
    jsonDecode(File('test/dati/photon_esempio.json').readAsStringSync()) as Map<String, Object?>;

void main() {
  test('legge nome, descrizione e posizione', () {
    final l = ClientePhoton.leggi(esempio());
    expect(l.map((x) => x.nome), ['Bologna', 'Stazione di ricarica Piazza Maggiore', 'Via Torino 12']);
    expect(l.first.descrizione, 'Emilia-Romagna');
    expect(l.first.posizione, const Punto(44.4938, 11.3426));
    expect(l[1].descrizione, 'Piazza Maggiore 6, Bologna, Emilia-Romagna');
    expect(l[2].descrizione, 'Milano, Lombardia');
  });

  test('cerca vicino alla posizione, e non per meno di tre lettere', () async {
    final chieste = <Uri>[];
    final client = MockClient((r) async {
      chieste.add(r.url);
      return http.Response(jsonEncode(esempio()), 200);
    });
    final p = ClientePhoton(client: client);
    expect(await p.cerca('bo'), isEmpty);
    expect(chieste, isEmpty);
    final l = await p.cerca(' bologna ', vicinoA: const Punto(45, 9));
    expect(l, hasLength(3));
    expect(chieste.first.queryParameters, {'q': 'bologna', 'limit': '10', 'lat': '45.0', 'lon': '9.0'});
    // Accanto, le sole localita', senza la posizione: le stesse tornano una
    // volta sola.
    expect(chieste[1].queryParametersAll, {
      'q': ['bologna'],
      'limit': ['8'],
      'layer': ['city', 'locality', 'district'],
    });
    // Senza posizione basta una domanda.
    chieste.clear();
    await p.cerca('bologna');
    expect(chieste.single.queryParameters, {'q': 'bologna', 'limit': '10'});
  });

  test("le localita' lontane si trovano anche quando le vicine riempiono la lista", () async {
    Map<String, Object?> posto(String nome, double lat, double lon, {String? stato}) => {
          'geometry': {
            'coordinates': [lon, lat]
          },
          'properties': {'name': nome, if (stato != null) 'state': stato},
        };
    final client = MockClient((r) async {
      final soloLocalita = r.url.queryParametersAll['layer'] != null;
      return http.Response(
          jsonEncode({
            'features': soloLocalita
                ? [
                    posto('Castelrotto', 46.57, 11.56, stato: 'Trentino-Alto Adige'),
                    posto('Castellammare di Stabia', 40.70, 14.48)
                  ]
                : [posto('Castellammare di Stabia', 40.70, 14.48), posto('Castel Volturno', 41.03, 13.94)],
          }),
          200);
    });
    final l = await ClientePhoton(client: client).cerca('castel', vicinoA: const Punto(40.85, 14.27));
    expect(l.map((x) => x.nome), ['Castellammare di Stabia', 'Castel Volturno', 'Castelrotto']);
  });

  test("se le localita' non rispondono restano i risultati vicini", () async {
    final client = MockClient((r) async {
      if (r.url.queryParametersAll['layer'] != null) throw const SocketException('giu');
      return http.Response(jsonEncode(esempio()), 200);
    });
    final l = await ClientePhoton(client: client).cerca('bologna', vicinoA: const Punto(45, 9));
    expect(l, hasLength(3));
  });

  test('chi scrive il civico lo trova prima della via', () async {
    final client = MockClient((r) async => http.Response(
        jsonEncode({
          'features': [
            {
              'geometry': {
                'coordinates': [9.19, 45.46]
              },
              'properties': {'name': 'Via Torino', 'city': 'Milano'},
            },
            {
              'geometry': {
                'coordinates': [9.18, 45.45]
              },
              'properties': {'street': 'Via Torino', 'housenumber': '12', 'city': 'Milano'},
            },
          ],
        }),
        200));
    final l = await ClientePhoton(client: client).cerca('via torino 12');
    expect(l.map((x) => x.nome), ['Via Torino 12', 'Via Torino']);
  });
}
