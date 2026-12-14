import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:gdanav_core/gdanav_core.dart';

import '../sorgenti/canale_ble.dart';
import '../sorgenti/sorgente_android_auto.dart';
import '../sorgenti/sorgente_gdahome.dart';
import '../sorgenti/sorgente_manuale.dart';
import 'archivio.dart';

/// L'autonomia che dice l'auto, se la dice da una fonte vera (non la
/// batteria scritta a mano), portata alla batteria di [batteriaAdesso].
/// `null` se l'auto non la dice.
///
/// Vale anche la stima fatta da una lettura vera dell'auto
/// ([StatoAuto.stimataDa]): l'arbitro ha già portato i suoi chilometri alla
/// batteria stimata, coi chilometri per punto dell'auto.
///
/// Anche una lettura vecchia vale. Dal campo: dalla casa 227 km al 53%, e in
/// guida «421 km». Home Assistant (anche attraverso GdAHome) data la lettura
/// con l'ultimo cambio dell'entità, e un'auto ferma in garage non cambia
/// niente per ore: la lettura sembrava vecchia, e si ripiegava sul consumo del
/// piano. Ma quanti chilometri fa con un punto di batteria l'auto lo sa meglio
/// di qualunque stima: se la lettura ha più di dieci minuti la si porta alla
/// batteria di adesso con quel rapporto, e resta sua.
double? autonomiaDellAuto(StatoAuto? s, {double? batteriaAdesso, required DateTime ora}) {
  final km = s?.autonomiaKm;
  if (s == null || km == null || !km.isFinite) return null;
  final da = s.sorgente == TipoSorgente.stima ? s.stimataDa : s.sorgente;
  if (da == null || da == TipoSorgente.stima || da == TipoSorgente.manuale) return null;
  if (ora.difference(s.letto) < const Duration(minutes: 10) || s.batteria <= 0) return km;
  return km * (batteriaAdesso ?? s.batteria) / s.batteria;
}

/// Tiene accese le sorgenti dei dati dell'auto e dice all'interfaccia
/// quale stato vale adesso, secondo lo switch «Fonte dati auto».
class GestoreAuto extends ChangeNotifier {
  GestoreAuto({
    required this.archivio,
    Future<CanaleObd> Function(String id)? apriObd,
    this.gdahome,
    DateTime Function()? ora,
  }) : arbitro = ArbitroSorgenti(capacitaUtileKwh: ProfiloVeicolo.esempio.capacitaUtileKwh),
       _apriObd = apriObd ?? CanaleBle.apri,
       _ora = ora ?? DateTime.now;

  final Future<CanaleObd> Function(String id) _apriObd;

  /// Che ora è, per il passo con cui si chiedono dati freschi. Nelle prove si
  /// sposta a mano, invece di aspettare un minuto vero.
  final DateTime Function() _ora;

  /// La foto della propria auto, se l'utente l'ha messa.
  String? foto;

  Future<void> impostaFoto(String? percorso) async {
    foto = percorso;
    await archivio.salvaFotoAuto(percorso);
    notifyListeners();
  }

  /// Il dongle OBD scelto, se c'è.
  ({String id, String nome})? dongle;

  /// Perché il dongle non dà dati, in parole; `null` se va.
  String? get erroreObd => switch (_sorgenti[TipoSorgente.obd]) {
    final SorgenteObd s => s.ultimoErrore,
    _ => null,
  };

  final Archivio archivio;
  final ArbitroSorgenti arbitro;
  final manuale = SorgenteManuale();

  /// La fonte GdAHome, quando GdANav gira dentro l'app GdAHome: si accende da
  /// sola, senza abbinamento. Come le altre fonti automatiche, la sua
  /// batteria vale solo con Premium (lì: la casa è Premium).
  final SorgenteGdahome? gdahome;

  final _sorgenti = <TipoSorgente, SorgenteDatiAuto>{};
  final _iscrizioni = <StreamSubscription<StatoAuto>>[];
  Timer? _orologio;

  Abbinamento? abbinamento;

