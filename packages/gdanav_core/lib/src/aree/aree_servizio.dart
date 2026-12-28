import 'dart:convert';
import 'dart:math' as math;

import '../distributori/distributori.dart' show Carburante;
import '../geo/geo.dart';

/* ─── Le aree di servizio e di sosta lungo il percorso ─────────────────────
 *
 * Dal campo: «sarebbe carino avere un'indicazione della prossima area di
 * servizio e/o area di sosta, magari con info su cosa c'è». In autostrada e
 * sulle superstrade, la prossima davanti sul percorso, quanto manca, e cosa
 * offre se OpenStreetMap lo sa: il carburante (e quale), la ricarica, il
 * bar, il ristorante, i bagni.
 *
 * I dati vengono da dove vengono gli autovelox e le colonnine: gli estratti
 * di OpenStreetMap filtrati in CI (`tool/aree_osm.dart`), in un archivio
 * dentro l'app. Le aree sono `highway=services` (di servizio) e
 * `highway=rest_area` (di sosta); quello che c'è dentro sono i distributori,
 * le colonnine, i bar… che cadono dentro il loro contorno. */

/// Quello che si trova in un'area.
enum Servizio {
  /// Un distributore, di cui non si sa cosa vende.
  carburante('Carburante'),
  benzina('Benzina'),
  diesel('Diesel'),
  gpl('GPL'),
  metano('Metano'),
  ricarica('Ricarica elettrica'),
  bar('Bar'),
  ristorante('Ristorante'),
  bagni('Bagni'),
  market('Market');

  const Servizio(this.nome);
  final String nome;

  int get bit => 1 << index;

  /// I carburanti, per sapere se c'è da far benzina.
  static const carburanti = {carburante, benzina, diesel, gpl, metano};

  static Set<Servizio> daBit(int bit) => {
        for (final s in values)
          if (bit & s.bit != 0) s,
      };
}

/// Cosa offre una cosa di OpenStreetMap che sta in un'area (un distributore,
/// una colonnina, un bar…), o l'area stessa coi suoi tag (`toilets=yes`).
Set<Servizio> serviziDaTag(Map<String, Object?> tag) {
  bool si(String chiave) => tag[chiave] == 'yes';
  final out = <Servizio>{};
  if (tag['access'] == 'private' || tag['access'] == 'no') return out;
  switch (tag['amenity']) {
    case 'fuel':
      // Solo per i camion (o le barche) non serve a un'auto.
      if (tag['hgv'] == 'only' || tag['boat'] == 'yes' && tag['motorcar'] == null) return out;
      if (si('fuel:octane_95') || si('fuel:octane_98') || si('fuel:octane_100') || si('fuel:e10') || si('fuel:e5')) {
        out.add(Servizio.benzina);
      }
      if (si('fuel:diesel') || si('fuel:GTL_diesel') || si('fuel:HVO100')) out.add(Servizio.diesel);
      if (si('fuel:lpg')) out.add(Servizio.gpl);
      if (si('fuel:cng') || si('fuel:lng') || si('fuel:biogas')) out.add(Servizio.metano);
      if (out.isEmpty) out.add(Servizio.carburante);
    case 'charging_station':
      if (tag['motorcar'] != 'no') out.add(Servizio.ricarica);
    case 'cafe' || 'bar':
      out.add(Servizio.bar);
    case 'restaurant' || 'fast_food' || 'food_court':
      out.add(Servizio.ristorante);
    case 'toilets':
      out.add(Servizio.bagni);
  }
  if (tag['shop'] == 'convenience' || tag['shop'] == 'supermarket') out.add(Servizio.market);
  if (si('toilets')) out.add(Servizio.bagni);
  if (si('fuel')) out.add(Servizio.carburante);
  if (si('restaurant')) out.add(Servizio.ristorante);
  if (si('cafe') || si('bar')) out.add(Servizio.bar);
  return out;
}

/// Un'area di servizio, o di sosta.
class AreaServizio {
  const AreaServizio({
    required this.id,
    required this.punto,
    this.nome = '',
    this.sosta = false,
    this.servizi = const {},
  });

  final String id;
  final Punto punto;

  /// Il nome su OpenStreetMap, se c'è.
  final String nome;

  /// Di sosta (`highway=rest_area`): un parcheggio, al più coi bagni. Se no
  /// di servizio (`highway=services`).
  final bool sosta;
  final Set<Servizio> servizi;

  /// Quello che si legge: «Area di servizio Colle Est», «Area di sosta».
  /// Il nome da solo se dice già cos'è.
  String get titolo {
    final tipo = sosta ? 'Area di sosta' : 'Area di servizio';
    final n = nome.trim();
    if (n.isEmpty) return tipo;
    if (RegExp(r'^(area|aire|rastplatz|raststätte|autogrill|piazzola|parcheggio)\b', caseSensitive: false)
        .hasMatch(n)) {
      return n;
    }
    return '$tipo $n';
  }

  /// Se ci si può fare benzina (o gasolio, GPL, metano).
  bool get carburante => servizi.any(Servizio.carburanti.contains);

