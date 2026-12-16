import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:gdanav_core/gdanav_core.dart' show Viaggio;

import '../componenti/icona_manovra.dart' show bandieraArrivoPng, puntaManovraPng;
import '../componenti/icone_punti.dart';
import '../componenti/icone_segnalazioni.dart';
import '../servizi.dart';
import '../stato/corsie_relay.dart';
import '../stato/gestore_edifici.dart';
import '../stato/gestore_guida.dart';
import '../stato/gestore_persone.dart';
import '../stato/gestore_posizione.dart';
import '../stato/gestore_segnalazioni.dart';
import '../stato/gestore_viaggio.dart';
import '../stato/gestore_vicini.dart';
import 'controllo_mappa.dart';
import 'dati_viaggio.dart';
import 'ponte_3d.dart';
import 'segnaposto.dart';
import 'stile.dart';

/// Perché il 3D si è fermato, e se ricordarlo (il telefono non ce la fa) o no
/// (un intoppo di questa volta).
typedef Mappa3dNonVa = void Function(String motivo, {required bool ricorda});

/// Come vuole stare la telecamera: libera (un dito l'ha spostata) o no, e
/// quanto dello schermo coprono le schede, sopra e a sinistra (in punti).
typedef Inquadratura3d = ({bool libera, double sopra, double sinistra, double destra});

/// Cosa mandare alla mappa 3D, e quando: lo stile, il percorso con le code,
/// la freccia della manovra, colonnine, meta, autovelox e segnalazioni, la
/// strada a risparmio, le persone, la posizione una volta per lettura e la
/// telecamera. Senza WebView: chi mostra la pagina le passa i messaggi
/// ([manda]) e le gira quelli che arrivano da lei ([dallaMappa]).
///
/// La usano tutt'e due gli schermi che mostrano il 3D aumentato: il telefono
/// (`Mappa3d`, in una WebView di Flutter) e l'auto («Certo, voglio la scena
/// reale anche in macchina»: Android Auto, in una WebView sua sullo schermo
/// dell'auto). Una regia sola, così i due 3D dicono le stesse cose.
class Regia3d {
  Regia3d({
    required this.gestore,
    required this.posizione,
    required this.guida,
    required this.manda,
    required this.notte,
    required this.vista,
    required this.inquadratura,
    required this.onNonVa,
    this.segnalazioni,
    this.vicini,
    this.persone,
    this.onTocco,
    this.onToccata,
    this.orologio,
    this.attesa = const Duration(seconds: 15),
    this.piuVicina = 0,
    this.zoomScelto,
    this.inclinazione,
    this.inAuto = false,
    this.corsieRelay,
    Future<Uint8List?> Function(int z, int x, int y)? edifici,
  }) : edifici = edifici ?? GestoreEdifici.attuale?.tessera;

  /// Da dove vengono le corsie, nella vista a corsie (`null`: il relay
  /// dell'app, [CorsieRelay.attuale]).
  final CorsieRelay? corsieRelay;

  /// Gli edifici di Overture di una tessera ([GestoreEdifici]), se l'app li
  /// ha; `null`: la pagina usa quelli di sempre.
  final Future<Uint8List?> Function(int z, int x, int y)? edifici;

  final GestoreViaggio gestore;
  final GestorePosizione posizione;
  final GestoreGuida guida;

  /// Consegna un messaggio alla pagina.
  final void Function(Map<String, Object?>) manda;

  /// Giorno o notte, adesso.
  final bool Function() notte;

  /// La vista di adesso: inclinata o immersiva.
  final VistaMappa Function() vista;

  /// La telecamera voluta adesso.
  final Inquadratura3d Function() inquadratura;
  final Mappa3dNonVa onNonVa;
  final GestoreSegnalazioni? segnalazioni;
  final GestoreVicini? vicini;
  final GestorePersone? persone;

  /// Un tocco su qualcosa della mappa: gli elementi come li dà MapLibre.
  final void Function(List<Map<Object?, Object?>> elementi)? onTocco;

  /// Un dito ha spostato la mappa.
  final VoidCallback? onToccata;
  final DateTime Function()? orologio;