  /// Elettrica: soste di ricarica, batteria, colonnine. Termica: il
  /// navigatore e basta.
  bool elettrica = true;

  Future<void> impostaElettrica(bool si) async {
    if (si == elettrica) return;
    elettrica = si;
    await archivio.salvaElettrica(si);
    notifyListeners();
  }

  /// Auto termica: cosa si mette nel serbatoio (per i prezzi).
  Carburante carburante = Carburante.benzina;

  Future<void> impostaCarburante(Carburante c) async {
    if (c == carburante) return;
    carburante = c;
    await archivio.salvaCarburante(c);
    notifyListeners();
  }

  /// Auto termica ibrida (full hybrid o e-Power): consuma meno in città, e
  /// la strada che risparmia si sceglie con la sua curva.
  bool ibrida = false;

  Future<void> impostaIbrida(bool si) async {
    if (si == ibrida) return;
    ibrida = si;
    await archivio.salvaIbrida(si);
    notifyListeners();
  }

  /// Auto termica plug-in: ha il serbatoio e si attacca anche alla presa.
  /// «Nella tipologia di auto manca la plug-in, per la quale ha senso avere
  /// le info sia sui distributori di benzina che sulle colonnine.» Per il
  /// percorso è un'ibrida (niente soste di ricarica: finita la batteria va a
  /// carburante); intorno mostra distributori **e** colonnine.
  bool plugin = false;

  Future<void> impostaPlugin(bool si) async {
    if (si == plugin) return;
    plugin = si;
    await archivio.salvaPlugin(si);
    notifyListeners();
  }

  /// Le colonnine intorno e sulla mappa: elettrica, o termica plug-in.
  bool get conColonnine => elettrica || plugin;

  /// I distributori coi prezzi: termica, anche plug-in.
  bool get conDistributori => !elettrica;

  /// Per i consumi del percorso: la curva dell'ibrida (anche la plug-in).
  bool get consumaDaIbrida => !elettrica && (ibrida || plugin);

  /// Con che auto si cercano le colonnine: quella scelta, o per la plug-in
  /// una con la sola presa Tipo 2 in alternata (le plug-in non caricano in
  /// continua, salvo poche).
  ProfiloVeicolo get veicoloPerLeColonnine => elettrica ? veicolo : profiloPlugin;

  static const profiloPlugin = ProfiloVeicolo(
    id: 'plugin',
    nome: 'Plug-in',
    massaKg: 1750,
    cdA: 0.65,
    crr: 0.009,
    capacitaUtileKwh: 14,
    potenzaAcKw: 7.4,
    connettori: {TipoConnettore.tipo2},
    curvaRicarica: [PuntoCurva(0, 7.4), PuntoCurva(100, 3)],
  );

  /// L'auto dell'utente: da lei dipendono consumi, soste e prese. È il
  /// modello scelto nel catalogo ([_scheda]) con la capacità vera della
  /// batteria, quando l'auto la dice (`ProfiloVeicolo.conCapacitaDi`).
  ProfiloVeicolo get veicolo => _veicolo;
  ProfiloVeicolo _veicolo = ProfiloVeicolo.esempio;
  ProfiloVeicolo _scheda = ProfiloVeicolo.esempio;
  StatoAuto? stato;

  /// Lo switch come l'ha messo l'utente. Senza Premium l'arbitro usa
  /// comunque la batteria scritta a mano ([modalita]); tornato Premium, torna
  /// la scelta dell'utente.
  ModalitaFonte sceltaUtente = const Automatica();

  /// Quello che l'arbitro usa adesso.
  ModalitaFonte get modalita => arbitro.modalita;

  /// Le fonti automatiche della batteria (Android Auto, OBD, gdahome, Home
  /// Assistant) sono Premium: senza, vale solo la batteria scritta a mano (e
  /// la stima che ne deriva).
  static const automatiche = {
    TipoSorgente.automotive,
    TipoSorgente.androidAuto,
    TipoSorgente.obd,
    TipoSorgente.gdahome,
    TipoSorgente.homeAssistant,
  };

