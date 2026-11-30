import '../geo/geo.dart';
import 'autovelox.dart';

/// Dove si è rispetto a un Tutor sul percorso.
sealed class StatoTutor {
  const StatoTutor(this.tratto);

  final TrattoTutor tratto;
}

/// Il Tutor si avvicina: comincia fra [metri].
class TutorDavanti extends StatoTutor {
  const TutorDavanti(super.tratto, this.metri);

  final double metri;
}

/// Dentro il Tutor: la media fin qui ([mediaKmh], `null` nei primi secondi)
/// e quanto manca alla fine.
class DentroTutor extends StatoTutor {
  const DentroTutor(super.tratto, {required this.mediaKmh, required this.restantiM});

  final double? mediaKmh;
  final double restantiM;

  /// Sopra il limite, con [margine] km/h di tolleranza.
  bool sopra([int margine = 0]) {
    final m = mediaKmh, l = tratto.limiteKmh;
    return m != null && l != null && m > l + margine;
  }
}

/// Appena usciti: com'è andata.
class FineTutor extends StatoTutor {
  const FineTutor(super.tratto, {required this.mediaKmh});

  final double? mediaKmh;
}

/// Segue i Tutor lungo il percorso: quello che si avvicina, la media mentre
/// ci si è dentro, e la fine.
///
/// La media è quella che misurano i portali: la strada fatta dall'ingresso
/// diviso il tempo. La strada fatta si somma passo per passo (i metri
/// percorsi sul percorso), così regge anche a un ricalcolo nel mezzo.
class SeguiTutor {
  SeguiTutor({this.avvisoM = 1000});

  /// Quanto prima si dice che arriva.
  final double avvisoM;

  /// Un capo del Tutor a più di tanto dal percorso: il percorso non ci passa.
  static const lontanoM = 60.0;

  /// Prima di tanto la media non si dice: pochi metri, troppo incerta.
  static const primaDellaMedia = Duration(seconds: 15);

  Linea? _linea;
  final _sulPercorso = <String, (double, double)?>{};

  /// I tratti fatti dai portali sciolti, per questa linea e questi portali.
  String? _chiavePortali;
  var _daiPortali = <TrattoTutor>[];

  String? _dentro;
  DateTime? _da;
  double _fatti = 0;
  double? _ultimiM;

  /// Dove si è adesso, sulla [linea] del percorso a [percorsiM] dalla
  /// partenza, all'[ora]; [tratti] i Tutor intorno coi due capi, [portali]
  /// i portali sciolti intorno (il tratto lo fa il percorso: vedi
  /// [trattiDaiPortali]).
  StatoTutor? aggiorna(
    Linea linea,
    double percorsiM,
    DateTime ora,
    List<TrattoTutor> tratti, {
    List<PortaleTutor> portali = const [],
  }) {
    if (!identical(linea, _linea)) {
      _linea = linea;
      _sulPercorso.clear();
      _chiavePortali = null;
      // Un percorso nuovo ricomincia a contare da qui.
      _ultimiM = null;
    }
    final chiave = (portali.map((p) => p.id).toList()..sort()).join(',');
    if (chiave != _chiavePortali) {
      _chiavePortali = chiave;
      _daiPortali = [];
      for (final (t, inizio, fine) in trattiDaiPortaliConMetri(linea, portali)) {
        _daiPortali.add(t);
        // Dove sono sul percorso lo si sa già: non si riproietta.
        _sulPercorso[t.id] = (inizio, fine);
      }
    }
    final vicini = [...tratti, ..._daiPortali];
    if (_ultimiM case final u?) {
      final passo = percorsiM - u;
      // All'indietro o a salti (il GPS che torna, un ricalcolo): non conta.
      if (passo > 0 && passo < 2000) _fatti += passo;
    }
    _ultimiM = percorsiM;

    TrattoTutor? dentro;
    (double, double)? capiDentro;
    (TrattoTutor, double)? prossimo;
    for (final t in vicini) {
      final capi = _sulPercorso.putIfAbsent(t.id, () => _capi(linea, t));
      if (capi == null) continue;
      final (inizio, fine) = capi;
      if (percorsiM >= inizio && percorsiM < fine) {
        dentro = t;
        capiDentro = capi;
      } else if (inizio > percorsiM && inizio - percorsiM <= avvisoM) {
        if (prossimo == null || inizio < prossimo.$2) prossimo = (t, inizio);
      }
    }

    // Usciti dal Tutor in cui si era: com'è andata.
    final era = _dentro;
    if (era != null && dentro?.id != era) {
      final media = _media(ora);
      final t = vicini.where((v) => v.id == era).firstOrNull;
      _dentro = null;
      _da = null;
      if (t != null) return FineTutor(t, mediaKmh: media);
    }
    if (dentro != null) {
      if (_dentro != dentro.id) {
        _dentro = dentro.id;
        _da = ora;
        _fatti = 0;
      }
      return DentroTutor(dentro, mediaKmh: _media(ora), restantiM: capiDentro!.$2 - percorsiM);
    }
    if (prossimo case (final t, final inizio)) return TutorDavanti(t, inizio - percorsiM);
    return null;
  }