  /// Quanto si aspetta che la pagina sia pronta, prima di lasciar perdere.
  final Duration attesa;

  /// Livelli di zoom in più rispetto al telefono. Sull'auto lo schermo è
  /// largo e basso: allo zoom del telefono l'auto era piccola, lontana, e la
  /// scena piatta («lo zoom troppo lontano e piatto»).
  final double piuVicina;

  /// Lo zoom scelto da chi guida (i tasti, le dita), in livelli in più o in
  /// meno: sull'auto la scena 3D non ha altro modo di saperlo.
  final double Function()? zoomScelto;

  /// Lo zoom scelto è cambiato: la posizione si rimanda subito, con lui.
  void nuovoZoom() {
    _letturaMandata = null;
    _lettaMandata = null;
    _zoomSubito = true;
    dallaGuida();
  }

  /// Lo zoom l'ha appena scelto chi guida: la prossima posizione lo dice
  /// alla pagina, che ci va subito invece che piano.
  var _zoomSubito = false;

  /// L'inclinazione della telecamera, in gradi; `null`: quella della vista.
  /// Sull'auto più dall'alto: «voglio vederla un po' più dall'alto».
  final double? inclinazione;

  /// La pagina è quella dello schermo dell'auto (vedi `msgOpzioni`).
  final bool inAuto;

  /// Quante scene 3D girano adesso sullo schermo dell'auto (le regie con
  /// [inAuto], da [avvia] a [ferma]).
  ///
  /// «Quando è attiva la modalità 3D aumentata si rallenta anche lo
  /// smartphone: se lo utilizzo va lento il telefono e il navigatore.» Con la
  /// guida sull'auto e il navigatore aperto anche sul telefono le scene 3D
  /// sono due, intere, sulla stessa scheda grafica: quella del telefono fino
  /// a sessanta fotogrammi al secondo. Finché ce n'è una sull'auto, quella
  /// del telefono si fa leggera ([msgLeggera]).
  static final sullAuto = ValueNotifier<int>(0);
  var _contata = false;
  bool? _leggeraMandata;

  void _leggera() {
    if (inAuto || !_caricata || _finita) return;
    final si = sullAuto.value > 0;
    if (si == (_leggeraMandata ?? false)) return;
    _leggeraMandata = si;
    _manda(msgLeggera(si));
  }

  var _caricata = false;
  var _pronta = false;
  var _finita = false;
  Timer? _attesa;
  Timer? _guardia;
  Timer? _accelerometro;

  /// Quello che la pagina ha già: non si rimanda uguale.
  bool? _notte;
  Object? _viaggioMandato;
  bool? _arrivatiMandato;
  (int, int)? _frecciaMandata = (-1, -1);
  Object? _propostaMandata = 0;
  int? _letturaMandata;
  DateTime? _lettaMandata;
  ModoCamera3d? _modoMandato;
  double? _sopraMandato;
  double? _sinistraMandata;
  double? _destraMandata;
  VistaMappa? _vistaMandata;
  Segnaposto? _segnapostoMandato;
  Viaggio? _panoramicaDi;

  /// La pagina ha detto che è caricata.
  bool get caricata => _caricata;

  /// La pagina ha detto che disegna.
  bool get pronta => _pronta;

  /// Finita: non va, o chi la usa l'ha fermata.
  bool get finita => _finita;

  DateTime _ora() => (orologio ?? DateTime.now)();

  void avvia() {
    gestore.addListener(_viaggio);
    guida.addListener(dallaGuida);
    posizione.addListener(_dallaPosizione);
    segnalazioni?.addListener(_segnalazioni);
    guida.avvisi.addListener(_segnalazioni);
    vicini?.addListener(_vicini);
    persone?.addListener(_persone);
    guida.risparmio?.addListener(_risparmio);
    guida.auto.addListener(_dalCruscotto);
    if (inAuto) {
      _contata = true;
      sullAuto.value++;
    } else {
      sullAuto.addListener(_leggera);
    }
    _attesa = Timer(attesa, () {
      if (!_pronta) nonVa('tempo', ricorda: false);
    });
    // Col GPS muto nessuno chiama: la telecamera la si sistema da qui.
    _guardia = Timer.periodic(const Duration(seconds: 2), (_) => dallaGuida());
    // L'accelerazione del telefono, una quindicina di volte al secondo, in
    // guida e quando è tarata: il filtro della scena frena con l'auto.
    _accelerometro = Timer.periodic(const Duration(milliseconds: 66), (_) => _dallAccelerometro());
  }

