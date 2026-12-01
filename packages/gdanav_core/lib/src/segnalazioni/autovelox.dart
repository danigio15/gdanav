import 'dart:convert';

import '../geo/geo.dart';
import 'segnalazioni.dart';

/// Un tratto con la velocità media controllata (il Tutor): si entra da
/// [inizio], si esce da [fine], e conta la media fra i due.
class TrattoTutor {
  const TrattoTutor({required this.id, required this.inizio, required this.fine, this.limiteKmh});

  final String id;
  final Punto inizio;
  final Punto fine;
  final int? limiteKmh;

  /// Da dove si guarda, per trovarli: il mezzo.
  Punto get mezzo => Punto((inizio.lat + fine.lat) / 2, (inizio.lon + fine.lon) / 2);

  /// In linea d'aria, da un capo all'altro.
  double get lunghezzaM => distanzaM(inizio, fine);
}

/// Che capo di un Tutor è un portale, se si sa.
enum RuoloPortale {
  /// Non si sa: può chiudere il tratto di prima e aprire il prossimo.
  qualsiasi,

  /// Da qui comincia la media.
  inizio,

  /// Qui finisce.
  fine,
}

/// Un portale del Tutor da solo, senza l'altro capo: in OpenStreetMap la
/// maggior parte dei Tutor delle autostrade è segnata così, un
/// `highway=speed_camera` con `enforcement=average_speed` (o il nome
/// «Tutor») e nessuna relazione che dica dove finisce il tratto. Il tratto
/// lo fa il percorso: due portali uno dopo l'altro sulla strada che si fa
/// (vedi `trattiDaiPortali`). Non è un autovelox fisso: non si annuncia
/// come tale.
class PortaleTutor {
  const PortaleTutor({
    required this.id,
    required this.punto,
    this.limiteKmh,
    this.direzioneGradi,
    this.ruolo = RuoloPortale.qualsiasi,
  });

  final String id;
  final Punto punto;
  final int? limiteKmh;

  /// Verso dove guarda (gradi da nord), se si sa.
  final double? direzioneGradi;
  final RuoloPortale ruolo;

  /// Se riguarda chi va verso [rotta]: senza direzione sì.
  bool riguarda(double rotta) {
    final d = direzioneGradi;
    if (d == null) return true;
    final diff = ((rotta - d) % 360 + 360) % 360;
    return diff <= 60 || diff >= 300;
  }
}

/// Gli autovelox fissi di OpenStreetMap, dentro l'app: preparati in CI
/// (`tool/autovelox_osm.dart`), divisi in celle di un decimo di grado per
/// trovare in fretta quelli vicini. Con i Tutor, i tratti a velocità media.
///
///     {"v":4,"generato":"…","a":[[lat,lon,limite,direzione],…],
///      "t":[[lat1,lon1,lat2,lon2,limite],…],"s":[[lat,lon,direzione],…],
///      "p":[[lat,lon,limite,direzione,ruolo],…]}
///
/// limite 0: non si sa; direzione -1: non si sa. `s` sono i semafori con la
/// foto; `p` i portali dei Tutor senza l'altro capo (ruolo 0 non si sa, 1
/// inizio, 2 fine). La versione 1 non ha `t`, la 2 non ha `s`, la 3 non ha
/// `p`.
class ArchivioAutovelox {
  ArchivioAutovelox(
    List<Segnalazione> tutti, {
    this.generato,
    List<TrattoTutor> tutor = const [],
    List<PortaleTutor> portali = const [],
  }) {
    for (final a in tutti) {
      (_celle[_cella(a.punto)] ??= []).add(a);
    }
    for (final p in portali) {
      (_portali[_cella(p.punto)] ??= []).add(p);
    }
    quanti = tutti.length;
    quantiPortali = portali.length;
    _tutor = tutor;
  }

  static final vuoto = ArchivioAutovelox(const []);

  final DateTime? generato;
  late final int quanti;
  final _celle = <(int, int), List<Segnalazione>>{};
  final _portali = <(int, int), List<PortaleTutor>>{};
  late final List<TrattoTutor> _tutor;

  /// Quanti portali di Tutor senza l'altro capo.
  late final int quantiPortali;

  /// Quanti Tutor.
  int get quantiTutor => _tutor.length;

  /// I Tutor che hanno un capo entro [raggioM] da [qui]. Sono pochi (qualche
  /// centinaio): si guardano tutti.
  List<TrattoTutor> tutorVicini(Punto qui, double raggioM) => [
        for (final t in _tutor)
          if (distanzaM(qui, t.inizio) <= raggioM || distanzaM(qui, t.fine) <= raggioM) t,
      ];

  static (int, int) _cella(Punto p) => ((p.lat * 10).floor(), (p.lon * 10).floor());

  /// Quelli entro [raggioM] da [qui].
  List<Segnalazione> vicini(Punto qui, double raggioM) => _intorno(_celle, qui, raggioM, (a) => a.punto);

