import 'dart:convert';

import 'package:http/http.dart' as http;

import '../geo/geo.dart';

/// Un posto dove andare.
class Luogo {
  const Luogo({required this.nome, required this.posizione, this.descrizione = ''});

  final String nome;

  /// La riga sotto il nome: via, città, provincia.
  final String descrizione;
  final Punto posizione;
}

abstract interface class FonteLuoghi {
  Future<List<Luogo>> cerca(String testo, {Punto? vicinoA});
}

/// Una fonte che non trova mai niente: il posto di una fonte che non c'e'
/// (TomTom senza chiave).
class NessunLuogo implements FonteLuoghi {
  const NessunLuogo();

  @override
  Future<List<Luogo>> cerca(String testo, {Punto? vicinoA}) async => const [];
}

/// Photon (di komoot), costruito su OpenStreetMap: gratis, senza chiave,
/// adatto al «mentre scrivi». Chi lo usa tanto dovrebbe ospitarne uno suo:
/// l'indirizzo si cambia.
class ClientePhoton implements FonteLuoghi {
  ClientePhoton({http.Client? client, Uri? indirizzo})
      : _http = client ?? http.Client(),
        indirizzo = indirizzo ?? Uri.parse('https://photon.komoot.io/api/');

  final Uri indirizzo;
  final http.Client _http;

  /// Quante localita' lontane si chiedono accanto ai risultati vicini.
  static const quanteLocalita = 8;

  /// Quanto si aspettano le localita' lontane, che sono in piu'.
  static const attesaLocalita = Duration(seconds: 4);

  @override
  Future<List<Luogo>> cerca(String testo, {Punto? vicinoA}) async {
    final q = testo.trim();
    if (q.length < 3) return const [];
    final uri = indirizzo.replace(queryParameters: {
      'q': q,
      'limit': '10',
      // Niente `lang`: Photon conosce solo «default», en, de e fr, e a «it»
      // rispondeva 400 a ogni domanda — la ricerca restava a TomTom da solo.
      // «default» sono i nomi del posto, che in Italia sono gia' italiani.
      if (vicinoA != null) ...{'lat': '${vicinoA.lat}', 'lon': '${vicinoA.lon}'},
    });
    // «Non cerca tutte le località, si blocca in base alla vicinanza»: con
    // la posizione Photon mette davanti quello che e' vicino, e in dieci
    // risultati un paese lontano col nome giusto non entrava. Accanto si
    // chiedono le sole localita' — citta', paesi, frazioni, quartieri —
    // senza la posizione: quelle si trovano a qualsiasi distanza.
    final localita = vicinoA == null
        ? null
        : indirizzo.replace(queryParameters: {
            'q': q,
            'limit': '$quanteLocalita',
            'layer': ['city', 'locality', 'district'],
          });
    Future<http.Response> chiedi(Uri u) =>
        _http.get(u, headers: {'user-agent': 'gdanav (github.com/danigio15/gdanav)'});
    final risposte = await Future.wait([
      chiedi(uri),
      // In piu': se tarda, si va avanti senza (vedi [attesaLocalita]).
      if (localita != null)
        chiedi(localita).timeout(attesaLocalita).then<http.Response?>((r) => r, onError: (_) => null),
    ]);
    final r = risposte.first!;
    if (r.statusCode != 200) throw Exception('Photon: ${r.statusCode}');
    final vicine = leggi(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>);
    final luoghi = [...vicine];
    final lontane = risposte.length > 1 ? risposte[1] : null;
    if (lontane != null && lontane.statusCode == 200) {
      try {
        for (final l in leggi(jsonDecode(utf8.decode(lontane.bodyBytes)) as Map<String, Object?>)) {
          final doppio = luoghi.any((g) => g.nome == l.nome && distanzaM(g.posizione, l.posizione) < 1000);
          if (!doppio) luoghi.add(l);
        }
      } catch (_) {
        // Le localita' sono in piu': se non si leggono, restano le altre.
      }
    }
    // Chi scrive un numero civico vuole quello: se Photon lo conosce, prima
    // del nome della via (che con la posizione vicina spesso gli passa avanti).
    final numero = RegExp(r'\b(\d+[a-zA-Z]?)\b').firstMatch(q)?.group(1)?.toLowerCase();
    if (numero == null) return luoghi;
    bool col(Luogo l) => l.nome.toLowerCase().endsWith(' $numero') || l.descrizione.toLowerCase().contains(' $numero,');
    return [...luoghi.where(col), ...luoghi.where((l) => !col(l))];
  }

  /// Legge la FeatureCollection GeoJSON di Photon.
  static List<Luogo> leggi(Map<String, Object?> json) {
    final luoghi = <Luogo>[];
    for (final f in ((json['features'] as List?) ?? const []).cast<Map<String, Object?>>()) {
      final coord = ((f['geometry'] as Map?)?['coordinates'] as List?)?.cast<num>();
      if (coord == null || coord.length < 2) continue;
      final p = ((f['properties'] as Map?) ?? const {}).cast<String, Object?>();
      final via = [p['street'], p['housenumber']].whereType<String>().join(' ');
      final nome = (p['name'] as String?) ?? (via.isNotEmpty ? via : null) ?? (p['city'] as String?);
      if (nome == null) continue;
      final descrizione = [
        if (p['name'] != null && via.isNotEmpty) via,
        p['city'] ?? p['county'],
        p['state'],
      ].whereType<String>().where((s) => s != nome).toSet().join(', ');
      luoghi
          .add(Luogo(nome: nome, descrizione: descrizione, posizione: Punto(coord[1].toDouble(), coord[0].toDouble())));
    }
    return luoghi;
  }
}
