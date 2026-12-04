import 'dart:math' as math;

import '../geo/geo.dart';
import '../motore/modello_consumo.dart' show Tratto;
import '../percorso/valhalla.dart';

/// Il traffico mentre si guida.
///
/// «Sto bloccato nel traffico ma la linea è verde.» Coi percorsi di TomTom
/// le code arrivavano solo col calcolo, alla partenza: i tempi di TomTom
/// hanno già il traffico dentro, e rileggerlo come per Valhalla lo sommava
/// due volte, così in viaggio non lo si rileggeva più. Le code nate dopo, e
/// quella in cui si era entrati, non c'erano: nastro verde, «+0 min», arrivo
/// di quando si era partiti.
///
/// Qui i conti puri per farlo bene:
///  * [conTrafficoDavanti]: la strada che resta, rifatta da TomTom col
///    traffico di adesso, rimessa sul percorso che si sta seguendo, solo
///    per la parte davanti e senza sommare niente;
///  * [CodaVistaDallAuto]: fermi su una strada veloce e nessuna coda
///    davanti, la coda la si vede dall'auto prima che la dica TomTom.

/// Il percorso [inUso] con la parte da [percorsiM] in avanti presa da
/// [rifatto], la stessa strada rifatta da TomTom da dove si è alla meta: i
/// suoi tempi (l'arrivo), le sue code (il nastro, la striscia) e il suo
/// ritardo (il «+N min di traffico»). Dietro i tempi restano quelli di
/// prima; le code di prima non restano, né davanti né dietro (quelle
/// davanti le dice di nuovo [rifatto], se ci sono ancora).
///
/// Le code di [rifatto] sono in metri dalla posizione di allora: diventano
/// metri di [inUso] aggiungendo i [percorsiM] fatti (e scalando appena, le
/// due geometrie non misurano mai uguale al metro). Una coda che in
/// [rifatto] parte da zero è quella in cui si è dentro: comincia sotto
/// l'auto.
///
/// `null` se [rifatto] non è più la stessa strada — TomTom ha preso
/// un'altra via, o ne ha fatto un pezzo diverso: qualche suo punto a più di
/// [scostamentoM] dalla strada che resta, o una lunghezza che non torna —, o
/// se manca qualcosa per i conti. Allora non si tocca niente: meglio il
/// traffico di prima di una strada che non si sta facendo.
///
/// Solo per i percorsi coi tempi di TomTom (nessun percorso senza traffico
/// a fianco): per gli altri il traffico si rimette da capo
/// ([PercorsoCalcolato.conTraffico]).
PercorsoCalcolato? conTrafficoDavanti(
  PercorsoCalcolato inUso,
  PercorsoCalcolato rifatto, {
  required double percorsiM,
  double scostamentoM = 60,
}) {
  if (inUso.senzaTraffico != null) return null;
  if (inUso.punti.length < 2 || rifatto.punti.length < 2 || inUso.tratti.isEmpty || rifatto.tratti.isEmpty) {
    return null;
  }
  final linea = Linea(inUso.punti);
  final nuova = Linea(rifatto.punti);
  if (!percorsiM.isFinite || linea.lunghezzaM <= 0 || nuova.lunghezzaM <= 0) return null;
  final fatti = percorsiM.clamp(0.0, linea.lunghezzaM);
  final restaM = linea.lunghezzaM - fatti;
  if (restaM < 50) return null;

  // La lunghezza: un'altra strada, o un pezzo in meno, non misura uguale.
  if ((nuova.lunghezzaM - restaM).abs() > 150 + restaM * 0.05) return null;

  // I punti: ognuno vicino alla strada che resta, e in ordine (un punto che
  // sta più indietro del precedente è un giro diverso).
  var da = _segmentoAl(linea, fatti);
  final passo = math.max(1, rifatto.punti.length ~/ 400);
  for (var k = 0;; k = math.min(k + passo, rifatto.punti.length - 1)) {
    final p = linea.proiettaTra(rifatto.punti[k], da, linea.punti.length - 1);
    if (p.lontanoM > scostamentoM) return null;
    da = p.segmento;
    if (k == rifatto.punti.length - 1) break;
  }

  // I tempi: quelli di prima fino a dove si è, poi quelli di TomTom. I
  // tratti si misurano sulla loro scala (la Guida li stende sulla linea in
  // proporzione): quelli nuovi si allungano o accorciano quanto basta a
  // riempire la parte che resta, con la velocità scalata uguale perché i
  // secondi restino quelli detti da TomTom.
  final totale = inUso.tratti.fold(0.0, (s, t) => s + t.lunghezzaM);
  final taglio = fatti * totale / linea.lunghezzaM;
  final prima = <Tratto>[];
  var m = 0.0;
  for (final t in inUso.tratti) {
    if (m >= taglio) break;
    final fine = m + t.lunghezzaM;
    if (fine <= taglio) {
      prima.add(t);
    } else if (taglio - m > 0) {
      final f = (taglio - m) / t.lunghezzaM;
      prima.add(Tratto(lunghezzaM: taglio - m, velocitaKmh: t.velocitaKmh, dislivelloM: t.dislivelloM * f));
    }
    m = fine;
  }
  final nuovoTotale = rifatto.tratti.fold(0.0, (s, t) => s + t.lunghezzaM);
  if (nuovoTotale <= 0 || totale - taglio <= 0) return null;
  final s = (totale - taglio) / nuovoTotale;
  final dopo = [
    for (final t in rifatto.tratti)
      if (t.lunghezzaM > 0 && t.velocitaKmh > 0)
        Tratto(lunghezzaM: t.lunghezzaM * s, velocitaKmh: t.velocitaKmh * s, dislivelloM: t.dislivelloM),
  ];

  final scala = restaM / nuova.lunghezzaM;
  final code = [
    for (final c in rifatto.code)
      if (c.aM > c.daM && !c.vistaDallAuto)
        Coda(
          daM: math.min(linea.lunghezzaM, fatti + c.daM * scala),
          aM: math.min(linea.lunghezzaM, fatti + c.aM * scala),
          ritardo: c.ritardo,
          livello: c.livello,
          velocitaKmh: c.velocitaKmh,
          tipo: c.tipo,
        ),
  ];
  return inUso.conTrafficoDa(fatti, tratti: [...prima, ...dopo], code: code, ritardoTraffico: rifatto.ritardoTraffico);
}