  /// Premium attivo: fonti automatiche e Home Assistant. Vero finché l'app
  /// non dice altro (le prove).
  var premium = true;

  /// Premium cambia (comprato, scaduto, codice regalo): si accendono o si
  /// spengono Home Assistant e il dongle, e l'arbitro passa dalla scelta
  /// dell'utente alla batteria scritta a mano, o viceversa.
  Future<void> consentiPremium(bool si) async {
    if (si == premium) return;
    // Si perde Premium: la batteria appena letta dall'auto diventa quella
    // scritta a mano, per non restare senza.
    if (!si && elettrica && stato != null && automatiche.contains(stato!.sorgente)) {
      manuale.imposta(stato!.batteria);
      await Future<void>.delayed(Duration.zero);
    }
    premium = si;
    arbitro.modalita = _modalitaEffettiva;
    if (!si) {
      await _spegni(TipoSorgente.homeAssistant);
      await _spegni(TipoSorgente.obd);
    } else {
      if (abbinamento case final a?) await _accendi(SorgenteHomeAssistant(ClienteRelay(a)));
      if (dongle != null) await _accendiObd();
    }
    _aggiorna();
  }

  ModalitaFonte get _modalitaEffettiva => premium ? sceltaUtente : const Fissa(TipoSorgente.manuale);

  /// Il filo con Home Assistant, se l'auto è abbinata: la guida ci manda
  /// viaggio ed eventi.
  ClienteRelay? get relay => switch (_sorgenti[TipoSorgente.homeAssistant]) {
    final SorgenteHomeAssistant s => s.relay,
    _ => null,
  };

  /// Le sorgenti che questo telefono può usare adesso, per lo switch.
  Iterable<TipoSorgente> get disponibili => _sorgenti.keys;

  /// Home Assistant fa parte di Premium: senza, l'abbinamento resta salvato
  /// ma il collegamento non parte. Lo stesso di [premium].
  bool get homeAssistantConsentito => premium;
  set homeAssistantConsentito(bool si) => premium = si;

  Future<void> consentiHomeAssistant(bool si) => consentiPremium(si);

  /// Perché non arriva nessun dato dell'auto, quando lo si sa: la scheda lo
  /// dice invece di un «Nessun dato» muto. `null` se non c'è niente di
  /// collegato (allora va scelta una fonte).
  String? get percheSenzaDati {
    if (!premium && (gdahome != null || abbinamento != null || dongle != null)) {
      return 'La batteria letta dall\'auto fa parte di Premium: scrivila a mano';
    }
    if (gdahome case final g?) {
      if (!g.collegata) return 'GdAHome non è collegata alla casa';
      if (g.auto == null) return 'Nella plancia di GdAHome non c\'è un\'auto elettrica';
      if (g.ultima == null) return 'Nella sezione Auto di GdAHome manca il sensore della batteria, o non risponde';
    }
    if (abbinamento != null) {
      return switch (_sorgenti[TipoSorgente.homeAssistant]) {
        final SorgenteHomeAssistant h => percheHomeAssistant(h),
        _ => 'Home Assistant è abbinato, ma il collegamento non è partito',
      };
    }
    return null;
  }

  /// Dove si ferma il filo con Home Assistant: telefono → relay → Home
  /// Assistant → sensore della batteria.
  static String percheHomeAssistant(SorgenteHomeAssistant h) {
    final r = h.relay;
    if (!r.collegato) return 'Non raggiungo il relay di Home Assistant: controlla la rete';
    if (r.casa == false) {
      return 'Home Assistant non è collegato al relay: controlla l\'integrazione GdANav in Home Assistant';
    }
    if (r.scartate > 0 && r.aperte == 0) {
      return 'I dati di Home Assistant non si aprono: controlla l\'ora di Home Assistant o rifai l\'abbinamento';
    }
    if (h.senzaBatteria) {
      return 'Home Assistant non dice la batteria: scegli il sensore nell\'integrazione GdANav';
    }
    return 'Home Assistant è collegato, ma non ha ancora mandato la batteria';
  }