  double? _media(DateTime ora) {
    final da = _da;
    if (da == null) return null;
    final tempo = ora.difference(da);
    if (tempo < primaDellaMedia) return null;
    return _fatti / tempo.inMilliseconds * 3600;
  }

  /// Dove il percorso passa dai due capi, nell'ordine giusto; `null` se non
  /// ci passa, o li fa al contrario (l'altra carreggiata).
  static (double, double)? _capi(Linea linea, TrattoTutor t) {
    final a = linea.proietta(t.inizio), b = linea.proietta(t.fine);
    if (a.lontanoM > lontanoM || b.lontanoM > lontanoM) return null;
    if (b.lungoM - a.lungoM < t.lunghezzaM * 0.5) return null;
    return (a.lungoM, b.lungoM);
  }
}

/* ─── I tratti dai portali sciolti ─────────────────────────────────────────
 *
 * Dal campo, in autostrada: «i Tutor li chiama autovelox fissi e non tiene
 * la media». In OpenStreetMap i portali dei Tutor delle autostrade sono
 * quasi tutti segnati da soli, senza la relazione che dice dove comincia e
 * dove finisce il tratto: finivano fra gli autovelox fissi, e un tratto non
 * c'era mai. Adesso l'archivio li tiene a parte, e il tratto lo fa il
 * percorso: due portali uno dopo l'altro sulla nostra carreggiata, a una
 * distanza da Tutor, sono l'ingresso e l'uscita. Un portale senza ruolo
 * chiude il tratto di prima e apre il prossimo (i tratti in fila, come
 * sono di solito in autostrada); uno che si sa d'uscita non ne apre, uno
 * che si sa d'ingresso non ne chiude. */

/// Un portale sulla linea del percorso: sulla strada (entro
/// [sullaStradaM]), o di lato a destra, dove stanno i pali (entro
/// [aDestraM]); a sinistra, più in là, c'è l'altra carreggiata.
const sullaStradaM = 12.0;
const aDestraM = 35.0;

/// Fra due portali dello stesso tratto: né troppo vicini, né troppo lontani.
const trattoMinimoM = 300.0;
const trattoMassimoM = 30000.0;

/// Due portali più vicini di così, lungo il percorso, sono lo stesso
/// (lo stesso portale segnato due volte, una per carreggiata).
const stessoPortaleM = 150.0;

/// I metri dalla partenza della [linea] a cui il percorso passa sotto il
/// portale [p], o `null` se non ci passa (è su un'altra strada, sull'altra
/// carreggiata, o guarda dall'altra parte).
double? portaleSulPercorso(Linea linea, PortaleTutor p) {
  final n = linea.punti.length;
  if (n < 2) return null;
  final q = linea.proietta(p.punto);
  if (q.lontanoM > aDestraM) return null;
  final i = q.segmento.clamp(0, n - 2);
  final a = linea.punti[i], b = linea.punti[i + 1];
  if (!p.riguarda(rottaGradi(a, b))) return null;
  if (q.lontanoM > sullaStradaM && !aDestraDi(a, b, p.punto)) return null;
  return q.lungoM;
}

/// I tratti dei Tutor che i [portali] fanno lungo la [linea], coi metri
/// dalla partenza dell'ingresso e dell'uscita. Vedi sopra.
List<(TrattoTutor, double, double)> trattiDaiPortaliConMetri(Linea linea, List<PortaleTutor> portali) {
  final sulla = <(PortaleTutor, double)>[
    for (final p in portali)
      if (portaleSulPercorso(linea, p) case final m?) (p, m),
  ]..sort((x, y) => x.$2.compareTo(y.$2));
  // Lo stesso portale due volte: uno solo, e se uno dice ingresso e l'altro
  // uscita è un portale che fa tutte e due.
  final uno = <(PortaleTutor, double, RuoloPortale)>[];
  for (final (p, m) in sulla) {
    if (uno.isNotEmpty && m - uno.last.$2 < stessoPortaleM) {
      final (q, mq, r) = uno.last;
      if (r != p.ruolo) uno.last = (q, mq, RuoloPortale.qualsiasi);
      continue;
    }
    uno.add((p, m, p.ruolo));
  }
  final tratti = <(TrattoTutor, double, double)>[];
  for (var i = 0; i + 1 < uno.length; i++) {
    final (a, ma, ra) = uno[i];
    final (b, mb, rb) = uno[i + 1];
    if (ra == RuoloPortale.fine || rb == RuoloPortale.inizio) continue;
    final lungo = mb - ma;
    if (lungo < trattoMinimoM || lungo > trattoMassimoM) continue;
    tratti.add((
      TrattoTutor(id: 'portali-${a.id}-${b.id}', inizio: a.punto, fine: b.punto, limiteKmh: a.limiteKmh ?? b.limiteKmh),
      ma,
      mb,
    ));
  }
  return tratti;
}

/// Solo i tratti: vedi [trattiDaiPortaliConMetri].
List<TrattoTutor> trattiDaiPortali(Linea linea, List<PortaleTutor> portali) =>
    [for (final (t, _, _) in trattiDaiPortaliConMetri(linea, portali)) t];