  void _dallAccelerometro() {
    if (!_caricata || !guida.attiva) return;
    final s = guida.sensori?.stima;
    final ora = _ora();
    final a = s?.adesso(ora);
    if (s == null || a == null) return;
    _manda(msgAccelerazione(a: a, alle: ora, ritardo: s.ritardoGpsMisurato));
  }

  void ferma() {
    _finita = true;
    gestore.removeListener(_viaggio);
    guida.removeListener(dallaGuida);
    posizione.removeListener(_dallaPosizione);
    segnalazioni?.removeListener(_segnalazioni);
    guida.avvisi.removeListener(_segnalazioni);
    vicini?.removeListener(_vicini);
    persone?.removeListener(_persone);
    guida.risparmio?.removeListener(_risparmio);
    guida.auto.removeListener(_dalCruscotto);
    sullAuto.removeListener(_leggera);
    if (_contata) {
      _contata = false;
      sullAuto.value--;
    }
    _attesa?.cancel();
    _guardia?.cancel();
    _accelerometro?.cancel();
  }

  /// Il 3D non va: si ferma, e chi lo mostra torna alla mappa di sempre.
  void nonVa(String motivo, {required bool ricorda}) {
    if (_finita) return;
    _finita = true;
    _attesa?.cancel();
    debugPrint('mappa 3D: non va ($motivo), torna la mappa di sempre');
    onNonVa(motivo, ricorda: ricorda);
  }

  /// Manda un messaggio alla pagina (se c'è).
  void _manda(Map<String, Object?> m) {
    if (!_caricata || _finita) return;
    manda(m);
  }

  /// La pagina che va in secondo piano (o torna): smette di disegnare.
  ///
  /// Si ricorda anche prima che la pagina sia caricata: la sezione nascosta
  /// (il navigatore montato dietro la plancia di GdAHome) chiede la pausa
  /// subito, quando la pagina ancora non c'è, e quel messaggio andava perso:
  /// la scena partiva e disegnava, nascosta. La riceve in [_tutto].
  void pausa(bool si) {
    _pausa = si;
    _manda(msgPausa(si));
  }

  var _pausa = false;

  /// Un messaggio dalla pagina, così come arriva.
  void dallaMappa(String testo) {
    switch (MessaggioDalla3d.leggi(testo)) {
      case Caricata3d():
        _caricata = true;
        unawaited(_tutto());
      case Pronta3d():
        _pronta = true;
        _attesa?.cancel();
      case final Errore3d e:
        final (motivo, ricorda) = nonVaPer(e)!;
        nonVa(motivo, ricorda: ricorda);
      case final Prestazioni3d p:
        debugPrint('mappa 3D: ${p.fps} fotogrammi al secondo, ${p.triangoli} triangoli');
        if (nonVaPer(p) case (final motivo, final ricorda)) nonVa(motivo, ricorda: ricorda);
      case Toccata3d():
        onToccata?.call();
      case Tocco3d(:final elementi):
        onTocco?.call(elementi);
      case ChiestiEdifici3d(:final z, :final x, :final y):
        final e = edifici;
        if (e != null) unawaited(e(z, x, y).then((dati) => _manda(msgEdifici(z, x, y, dati))));
      case null:
        break;
    }
  }