  /// In viaggio: che Home Assistant rilegga l'auto e mandi i dati freschi,
  /// sia dall'integrazione GdANav sia da GdAHome (che prima non lo chiedeva
  /// mai: i dati da GdAHome arrivavano solo quando l'integrazione dell'auto
  /// cambiava un valore, e «Da GdAHome · 2 h fa» restava lì).
  Future<void> chiediAggiornamento() async {
    _chiestoIl = _ora();
    await Future.wait([
      if (_sorgenti[TipoSorgente.homeAssistant] case final SorgenteHomeAssistant h) h.chiediAggiornamento(),
      if (gdahome case final g?) g.chiediAggiornamento(),
    ]);
  }

  /// Ogni quanto si chiedono dati freschi mentre qualcuno sta guardando.
  ///
  /// È lo stesso passo della guida (`GestoreGuida.intervalloDatiAuto`), e per
  /// la stessa ragione: molte integrazioni la batteria la rileggono solo se
  /// gliela si chiede.
  static const ognisQuanto = Duration(minutes: 1);

  DateTime _chiestoIl = DateTime(0);

  /// Se lo schermo dell'auto è acceso. Lo dice Android Auto
  /// (`SessioneGdanav`), e cambia una cosa sola ma grossa: **qualcuno sta
  /// guardando**.
  ///
  /// Dal campo: «i dati batteria non si aggiornano finché non apro l'app dal
  /// cellulare». Era vero, ed era questo. I dati freschi si chiedevano solo
  /// mentre si guidava verso una meta (`GestoreGuida._forseChiediDati`), e
  /// lungo il resto del tempo — schermo dell'auto acceso, mappa davanti,
  /// nessun percorso impostato — non li chiedeva nessuno. Restava quello che
  /// Home Assistant aveva mandato per conto suo, che su molte integrazioni
  /// vuol dire ogni mezz'ora o all'apertura dell'app.
  ///
  /// Guidare non è l'unico modo di guardare la batteria: la si guarda anche
  /// fermi in garage, prima di partire, o girando senza una meta.
  bool get schermoDellAutoAcceso => _schermoDellAuto;
  bool _schermoDellAuto = false;

  /// Lo schermo dell'auto si è acceso o spento. Acceso, i dati freschi si
  /// chiedono subito e poi ogni minuto: si è appena saliti in macchina, ed è
  /// il momento in cui il numero vecchio si nota di più.
  void schermoDellAuto(bool acceso) {
    if (acceso == _schermoDellAuto) return;
    _schermoDellAuto = acceso;
    if (acceso) unawaited(chiediAggiornamento());
  }

  /// Un'auto scelta davvero, in «La tua auto» o dalla plancia di gdahome:
  /// finché no, [veicolo] è il profilo d'esempio.
  bool veicoloScelto = false;

  /// C'è un'auto elettrica da qualche parte: scelta, nella plancia di
  /// GdAHome, o una fonte della batteria collegata (Home Assistant, il
  /// dongle). Senza niente di tutto questo, e senza batteria, il navigatore
  /// non insiste a chiederla: propone l'auto termica.
  bool get elettricaConfigurata => veicoloScelto || gdahome?.auto != null || abbinamento != null || dongle != null;