  /// I portali dei Tutor senza l'altro capo entro [raggioM] da [qui].
  List<PortaleTutor> portaliVicini(Punto qui, double raggioM) => _intorno(_portali, qui, raggioM, (p) => p.punto);

  static List<T> _intorno<T>(Map<(int, int), List<T>> celle, Punto qui, double raggioM, Punto Function(T) dove) {
    final passi = (raggioM / 11000).ceil();
    final (r, c) = _cella(qui);
    return [
      for (var dr = -passi; dr <= passi; dr++)
        for (var dc = -passi * 2; dc <= passi * 2; dc++)
          for (final a in celle[(r + dr, c + dc)] ?? <T>[])
            if (distanzaM(qui, dove(a)) <= raggioM) a,
    ];
  }

  static double _cinque(double v) => double.parse(v.toStringAsFixed(5));

  static String scrivi(
    List<(double, double, int?, double?)> autovelox, {
    DateTime? generato,
    List<(double, double, double, double, int?)> tutor = const [],
    List<(double, double, double?)> semafori = const [],
    List<(double, double, int?, double?, RuoloPortale)> portali = const [],
  }) =>
      jsonEncode({
        'v': 4,
        'generato': (generato ?? DateTime.now().toUtc()).toIso8601String(),
        'a': [
          for (final (lat, lon, limite, direzione) in autovelox)
            [
              double.parse(lat.toStringAsFixed(5)),
              double.parse(lon.toStringAsFixed(5)),
              limite ?? 0,
              direzione?.round() ?? -1,
            ],
        ],
        't': [
          for (final (lat1, lon1, lat2, lon2, limite) in tutor)
            [_cinque(lat1), _cinque(lon1), _cinque(lat2), _cinque(lon2), limite ?? 0],
        ],
        's': [
          for (final (lat, lon, direzione) in semafori) [_cinque(lat), _cinque(lon), direzione?.round() ?? -1],
        ],
        'p': [
          for (final (lat, lon, limite, direzione, ruolo) in portali)
            [_cinque(lat), _cinque(lon), limite ?? 0, direzione?.round() ?? -1, ruolo.index],
        ],
      });

  static ArchivioAutovelox leggi(String testo) {
    final j = jsonDecode(testo) as Map<String, Object?>;
    if (!const [1, 2, 3, 4].contains(j['v'])) throw FormatException('Archivio autovelox: versione ${j['v']}');
    final zero = DateTime.fromMillisecondsSinceEpoch(0);
    final tutti = <Segnalazione>[];
    for (final (i, r) in (j['a'] as List).cast<List>().indexed) {
      final limite = (r[2] as num).toInt(), direzione = (r[3] as num).toDouble();
      tutti.add(Segnalazione(
        id: 'fisso-$i',
        tipo: TipoSegnalazione.autovelox,
        punto: Punto((r[0] as num).toDouble(), (r[1] as num).toDouble()),
        creata: zero,
        fissa: true,
        limiteKmh: limite > 0 ? limite : null,
        direzioneGradi: direzione >= 0 ? direzione : null,
      ));
    }
    for (final (i, r) in ((j['s'] as List?) ?? const []).cast<List>().indexed) {
      final direzione = (r[2] as num).toDouble();
      tutti.add(Segnalazione(
        id: 'semaforo-$i',
        tipo: TipoSegnalazione.autovelox,
        punto: Punto((r[0] as num).toDouble(), (r[1] as num).toDouble()),
        creata: zero,
        fissa: true,
        semaforo: true,
        direzioneGradi: direzione >= 0 ? direzione : null,
      ));
    }
    final tutor = <TrattoTutor>[
      for (final (i, r) in ((j['t'] as List?) ?? const []).cast<List>().indexed)
        TrattoTutor(
          id: 'tutor-$i',
          inizio: Punto((r[0] as num).toDouble(), (r[1] as num).toDouble()),
          fine: Punto((r[2] as num).toDouble(), (r[3] as num).toDouble()),
          limiteKmh: (r[4] as num) > 0 ? (r[4] as num).toInt() : null,
        ),
    ];
    final portali = <PortaleTutor>[
      for (final (i, r) in ((j['p'] as List?) ?? const []).cast<List>().indexed)
        PortaleTutor(
          id: 'portale-$i',
          punto: Punto((r[0] as num).toDouble(), (r[1] as num).toDouble()),
          limiteKmh: (r[2] as num) > 0 ? (r[2] as num).toInt() : null,
          direzioneGradi: (r[3] as num) >= 0 ? (r[3] as num).toDouble() : null,
          ruolo: RuoloPortale.values[((r[4] as num).toInt()).clamp(0, RuoloPortale.values.length - 1)],
        ),
    ];
    return ArchivioAutovelox(
      tutti,
      generato: DateTime.tryParse('${j['generato']}'),
      tutor: tutor,
      portali: portali,
    );
  }
}