  /// La pagina c'è: tutto da capo (le opzioni prima dello stile).
  Future<void> _tutto() async {
    _corsieMandate.clear();
    _corsieGuardateAlle = null;
    _viaggioMandato = null;
    _arrivatiMandato = null;
    _frecciaMandata = (-1, -1);
    _tracciaMandata = -1;
    _propostaMandata = 0;
    _letturaMandata = null;
    _lettaMandata = null;
    _modoMandato = null;
    _sopraMandato = null;
    // La pausa prima di tutto: la mappa non deve partire a disegnare.
    if (_pausa) _manda(msgPausa(true));
    _leggeraMandata = null;
    _leggera();
    opzioni(forza: true);
    _stile();
    // Le persone sono un cerchio e due scritte, senza immagini: subito.
    _persone();
    await _immagini();
    if (_finita) return;
    _viaggio();
    _segnalazioni();
    _vicini();
    _risparmio();
    comandi();
    dallaGuida();
  }

  /// Giorno o notte, la vista e il segnaposto: solo se cambiano.
  void opzioni({bool forza = false}) {
    if (!_caricata) return;
    final n = notte();
    final v = vista(), segnaposto = posizione.segnaposto;
    if (!forza && n == _notte && v == _vistaMandata && segnaposto == _segnapostoMandato) return;
    final cambiaNotte = _notte != null && n != _notte;
    _notte = n;
    _vistaMandata = v;
    _segnapostoMandato = segnaposto;
    _manda(msgOpzioni(notte: n, vista: v, segnaposto: segnaposto, edifici: edifici != null, inAuto: inAuto));
    if (cambiaNotte) _stile();
  }

  void _stile() {
    _manda(msgStile(stileMappa(scuro: _notte ?? false, chiaveTraffico: Servizi.chiaveTomTom)));
  }

  /// Le immagini dello stile: le stesse della mappa di sempre.
  Future<void> _immagini() async {
    Future<void> una(String nome, Future<Uint8List> Function() png) async {
      try {
        _manda(msgImmagine(nome, await png()));
      } catch (e) {
        debugPrint('mappa 3D, immagine $nome: $e');
      }
    }

    for (final s in Segnaposto.values) {
      await una(s.immagine, () async => (await rootBundle.load(s.asset)).buffer.asUint8List());
    }
    await una(immaginePuntaManovra, puntaManovraPng);
    await una(immagineBandieraArrivo, bandieraArrivoPng);
    try {
      for (final MapEntry(:key, :value) in (await iconeSegnalazioni()).entries) {
        _manda(msgImmagine(key, value));
      }
      for (final MapEntry(:key, :value) in (await iconePunti()).entries) {
        _manda(msgImmagine(key, value));
      }
    } catch (e) {
      debugPrint('mappa 3D, icone: $e');
    }
  }

  /* Sull'auto, arrivati, il percorso va via dalla scena come dalla mappa di
   * sempre (`PonteAuto._viaggio`): «guarda la linea verde dove sta, non è
   * dove è l'auto ma nel nulla». Fermata la guida il viaggio resta pronto
   * fino a «Fine», e la scena 3D continuava a disegnarlo: la fascia verde
   * della vista Corsie restava lì, fino alla meta, anche con l'auto altrove.
   * Sul telefono il riepilogo copre la mappa e «Fine» è lì: resta com'era. */
  bool get _arrivati => inAuto && !guida.attiva && guida.riepilogo != null;

  /// Il viaggio: il percorso (con le code) per il 3D, e le sorgenti di sempre
  /// (colonnine, meta, tappe; e il percorso per la vista da lontano).
  void _viaggio() {
    final stato = gestore.stato;
    final arrivati = _arrivati;
    if ((identical(stato, _viaggioMandato) && arrivati == _arrivatiMandato) || !_caricata) return;
    _viaggioMandato = stato;
    _arrivatiMandato = arrivati;
    final v = stato is ViaggioPronto && !arrivati ? stato.viaggio : null;
    _manda(msgPercorso(v));
    for (final MapEntry(key: id, value: dati) in datiViaggio(
      v,
      tappe: stato is ViaggioPronto ? stato.tappe : const [],
    ).entries) {
      _manda(msgSorgente(id, dati));
    }
    _frecciaMandata = (-1, -1);
    _tracciaMandata = -1;
    dallaGuida();
  }

  /// A ogni novità della guida: la posizione (una volta per lettura), la
  /// freccia della manovra, la telecamera.
  /// La versione della strada già fatta mandata alla pagina, e quando.
  var _tracciaMandata = -1;
  DateTime? _tracciaMandataAlle;