  /// I carburanti di cui si sa il nome, in ordine: «GPL», «Metano». La
  /// benzina e il gasolio ci sono quasi sempre: si dicono solo GPL e metano.
  List<String> get carburantiSpeciali => [
        for (final s in const [Servizio.gpl, Servizio.metano])
          if (servizi.contains(s)) s.nome,
      ];
}

/// L'archivio delle aree dentro l'app, preparato in CI
/// (`tool/aree_osm.dart`), diviso in celle di un decimo di grado.
///
///     {"v":1,"generato":"…","a":[[lat,lon,sosta,"nome",servizi],…]}
///
/// sosta: 1 di sosta, 0 di servizio; servizi: un bit per [Servizio].
class ArchivioAree {
  ArchivioAree(List<AreaServizio> tutte, {this.generato}) : quante = tutte.length {
    for (final a in tutte) {
      (_celle[_cella(a.punto)] ??= []).add(a);
    }
  }

  static final vuoto = ArchivioAree(const []);

  final DateTime? generato;
  final int quante;
  final _celle = <(int, int), List<AreaServizio>>{};

  static (int, int) _cella(Punto p) => ((p.lat * 10).floor(), (p.lon * 10).floor());

  /// Quelle entro [raggioM] da [qui].
  List<AreaServizio> vicine(Punto qui, double raggioM) {
    final passi = (raggioM / 11000).ceil();
    final (r, c) = _cella(qui);
    return [
      for (var dr = -passi; dr <= passi; dr++)
        for (var dc = -passi * 2; dc <= passi * 2; dc++)
          for (final a in _celle[(r + dr, c + dc)] ?? const <AreaServizio>[])
            if (distanzaM(qui, a.punto) <= raggioM) a,
    ];
  }

  /// Quelle lungo la [linea], coi metri dalla partenza: vedi [areeLungo].
  List<AreaSulPercorso> lungo(Linea linea) {
    // Le celle che il percorso tocca, e da quale a quale segmento: un'area
    // si proietta solo sul pezzo di percorso che le passa vicino.
    final segmenti = <(int, int), (int, int)>{};
    for (var i = 0; i < linea.punti.length; i++) {
      final (r, c) = _cella(linea.punti[i]);
      for (var dr = -1; dr <= 1; dr++) {
        for (var dc = -1; dc <= 1; dc++) {
          final k = (r + dr, c + dc);
          final g = segmenti[k];
          segmenti[k] = g == null ? (i, i) : (math.min(g.$1, i), math.max(g.$2, i));
        }
      }
    }
    final candidate = <(AreaServizio, int, int)>[];
    for (final MapEntry(key: cella, value: (da, a)) in segmenti.entries) {
      for (final area in _celle[cella] ?? const <AreaServizio>[]) {
        candidate.add((area, math.max(0, da - 1), math.min(linea.punti.length - 1, a + 1)));
      }
    }
    return areeLungo(linea, candidate);
  }

  static double _cinque(double v) => double.parse(v.toStringAsFixed(5));

  static String scrivi(List<AreaServizio> aree, {DateTime? generato}) => jsonEncode({
        'v': 1,
        'generato': (generato ?? DateTime.now().toUtc()).toIso8601String(),
        'a': [
          for (final a in aree)
            [
              _cinque(a.punto.lat),
              _cinque(a.punto.lon),
              a.sosta ? 1 : 0,
              a.nome,
              a.servizi.fold<int>(0, (b, s) => b | s.bit),
            ],
        ],
      });

  static ArchivioAree leggi(String testo) {
    final j = jsonDecode(testo) as Map<String, Object?>;
    if (j['v'] != 1) throw FormatException('Archivio aree: versione ${j['v']}');
    return ArchivioAree(
      [
        for (final (i, r) in (j['a'] as List).cast<List>().indexed)
          AreaServizio(
            id: 'area-$i',
            punto: Punto((r[0] as num).toDouble(), (r[1] as num).toDouble()),
            sosta: r[2] == 1,
            nome: r[3] as String? ?? '',
            servizi: Servizio.daBit((r[4] as num).toInt()),
          ),
      ],
      generato: DateTime.tryParse('${j['generato']}'),
    );
  }
}

/// Un'area accanto al percorso, a [metri] dalla partenza.
class AreaSulPercorso {
  const AreaSulPercorso(this.area, this.metri);

  final AreaServizio area;
  final double metri;
}

/// Quanto lontano dalla linea del percorso può stare il mezzo di un'area,
/// sul lato giusto: le aree grandi hanno il mezzo a un paio di centinaia di
/// metri dalla carreggiata.
const areaADestraM = 400.0;

/// Più vicino di così sta sopra la strada: un'area «a ponte», che serve le
/// due carreggiate.
const areaSullaStradaM = 30.0;