/// Il segmento della [linea] su cui cade il metro [m].
int _segmentoAl(Linea linea, double m) {
  final c = linea.cumulate;
  if (c.length < 2 || m <= 0) return 0;
  var basso = 0, alto = c.length - 1;
  if (m >= c.last) return c.length - 2;
  while (alto - basso > 1) {
    final mezzo = (basso + alto) >> 1;
    if (c[mezzo] <= m) {
      basso = mezzo;
    } else {
      alto = mezzo;
    }
  }
  return basso;
}

/// Le strade a scorrimento veloce, dal nome: «Autostrada», «Tangenziale»,
/// «Raccordo», «Superstrada».
final _nomeVeloce =
    RegExp(r'\b(autostrada|tangenziale|raccordo|superstrada|autobahn|autoroute|motorway)\b', caseSensitive: false);

/// I numeri delle autostrade e dei raccordi nei cartelli di TomTom
/// (`roadNumbers`, in [Manovra.verso] prima del « · »): «A99», «E99», «RA9».
final _numeroVeloce = RegExp(r'^(A|E|RA)\s?\d+$', caseSensitive: false);

/// Se al metro [percorsiM] il percorso [p] sta su una strada dove si va
/// veloci (autostrade, tangenziali, extraurbane principali): lì, fermi, si
/// è in coda; in città si è a un semaforo.
///
/// Lo dicono, nell'ordine: il nome della strada o il numero sul cartello
/// della manovra che ci ha portati lì; il limite di velocità del tratto
/// (da [daKmh] in su); senza limite, l'entrata in autostrada, o la velocità
/// media che il percorso dava a quella manovra (da 60 km/h).
bool stradaVeloce(PercorsoCalcolato p, double percorsiM, {Linea? linea, int daKmh = 70}) {
  if (p.punti.length < 2) return false;
  final i = _segmentoAl(linea ?? Linea(p.punti), percorsiM);
  Manovra? m;
  for (final x in p.manovre) {
    if (x.inizio > i) break;
    m = x;
  }
  if (m != null) {
    if (_nomeVeloce.hasMatch(m.strada)) return true;
    final numeri = m.verso.split(' · ').first.split('/');
    if (numeri.any((n) => _numeroVeloce.hasMatch(n.trim()))) return true;
  }
  if (p.limiteSul(i) case final limite?) return limite >= daKmh;
  if (m == null) return false;
  if (m.tipo == 25) return true;
  return m.secondi > 0 && m.lunghezzaM / m.secondi * 3.6 >= 60;
}