  void dallaGuida() {
    if (!_caricata || _finita) return;
    // Arrivati (o ripartiti): il percorso via dalla scena, o di nuovo dentro.
    if (_arrivati != _arrivatiMandato) return _viaggio();
    final g = guida;
    _corsie();
    // La strada già fatta, piatta a terra sotto il percorso: al più ogni tre secondi.
    if (g.versioneTraccia != _tracciaMandata) {
      final ora = _ora();
      final prima = _tracciaMandataAlle;
      if (g.traccia.isEmpty ||
          prima == null ||
          g.versioneTraccia - _tracciaMandata >= 4 ||
          ora.difference(prima) >= const Duration(seconds: 3)) {
        _tracciaMandata = g.versioneTraccia;
        _tracciaMandataAlle = ora;
        _manda(msgSorgente(sorgenteFatto, datiTraccia(g.traccia)));
      }
    }
    // Fuori guida niente avanzamento: quello rimasto è dell'ultima lettura in guida.
    final v = g.pronto?.viaggio, a = g.attiva ? g.avanzamento : null;
    // La freccia della prossima manovra, avvicinandosi.
    final chiave = chiaveFreccia(v, a?.prossima, a?.allaProssimaM, ricalcolo: g.ricalcolando);
    if (chiave != _frecciaMandata) {
      _frecciaMandata = chiave;
      _manda(chiave == null ? msgManovra(null, null) : msgManovra(v, a?.prossima));
    }
    // Nessun punto sul percorso e il GPS muto da dieci secondi: tutta la strada.
    if (a == null && posizione.tace(const Duration(seconds: 10)) && v != null) {
      final c = inquadratura();
      if (!identical(v, _panoramicaDi) && !c.libera) {
        _panoramicaDi = v;
        _modoMandato = ModoCamera3d.panoramica;
        _manda(msgCamera(ModoCamera3d.panoramica, sopra: c.sopra, riquadro: confini(v)));
      }
      return;
    }
    if (_panoramicaDi != null) {
      _panoramicaDi = null;
      comandi(forza: true);
    }
    final metri = g.metriStimati();
    final stimata = g.posizioneStimata();
    final qui = stimata?.punto ?? a?.posizioneSulPercorso ?? posizione.qui;
    if (qui == null) return;
    if (g.letture == _letturaMandata && posizione.lettoAlle == _lettaMandata) return;
    _letturaMandata = g.letture;
    _lettaMandata = posizione.lettoAlle;
    _manda(
      msgPosizione(
        qui: qui,
        rotta: stimata?.rotta ?? a?.rotta ?? posizione.rotta,
        rottaIncerta: stimata == null && a == null && !posizione.rottaConosciuta,
        metri: metri,
        // Fuori guida quella del GPS: la guida ha quella di quando guidava.
        velocitaMs: ((g.attiva ? g.velocitaMs : null) ?? posizione.velocitaAdesso() / 3.6),
        zoom:
            zoom3d(
              vista(),
              velocitaStradaKmh: a?.velocitaStradaKmh ?? 0,
              allaProssimaM: a == null ? 0 : (a.prossima == null ? a.restantiM : a.allaProssimaM),
              tipoProssima: a?.prossima?.tipo,
              corsieInAuto: inAuto && vista() == VistaMappa.corsie,
            ) +
            piuVicina +
            (zoomScelto?.call() ?? 0),
        // La stima è già portata ad adesso (`metriStimati`).
        quando: _ora(),
        lettura: g.letturaSulPercorso,
        zoomSubito: _zoomSubito,
        zoomScelto: zoomScelto?.call() ?? 0,
      ),
    );
    _zoomSubito = false;
  }

  /* ── Le corsie, nella vista a corsie ──────────────────────────────────
   *
   * Le tessere delle corsie lungo i prossimi tre chilometri del percorso, e
   * quella dove si è ([CorsieRelay]): ognuna va alla pagina appena arriva
   * (messaggio `corsie`), una volta. Si guarda al più ogni tre secondi. */
  final _corsieMandate = <({int x, int y})>{};
  final _corsieInArrivo = <({int x, int y})>{};
  DateTime? _corsieGuardateAlle;