/// Le aree che stanno accanto al percorso [linea], dalla parte di chi lo fa
/// (in Italia si guida a destra: le aree dell'altra carreggiata sono a
/// sinistra), in ordine. Ognuna con i segmenti fra cui cercarla.
List<AreaSulPercorso> areeLungo(Linea linea, List<(AreaServizio, int, int)> candidate) {
  final n = linea.punti.length;
  if (n < 2) return const [];
  final viste = <String>{};
  final out = <AreaSulPercorso>[];
  for (final (area, da, a) in candidate) {
    if (!viste.add(area.id)) continue;
    final q = linea.proiettaTra(area.punto, da, a);
    if (q.lontanoM > areaADestraM) continue;
    if (q.lontanoM > areaSullaStradaM && !_aDestraDellaLinea(linea, q, area.punto)) continue;
    out.add(AreaSulPercorso(area, q.lungoM));
  }
  out.sort((x, y) => x.metri.compareTo(y.metri));
  return out;
}

/// Se [p] sta a destra della [linea], dove lo proietta [q]. Proprio in fondo
/// a un segmento, in curva, basta che sia a destra di questo o di quello
/// accanto.
bool _aDestraDellaLinea(Linea linea, Proiezione q, Punto p) {
  final n = linea.punti.length;
  bool di(int i) => i >= 0 && i < n - 1 && aDestraDi(linea.punti[i], linea.punti[i + 1], p);
  final i = q.segmento.clamp(0, n - 2);
  return di(i) || (q.t > 0.98 && di(i + 1)) || (q.t < 0.02 && di(i - 1));
}

/// La prossima area davanti a chi ha fatto [percorsiM] metri, entro
/// [entroM]: quella appena passata (più indietro di [passataM]) no. Con
/// [serve], la prima che ha quello che serve all'auto ([serveAllAuto]).
AreaSulPercorso? prossimaArea(
  List<AreaSulPercorso> lungo,
  double percorsiM, {
  double entroM = 80000,
  bool Function(AreaServizio area)? serve,
}) {
  for (final a in lungo) {
    final davanti = a.metri - percorsiM;
    if (davanti < passataM) continue;
    if (davanti > entroM) return null;
    if (serve == null || serve(a.area)) return a;
  }
  return null;
}

/// Le aree ancora davanti a chi ha fatto [percorsiM] metri, in ordine: non
/// solo la prossima, tutte fino all'arrivo. Quella appena passata (più
/// indietro di [passataM]) no. Con [vale], solo quelle che lo passano.
///
/// Dal campo, davanti al navigatore di serie dell'auto: «riusciamo a farlo
/// così, le informazioni autogrill, e se clicchi ti fa vedere tutti quelli
/// lungo il tragitto».
List<AreaSulPercorso> areeDavanti(
  List<AreaSulPercorso> lungo,
  double percorsiM, {
  bool Function(AreaServizio area)? vale,
}) =>
    [
      for (final a in lungo)
        if (a.metri - percorsiM >= passataM && (vale == null || vale(a.area))) a,
    ];

/// Che cosa si mette nell'auto: la corrente, un carburante, o tutti e due.
///
/// Dal campo: «se ho auto elettrica mi devi dire le colonnine, non se ha GPL
/// o diesel: deve viaggiare in base all'alimentazione dell'auto».
class Alimentazione {
  const Alimentazione.elettrica()
      : corrente = true,
        carburante = null;
  const Alimentazione.termica(Carburante this.carburante) : corrente = false;
  const Alimentazione.plugin(Carburante this.carburante) : corrente = true;

  /// Si attacca alla presa (elettrica o plug-in).
  final bool corrente;

  /// Cosa va nel serbatoio; nessuno sull'elettrica.
  final Carburante? carburante;

  /// I servizi che danno all'auto la sua energia. Benzina e gasolio stanno
  /// in ogni distributore: OpenStreetMap, in autostrada, spesso segna solo
  /// il gasolio, o niente ([Servizio.carburante]), e la benzina c'è lo
  /// stesso. GPL e metano no: solo dove sono segnati.
  Set<Servizio> get servizi => {
        if (corrente) Servizio.ricarica,
        ...switch (carburante) {
          Carburante.benzina || Carburante.diesel => const {Servizio.benzina, Servizio.diesel, Servizio.carburante},
          Carburante.gpl => const {Servizio.gpl},
          Carburante.metano => const {Servizio.metano},
          null => const <Servizio>{},
        },
      };
}

/// Se nell'[area] l'auto trova la sua energia ([Alimentazione.servizi]).
bool serveAllAuto(AreaServizio area, Alimentazione auto) => area.servizi.any(auto.servizi.contains);

/// Un'area a meno di tanto è già lì: si guarda la prossima.
const passataM = 150.0;

/// Se si è su una strada a carreggiate separate (autostrada, superstrada):
/// col limite da 110 in su, o dove il percorso va in media sopra gli 85
/// all'ora fino alla prossima manovra. In città e sulle strade normali le
/// aree di servizio non si mostrano.
bool aCarreggiateSeparate({int? limiteKmh, double? velocitaStradaKmh}) =>
    (limiteKmh != null && limiteKmh >= 110) || (velocitaStradaKmh != null && velocitaStradaKmh >= 85);