  Future<void> avvia() async {
    _scheda = _veicolo = await archivio.veicolo();
    veicoloScelto = await archivio.veicoloScelto();
    elettrica = await archivio.elettrica();
    carburante = await archivio.carburante();
    ibrida = await archivio.ibrida();
    plugin = await archivio.plugin();
    arbitro.capacitaUtileKwh = veicolo.capacitaUtileKwh;
    sceltaUtente = await archivio.fonte();
    arbitro.modalita = _modalitaEffettiva;
    abbinamento = await archivio.abbinamento();
    await _accendi(manuale);
    await _accendi(SorgenteAndroidAuto(onVelocita: _velocita));
    if (gdahome case final g?) {
      await _accendi(g);
      g.addListener(_autoDaGdahome);
      await _autoDaGdahome();
    }
    if (abbinamento != null && premium) {
      await _accendi(SorgenteHomeAssistant(ClienteRelay(abbinamento!)));
    }
    foto = await archivio.fotoAuto();
    dongle = await archivio.dongleObd();
    if (dongle != null && premium) unawaited(_accendiObd());
    // Anche senza letture nuove l'età del dato cambia: si ricalcola ogni tanto.
    _orologio = Timer.periodic(const Duration(seconds: 5), (_) {
      _aggiorna();
      _forseChiedi();
    });
    // Aprendo l'app e tornandoci si guarda la batteria: dati freschi subito,
    // non quelli di quando l'integrazione dell'auto ha aggiornato l'ultima
    // volta.
    try {
      _ritorno = AppLifecycleListener(onResume: () => unawaited(chiediAggiornamento()));
    } catch (_) {
      // Senza Flutter intorno (le prove in Dart puro) non c'è un ritorno.
    }
    unawaited(chiediAggiornamento());
  }

  AppLifecycleListener? _ritorno;

  /// L'auto della plancia di GdAHome diventa la tua auto: marca e modello
  /// cercati nel catalogo.
  ///
  /// Quando nella plancia si cambia auto, cambia anche qui, subito. Finché
  /// l'auto della plancia resta la stessa, invece, una scelta fatta a mano in
  /// «La tua auto» non si tocca: GdAHome può aver scritto un modello che il
  /// catalogo non ha, o una versione vicina.
  ///
  /// E quando nella plancia l'auto non c'è più, se ne va anche da qui
  /// ([_senzaAutoDiGdahome]).
  ///
  /// Un giro alla volta: la fonte avvisa a ogni lettura, e un'auto che
  /// sparisce e torna (si cambia plancia e si torna indietro) non deve
  /// trovare a metà quello che il giro di prima sta ancora scrivendo. Chi
  /// avvisa mentre un giro è in corso ne fa fare un altro subito dopo, con
  /// quello che la fonte dice allora.
  Future<void> _autoDaGdahome() async {
    if (_seguendoGdahome) {
      _ancoraGdahome = true;
      return;
    }
    _seguendoGdahome = true;
    try {
      do {
        _ancoraGdahome = false;
        await _seguiGdahome();
      } while (_ancoraGdahome);
    } finally {
      _seguendoGdahome = false;
    }
  }

  bool _seguendoGdahome = false;
  bool _ancoraGdahome = false;

  Future<void> _seguiGdahome() async {
    final g = gdahome;
    if (g == null) return;
    final a = g.auto;
    if (a == null) {
      // Finché GdAHome non ha detto niente non si tocca niente: all'avvio la
      // casa risponde un momento dopo, e l'auto salvata vale ancora.
      if (g.autoDetta) await _senzaAutoDiGdahome();
      return;
    }
    final chiave = '${a.marca}|${a.modello}|${a.kwh ?? ''}';
    final prima = _autoGdahomeVista ??= await archivio.autoGdahome() ?? '';
    if (chiave == prima && veicolo.id != ProfiloVeicolo.esempio.id) return;
    _autoGdahomeVista = chiave;
    await archivio.salvaAutoGdahome(chiave);
    final v = veicoloPerNome(a.marca, a.modello, kwh: a.kwh);
    if (v == null || v.id == veicolo.id) return;
    // Un'auto scelta a mano si ricorda: torna quando dalla plancia l'auto
    // sparisce. Quella messa dall'auto di prima della plancia no.
    if (veicoloScelto && !await _messaDaGdahome(prima)) await archivio.salvaVeicoloPrimaDiGdahome(_scheda.id);
    await _mettiVeicolo(v);
    await archivio.salvaVeicoloDaGdahome(v.id);
  }

  String? _autoGdahomeVista;