  void _corsie() {
    if (vista() != VistaMappa.corsie) return;
    final ora = _ora();
    final prima = _corsieGuardateAlle;
    if (prima != null && ora.difference(prima) < const Duration(seconds: 3)) return;
    _corsieGuardateAlle = ora;
    final relay = corsieRelay ?? CorsieRelay.attuale;
    // In guida il percorso della guida da dove si è; col viaggio pronto ma
    // non ancora partito, dall'inizio.
    final stato = gestore.stato;
    final inGuida = guida.pronto?.viaggio;
    final percorso = _arrivati ? null : inGuida ?? (stato is ViaggioPronto ? stato.viaggio : null);
    final tessere = CorsieRelay.tessereDavanti(
      percorso: percorso?.percorso.punti ?? const [],
      daM: guida.metriStimati() ?? guida.avanzamento?.percorsiM ?? (percorso != null ? 0 : null),
      qui: guida.posizioneStimata()?.punto ?? posizione.qui,
    );
    var nuove = 0;
    for (final t in tessere) {
      if (_corsieMandate.contains(t) || _corsieInArrivo.contains(t)) continue;
      // Non troppe insieme: le altre al prossimo giro.
      if (++nuove > 12) break;
      _corsieInArrivo.add(t);
      unawaited(
        relay.tessera(t.x, t.y).then((dati) {
          _corsieInArrivo.remove(t);
          if (dati == null || _finita || !_caricata) return;
          _corsieMandate.add(t);
          _manda(msgCorsie(dati));
        }),
      );
    }
  }

  /* La velocità dell'auto dal cruscotto, alla pagina ogni volta che cambia:
   * il filtro della scena la usa per muovere la freccia senza il ritardo del
   * GPS. */
  DateTime? _velocitaMandata;
  void _dalCruscotto() {
    final auto = guida.auto;
    final kmh = auto.velocitaAuto(), alle = auto.velocitaLettaAlle;
    if (kmh == null || alle == null || alle == _velocitaMandata) return;
    _velocitaMandata = alle;
    _manda(msgVelocita(ms: kmh / 3.6, alle: alle));
  }

  /// Senza guida agganciata la posizione la dà il GPS.
  void _dallaPosizione() {
    if (guida.avanzamento != null) return;
    dallaGuida();
    if (posizione.segnaposto != _segnapostoMandato) opzioni();
  }

  /// La telecamera (e le opzioni): solo se cambia qualcosa.
  void comandi({bool forza = false}) {
    if (!_caricata) return;
    opzioni();
    final c = inquadratura();
    final modo = c.libera ? ModoCamera3d.libera : ModoCamera3d.segui;
    if (_panoramicaDi != null && !forza) return;
    if (!forza &&
        modo == _modoMandato &&
        c.sopra == _sopraMandato &&
        c.sinistra == _sinistraMandata &&
        c.destra == _destraMandata) {
      return;
    }
    _modoMandato = modo;
    _sopraMandato = c.sopra;
    _sinistraMandata = c.sinistra;
    _destraMandata = c.destra;
    _manda(msgCamera(modo, sopra: c.sopra, sinistra: c.sinistra, destra: c.destra, pitch: inclinazione));
  }

  void _segnalazioni() {
    final g = segnalazioni;
    if (g == null) return;
    _manda(msgSorgente(sorgenteSegnalazioni, datiSegnalazioni(g.vicine, guida.avvisi)));
  }

  void _vicini() {
    final v = vicini;
    if (v == null) return;
    for (final MapEntry(:key, :value) in v.dati().entries) {
      _manda(msgSorgente(key, value));
    }
  }

  void _persone() {
    final g = persone;
    if (g == null) return;
    _manda(msgSorgente(sorgentePersone, datiPersone(g.persone)));
  }

  void _risparmio() {
    final p = guida.risparmio?.proposta;
    if (identical(p, _propostaMandata)) return;
    _propostaMandata = p;
    _manda(msgRisparmio(p));
  }
}