/// La coda vista dall'auto: ferma (o quasi) su una strada veloce, e davanti
/// il traffico non dice niente.
///
/// TomTom sa di una coda qualche minuto dopo che c'è, e lo si rilegge ogni
/// minuto o due: nel frattempo si è fermi in tangenziale con la linea verde
/// sotto l'auto. Se da almeno [dopo] si va sotto [lentoSottoKmh] su una
/// strada veloce ([stradaVeloce]: non un semaforo) e nei prossimi
/// [liberaPerM] metri non c'è nessuna coda, se ne segna una corta, da poco
/// dietro l'auto ([dietroM]) a [lunghezzaM] davanti: livello 3, ferma, senza
/// ritardo (quanto, non si sa: non cambia l'arrivo). Si sposta avanti con
/// l'auto quando ci si avvicina alla fine, e sparisce quando si riparte
/// davvero (da [ripartitoDaKmh] per almeno [ripartitoDopo]) o quando il
/// traffico la dice lui.
///
/// Un rallentamento breve (sopra la soglia per meno di [tolleranza]) non fa
/// ripartire il conto: in coda ci si muove a strappi.
class CodaVistaDallAuto {
  CodaVistaDallAuto({
    this.lentoSottoKmh = 10,
    this.dopo = const Duration(seconds: 75),
    this.tolleranza = const Duration(seconds: 8),
    this.ripartitoDaKmh = 25,
    this.ripartitoDopo = const Duration(seconds: 15),
    this.lunghezzaM = 250,
    this.dietroM = 30,
    this.liberaPerM = 300,
  });

  final double lentoSottoKmh;
  final Duration dopo;
  final Duration tolleranza;
  final double ripartitoDaKmh;
  final Duration ripartitoDopo;
  final double lunghezzaM;
  final double dietroM;
  final double liberaPerM;

  Coda? _coda;
  DateTime? _lentoDa, _sopraDa, _ripartitoDa;

  /// La coda da segnare adesso, o niente.
  Coda? get coda => _coda;

  /// Un'altra strada (un ricalcolo): si riparte da capo.
  void azzera() {
    _coda = null;
    _lentoDa = _sopraDa = _ripartitoDa = null;
  }

  /// A ogni lettura: [velocitaKmh] (`null` se non si sa: non cambia niente),
  /// a [percorsiM] metri del percorso lungo [lunghezzaPercorsoM], con le
  /// [code] che ha adesso. Dice la coda da segnare: la stessa di prima
  /// (identica) se non è cambiato niente.
  Coda? aggiorna({
    required DateTime alle,
    required double? velocitaKmh,
    required double percorsiM,
    required double lunghezzaPercorsoM,
    required List<Coda> code,
    required bool stradaVeloce,
  }) {
    final v = velocitaKmh;
    if (v == null || !v.isFinite || !percorsiM.isFinite) return _coda;
    if (v < lentoSottoKmh) {
      _lentoDa ??= alle;
      _sopraDa = null;
    } else {
      _sopraDa ??= alle;
      // Fuori dalla coda, un rallentamento finito rimette a zero il conto.
      if (_coda == null && alle.difference(_sopraDa!) >= tolleranza) _lentoDa = null;
    }
    _ripartitoDa = v >= ripartitoDaKmh ? (_ripartitoDa ?? alle) : null;
    if (_coda != null && _ripartitoDa != null && alle.difference(_ripartitoDa!) >= ripartitoDopo) {
      _coda = null;
      _lentoDa = null;
      return null;
    }
    // Il traffico dice già qualcosa qui davanti: vale quello. Non i lavori
    // dove si scorre (senza ritardo): ci si può essere fermi in coda lo stesso.
    final davanti = code.any((c) =>
        !c.vistaDallAuto &&
        !(c.tipo == 'Lavori' && c.ritardo == Duration.zero) &&
        c.aM > percorsiM &&
        c.daM < percorsiM + liberaPerM);
    if (davanti) return _coda = null;
    final c = _coda;
    if (c != null) {
      // Si è andati avanti fin quasi alla fine, o si è tornati indietro (un
      // altro percorso): la si rimette attorno all'auto.
      // Arrivata in fondo al percorso resta com'è: rifarla uguale a ogni
      // lettura la rimanderebbe alla scena ogni secondo.
      final inFondo = c.aM >= lunghezzaPercorsoM - 1;
      final indietro = percorsiM < c.daM - 50;
      if ((!inFondo && percorsiM + lunghezzaM / 3 > c.aM) || indietro) {
        return _coda = _attorno(percorsiM, lunghezzaPercorsoM);
      }
      return c;
    }
    final lento = _lentoDa;
    if (lento == null || alle.difference(lento) < dopo || !stradaVeloce) return null;
    if (lunghezzaPercorsoM - percorsiM < 100) return null;
    return _coda = _attorno(percorsiM, lunghezzaPercorsoM);
  }

  Coda _attorno(double m, double lunghezza) => Coda(
        daM: math.max(0, m - dietroM),
        aM: math.min(lunghezza, m + lunghezzaM),
        ritardo: Duration.zero,
        livello: 3,
        velocitaKmh: 0,
        tipo: 'Coda',
        vistaDallAuto: true,
      );
}