  /// Nella plancia di GdAHome non c'è (più) un'auto: tolta, sezione Auto
  /// spenta, o scelta una plancia che non ne ha.
  ///
  /// Dal campo: «se seleziono una plancia dove non c'è l'auto, nel navigatore
  /// restano i dati dell'auto». Restavano la sua ultima lettura, nell'arbitro
  /// (che la tiene per quanto è vecchia: «Ultimo dato da GdAHome · 2 h fa»),
  /// e il suo modello come auto scelta. Adesso la lettura si dimentica — vale
  /// la batteria scritta a mano, se c'è, se no la scheda dice perché non ci
  /// sono dati ([percheSenzaDati]) — e il modello se ne va **solo se l'aveva
  /// messo GdAHome**: torna l'auto scelta a mano che aveva sostituito, o
  /// nessuna (il profilo d'esempio). Un'auto scelta a mano non si toglie mai.
  Future<void> _senzaAutoDiGdahome() async {
    arbitro.dimentica(TipoSorgente.gdahome);
    _aggiorna();
    final vista = _autoGdahomeVista ??= await archivio.autoGdahome() ?? '';
    if (!await _messaDaGdahome(vista)) return;
    final prima = veicoloPerId(await archivio.veicoloPrimaDiGdahome() ?? '');
    if (prima != null) {
      await scegliVeicolo(prima);
    } else {
      _scheda = ProfiloVeicolo.esempio;
      _veicolo = _scheda.conCapacitaDi(stato);
      veicoloScelto = false;
      arbitro.capacitaUtileKwh = _scheda.capacitaUtileKwh;
      await archivio.salvaVeicolo(null);
      await archivio.salvaVeicoloDaGdahome(null);
      notifyListeners();
    }
    // Se quell'auto torna nella plancia, torna anche qui.
    _autoGdahomeVista = '';
    await archivio.salvaAutoGdahome(null);
  }

  /// Se l'auto scelta adesso l'ha messa la plancia di GdAHome, e non chi usa
  /// l'app. [vista] è l'ultima auto vista nella plancia (`Archivio.autoGdahome`).
  ///
  /// Un'installazione di prima non lo scriveva: lì vale «è quella che il
  /// catalogo dà per l'ultima auto vista nella plancia».
  Future<bool> _messaDaGdahome(String vista) async {
    if (!veicoloScelto) return false;
    final chi = await archivio.veicoloDaGdahome();
    if (chi != null) return chi == _scheda.id;
    final parti = vista.split('|');
    if (parti.length < 3) return false;
    final modello = parti.sublist(1, parti.length - 1).join('|');
    return veicoloPerNome(parti.first, modello, kwh: double.tryParse(parti.last))?.id == _scheda.id;
  }

  /// Un'auto scelta a mano, in «La tua auto».
  Future<void> scegliVeicolo(ProfiloVeicolo v) async {
    await _mettiVeicolo(v);
    // Da adesso è una scelta di chi usa l'app: non se ne va con l'auto della
    // plancia di GdAHome, e non c'è più un'auto di prima da rimettere.
    await archivio.salvaVeicoloDaGdahome(Archivio.sceltoAMano);
    await archivio.salvaVeicoloPrimaDiGdahome(null);
  }

  Future<void> _mettiVeicolo(ProfiloVeicolo v) async {
    _scheda = v;
    _veicolo = v.conCapacitaDi(stato);
    veicoloScelto = true;
    arbitro.capacitaUtileKwh = v.capacitaUtileKwh;
    await archivio.salvaVeicolo(v);
    notifyListeners();
  }

  /// I chilometri che restano: quelli dell'auto se li dice (vedi
  /// [autonomiaDellAuto]), altrimenti una stima col consumo di riferimento
  /// del modello.
  double? autonomiaKm() {
    final s = stato;
    if (s == null) return null;
    if (autonomiaDellAuto(s, ora: _ora()) case final km?) return km;
    return s.batteria / 100 * veicolo.capacitaUtileKwh / consumoDiRiferimentoKwh100() * 100;
  }

  /// Quanto consuma il modello scelto a 90 km/h in piano, in kWh ogni 100
  /// km: i consumi fissi sì, il clima no.
  ///
  /// È il riferimento dell'autonomia quando l'auto non la dice: qui, e in
  /// guida come pavimento sotto il consumo del piano (vedi
  /// `GestoreGuida.autonomiaOra`).
  double consumoDiRiferimentoKwh100() =>
      consumoMedioWhKm(const [Tratto(lunghezzaM: 1000, velocitaKmh: 90)], veicolo) / 10;

  /// Senza Premium lo switch non si cambia (le fonti automatiche hanno il
  /// lucchetto): resta la batteria scritta a mano, e la scelta di prima
  /// torna col Premium.
  Future<void> cambiaModalita(ModalitaFonte m) async {
    if (!premium) return;
    sceltaUtente = m;
    arbitro.modalita = _modalitaEffettiva;
    await archivio.salvaFonte(m);
    _aggiorna();
  }

  Future<void> abbina(Abbinamento a) async {
    await _spegni(TipoSorgente.homeAssistant);
    abbinamento = a;
    await archivio.salvaAbbinamento(a);
    if (premium) await _accendi(SorgenteHomeAssistant(ClienteRelay(a)));
    notifyListeners();
  }

  Future<void> scollega() async {
    await _spegni(TipoSorgente.homeAssistant);
    abbinamento = null;
    await archivio.salvaAbbinamento(null);
    notifyListeners();
  }

  /// Il dongle col profilo della marca dell'auto (quello standard se non
  /// c'è ancora uno specifico).
  Future<void> _accendiObd() async {
    final d = dongle;
    if (d == null) return;
    await _accendi(SorgenteObd(apri: () => _apriObd(d.id), profilo: profiloPerMarca(veicolo.marca)));
    notifyListeners();
  }

  Future<void> usaDongle(String id, String nome) async {
    await _spegni(TipoSorgente.obd);
    dongle = (id: id, nome: nome);
    await archivio.salvaDongleObd(dongle);
    notifyListeners();
    if (premium) await _accendiObd();
  }

  /// Il giro di sola lettura per conoscere l'auto: si ferma la lettura
  /// normale, si esplora, si riaccende.
  Future<String> esploraObd({void Function(String riga)? onRiga}) async {
    final d = dongle;
    if (d == null) throw const ErroreObd('nessun dongle scelto');
    await _spegni(TipoSorgente.obd);
    Elm327? elm;
    try {
      elm = Elm327(await _apriObd(d.id));
      final auto = '# ${veicolo.nome} · dongle ${d.nome}';
      onRiga?.call(auto);
      return '$auto\n${await EsploraObd(elm, onRiga: onRiga).esegui()}';
    } finally {
      await elm?.chiudi().catchError((Object _) {});
      await _accendiObd();
    }
  }

  Future<void> togliDongle() async {
    await _spegni(TipoSorgente.obd);
    dongle = null;
    await archivio.salvaDongleObd(null);
    notifyListeners();
  }

  Future<void> _accendi(SorgenteDatiAuto s) async {
    _sorgenti[s.tipo] = s;
    _iscrizioni.add(
      s.letture.listen((l) {
        // Con l'ora d'arrivo: una lettura nuova vale da adesso anche se Home
        // Assistant la data col suo ultimo cambio (`ArbitroSorgenti.registra`).
        arbitro.registra(l, ricevuto: DateTime.now());
        _aggiorna();
      }),
    );
    try {
      await s.avvia();
    } catch (e) {
      debugPrint('Sorgente ${s.tipo.name} non disponibile: $e');
    }
  }

  Future<void> _spegni(TipoSorgente tipo) async {
    await _sorgenti.remove(tipo)?.ferma();
  }

  /* Dati freschi a Home Assistant, se c'è qualcuno che guarda.
   *
   * «Qualcuno guarda» qui vuol dire lo schermo dell'auto acceso. Il telefono
   * lo dice da sé — la sezione aperta chiama [chiediAggiornamento] quando si
   * apre — e mentre si guida ci pensa già la guida, col suo passo. Senza
   * nessuno che guarda non si chiede niente: una richiesta a Home Assistant
   * ogni minuto per tutta la notte non serve a nessuno e si paga.
   *
   * Si guarda l'orologio e non un timer suo: il giro dei cinque secondi c'è
   * già, e un timer in più è una cosa in più da spegnere. */
  void _forseChiedi() {
    if (vaChiestoAdesso) unawaited(chiediAggiornamento());
  }

  /// Se adesso tocca chiedere dati freschi: qualcuno guarda, ed è passato il
  /// passo dall'ultima volta.
  bool get vaChiestoAdesso => _schermoDellAuto && _ora().difference(_chiestoIl) >= ognisQuanto;

  void _aggiorna() {
    stato = arbitro.statoAttuale(DateTime.now());
    _veicolo = _scheda.conCapacitaDi(stato);
    // La velocità di una lettura (Home Assistant, GdAHome) con la sua ora,
    // e una volta sola. Prima a ogni giro di cinque secondi si rimetteva
    // l'ultima letta come se fosse di adesso: una lettura vecchia di minuti
    // («30 km/h») tornava fresca per tre secondi ogni cinque, e a macchina
    // ferma la freccia correva avanti da sola. Dal campo: «non è possibile
    // che o si ferma oppure improvvisamente corre da sola la freccia anche
    // quando la macchina è ferma».
    if ((stato?.velocitaKmh, stato?.letto) case (final v?, final letto?)) {
      if (letto != _lettaUsata) {
        _lettaUsata = letto;
        if (_velocitaLetta == null || letto.isAfter(_velocitaLetta!)) {
          _velocitaAuto = v;
          _velocitaLetta = letto;
        }
      }
    }
    notifyListeners();
  }

  /// In guida, l'energia consumata (o recuperata, negativa) da quando la
  /// guida l'ha detto l'ultima volta, in kWh: la stima della batteria parte
  /// dall'ultima lettura vera e scende con questo, finché non ne arriva
  /// un'altra (`ArbitroSorgenti.registraConsumo`). Non si avvisa nessuno: chi
  /// lo chiama (la guida) avvisa da sé a ogni posizione.
  void consumato(double kWh) {
    if (kWh == 0 || !kWh.isFinite) return;
    final ora = DateTime.now();
    arbitro.registraConsumo(kWh, ora: ora);
    stato = arbitro.statoAttuale(ora);
  }

  /// La velocità del cruscotto (Android Auto, Home Assistant), per il
  /// tachimetro: più precisa del GPS.
  double? _velocitaAuto;
  DateTime? _velocitaLetta;

  /// Android Auto: la velocità arriva adesso, ed è di adesso.
  void _velocita(double kmh) {
    _velocitaAuto = kmh;
    _velocitaLetta = DateTime.now();
    notifyListeners();
  }

  /// Quando l'auto ha MISURATO l'ultima velocità (non quando è arrivata):
  /// la scena 3D la usa solo se è fresca. Una sorgente lenta (Home Assistant
  /// che si aggiorna ogni tanto) ha un'ora vecchia, e lì viene scartata.
  /// L'ultima, chiunque l'abbia detta: prima restava per sempre l'ora della
  /// lettura di Home Assistant, e quella di Android Auto, fresca, non
  /// arrivava più alla scena.
  DateTime? get velocitaLettaAlle => _velocitaLetta;

  /// L'ora della lettura di cui si è già presa la velocità.
  DateTime? _lettaUsata;

  /// `null` se l'auto non la dice o tace da più di tre secondi.
  double? velocitaAuto() {
    final t = _velocitaLetta;
    if (t == null || DateTime.now().difference(t) > const Duration(seconds: 3)) return null;
    return _velocitaAuto;
  }

  @override
  void dispose() {
    _orologio?.cancel();
    _ritorno?.dispose();
    gdahome?.removeListener(_autoDaGdahome);
    for (final i in _iscrizioni) {
      i.cancel();
    }
    for (final s in _sorgenti.values) {
      s.ferma();
    }
    super.dispose();
  }
}
