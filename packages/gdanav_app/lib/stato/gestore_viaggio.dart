import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../servizi.dart';
import 'archivio.dart';
import 'gestore_auto.dart';
import 'gestore_consumo.dart';
import '../risorse.dart';
import 'gestore_premium.dart';
import 'gestore_risparmio.dart';
import 'gestore_ztl.dart';

/// A che punto è il viaggio.
sealed class StatoViaggio {
  const StatoViaggio();
}

class NessunViaggio extends StatoViaggio {
  const NessunViaggio();
}

class Calcolo extends StatoViaggio {
  Calcolo(this.destinazione);
  final Luogo destinazione;

  /// A che punto è: cambia mentre si calcola.
  FaseViaggio fase = FaseViaggio.percorso;
}

class ViaggioPronto extends StatoViaggio {
  const ViaggioPronto(
    this.destinazione,
    this.viaggio,
    this.batteriaPartenza, {
    required this.calcolatoAlle,
    this.termica = false,
    this.senzaSoste = false,
    this.scelte = const [],
    this.scelta = 0,
    this.tappe = const [],
    this.scartoTraffico = Duration.zero,
  });
  final Luogo destinazione;
  final Viaggio viaggio;
  final double batteriaPartenza;

  /// Quanto il traffico riletto dopo il piano ha allungato (o accorciato)
  /// la strada: il piano delle soste ha la durata di quando è stato fatto,
  /// e senza questo l'ora d'arrivo con le soste restava quella di prima
  /// anche con dieci minuti di coda in più.
  final Duration scartoTraffico;

  /// I percorsi fra cui scegliere (col traffico, se c'è), e quale si sta
  /// usando. Vuota con le tappe o se il server ne dà uno solo.
  final List<PercorsoCalcolato> scelte;
  final int scelta;

  /// Dove si passa prima della meta, in ordine.
  final List<Luogo> tappe;

  /// Auto termica: solo il percorso, senza batteria né soste.
  final bool termica;

  /// Auto elettrica senza Premium: il percorso e basta, senza le soste di
  /// ricarica (sono Premium). La batteria resta quella scritta a mano.
  final bool senzaSoste;

  /// Solo il percorso, senza piano della batteria: termica, o elettrica
  /// senza Premium.
  bool get soloPercorso => termica || senzaSoste;

  /// Per dire l'ora d'arrivo: partenza adesso più la durata.
  final DateTime calcolatoAlle;

  DateTime? get arrivoAlle => soloPercorso
      ? calcolatoAlle.add(viaggio.percorso.durata)
      : viaggio.piano == null
      ? null
      : calcolatoAlle.add(viaggio.piano!.durata + scartoTraffico);
}

class ErroreViaggio extends StatoViaggio {
  const ErroreViaggio(this.messaggio, {this.destinazione, this.senzaBatteria});
  final String messaggio;
  final Luogo? destinazione;

  /// Le soste non si calcolano perché manca la batteria, e perché: la
  /// scheda (e l'auto) propongono di scriverla o di passare alla termica.
  /// `null` per gli altri errori.
  final SenzaBatteria? senzaBatteria;
}

/// Perché un viaggio elettrico non sa quanta batteria c'è.
enum SenzaBatteria {
  /// Nessuna auto elettrica configurata: né scelta in «La tua auto», né
  /// nella plancia di GdAHome, né una fonte collegata. Prima cosa da
  /// proporre: l'auto termica.
  nessunaElettrica(
    'Non trovo un\'auto elettrica configurata. Passiamo all\'auto termica?',
    'Non trovo un\'auto elettrica. Passiamo all\'auto termica?',
  ),

  /// L'auto elettrica c'è, ma la batteria no (né dall'auto né scritta).
  /// Prima cosa da proporre: scriverla; la termica resta lì accanto.
  batteriaIgnota(
    'Non so quanta batteria hai: scrivila per calcolare le soste di ricarica.',
    'Non so quanta batteria hai: scrivila sul telefono, o passa all\'auto termica.',
  );

  const SenzaBatteria(this.messaggio, this.inAuto);

  /// Il testo della scheda sul telefono.
  final String messaggio;

  /// Il testo sullo schermo dell'auto, dove la batteria non si scrive.
  final String inAuto;
}

/// Costruisce il pianificatore con le impostazioni del momento: nelle prove
/// se ne passa uno finto.
typedef CostruisciPianificatore = PianificatoreViaggio Function(
  Impostazioni impostazioni,
  ProfiloVeicolo profilo,
  PreferenzeRicarica preferenze,
  OpzioniPercorso opzioni,
);

/// L'archivio delle colonnine dentro l'app: si legge una volta, su un altro
/// filo (sono decine di migliaia).
Future<ArchivioColonnine> archivioColonnine() => _archivio ??= _leggiArchivio();
Future<ArchivioColonnine>? _archivio;

Future<ArchivioColonnine> _leggiArchivio() async {
  try {
    final testo = await rootBundle.loadString('$radiceRisorse/colonnine.json');
    return await Isolate.run(() => ArchivioColonnine.leggi(testo));
  } catch (e) {
    debugPrint('archivio colonnine: $e');
    return ArchivioColonnine.vuoto;
  }
}

PianificatoreViaggio pianificatoreVero(
  Impostazioni i,
  ProfiloVeicolo profilo,
  PreferenzeRicarica preferenze,
  OpzioniPercorso opzioni,
) {
  // TomTom se c'è la chiave: i suoi tempi sono già quelli del traffico di
  // adesso, e le code arrivano nella stessa risposta. Valhalla resta la
  // riserva, sul server pubblico di FOSSGIS.
  final tomtom = i.percorsiDaTomTom ? ClienteTomTom(i.chiaveTomTom) : null;
  final valhalla = tomtom != null
      ? null
      : ClienteValhalla(
          Uri.parse(i.valhalla.endsWith('/') ? i.valhalla : '${i.valhalla}/'),
          chiave: i.chiaveValhalla.isEmpty ? null : i.chiaveValhalla,
        );
  // Il traffico si va a prendere a parte solo per Valhalla, che non lo
  // conosce: chiederlo due volte a TomTom sarebbe sprecare il piano e
  // sommare due volte le stesse code.
  final traffico = tomtom != null ? null : _traffico;
  // Le strade fra cui scegliere col consumo di ognuna (il modello dell'auto),
  // e in più la strada «eco» se è davvero un'altra: come in ABRP, ognuna col
  // suo nome — più rapida, risparmia energia, tempo simile.
  final consumo = GestoreRisparmio.attuale?.modello();
  Future<List<PercorsoCalcolato>> strade(Punto da, Punto a, List<Rettangolo> evita) async {
    final eco = consumo == null
        ? null
        : tomtom!
              .calcola([da, a], opzioni: opzioni, evita: evita, eco: true, consumo: consumo)
              .then<PercorsoCalcolato?>((p) => p, onError: (Object _) => null);
    final rapide = await tomtom!.alternative(da, a, opzioni: opzioni, evita: evita, consumo: consumo);
    final e = await eco;
    if (e == null) return rapide;
    // La strada eco non deve entrare in una ZTL attiva senza permesso: le
    // ZTL da girare al largo si decidono sulla strada principale.
    final zone = await archivioZtl();
    final permessi = GestoreZtl.attuale?.permessi ?? const <String, bool>{};
    if (PercorsiConZtl.vietate(zone, e, DateTime.now(), permessi).isNotEmpty) return rapide;
    return conStradaEco(rapide, e);
  }

  // Le ZTL: né TomTom né Valhalla le conoscono. Le gira al largo chi chiede
  // il percorso, con le «aree da evitare», quando sono attive e non si ha il
  // permesso. Prima solo con TomTom: col server gratuito il percorso ci
  // passava dentro («Sarebbe utilissimo aggiungere anche "Evita ZTL"»).
  // Con «Evita ZTL» spento ci si passa, e la guida avvisa al varco.
  final ztl = !opzioni.evitaZtl
      ? null
      : tomtom != null
      ? PercorsiConZtl(
          zone: archivioZtl,
          permessi: () async => GestoreZtl.attuale?.permessi ?? const {},
          calcola: (tappe, evita) => tomtom.calcola(tappe, opzioni: opzioni, evita: evita),
          alternative: strade,
        )
      : PercorsiConZtl(
          zone: archivioZtl,
          permessi: () async => GestoreZtl.attuale?.permessi ?? const {},
          calcola: (tappe, evita) => valhalla!.calcola(tappe, opzioni: opzioni, evita: evita),
          alternative: (da, a, evita) => valhalla!.alternative(da, a, opzioni: opzioni, evita: evita),
        );
  // I pedaggi veri da HERE, se c'è la chiave, sul percorso già scelto: se
  // HERE non risponde resta la stima.
  Future<PercorsoCalcolato> conPedaggiVeri(PercorsoCalcolato p) async {
    final here = _pedaggiHere;
    if (here == null || !p.conPedaggi) return p;
    final pagamenti = await here.di(p, opzioni.classePedaggio);
    return pagamenti == null ? p : p.conPagamenti(pagamenti);
  }

  return PianificatoreViaggio(
    percorsi: (tappe) async =>
        conPedaggiVeri(await (ztl?.percorso(tappe) ?? valhalla!.calcola(tappe, opzioni: opzioni))),
    alternative: (da, a) async =>
        Future.wait((await (ztl?.scelte(da, a) ?? valhalla!.alternative(da, a, opzioni: opzioni))).map(conPedaggiVeri)),
    seguendo: (p) async =>
        conPedaggiVeri(await (tomtom?.seguendo(p, opzioni: opzioni) ?? valhalla!.seguendo(p, opzioni: opzioni))),
    // Il traffico di adesso sul percorso (per tutti, se c'è la chiave
    // TomTom): arrivo e soste lo mettono in conto.
    traffico: traffico?.applica,
    /* Tutte le fonti insieme, non la prima che risponde.
     *
     * Era una catena: Open Charge Map, e se rispondeva ci si fermava lì.
     * Ma le fonti non dicono la stessa cosa — intorno a Napoli Open Charge
     * Map conosce 143 colonnine, e da sola diventava tutto quello che l'app
     * sapeva, mentre l'archivio di OpenStreetMap ne ha molte di più. Adesso
     * si chiedono insieme e si fondono: quelle a meno di sessanta metri sono
     * la stessa, e resta quella che conosce più prese.
     *
     * Overpass resta solo come riserva: è lento (in CI scade anche dopo
     * cinquanta secondi) e non deve rallentare ogni viaggio. */
    colonnine: _conLoStato(
      FonteColonnineUnite([
        if (i.chiaveOcm.isNotEmpty) ClienteOpenChargeMap(chiave: i.chiaveOcm),
        ColonnineLocali(archivioColonnine(), riserva: ClienteColonnineRelay(Uri.parse(Servizi.segnalazioni))),
      ], riserva: ClienteOverpass()),
    ),
    profilo: profilo,
    preferenze: preferenze,
    // Libere e occupate in tempo reale (Premium).
    disponibilita: GestorePremium.attivo.value ? _disponibilita : null,
  );
}

/// «Nel calcolo del percorso devi vedere quelle libere e in servizio»: con
/// Premium le colonnine lungo la strada arrivano al pianificatore con lo
/// stato di tutta Italia già dentro, e le soste si scelgono sapendolo.
FonteColonnine _conLoStato(FonteColonnine fonte) => GestorePremium.attivo.value
    ? ColonnineConStato(
        fonte,
        stati: statiDiTuttaItalia,
        inOrdine: () async => (await archivioColonnine()).evseInOrdine,
        attesa: attesaDelloStato,
      )
    : fonte;

/// Quanto il calcolo del viaggio aspetta lo stato di tutta Italia, trovate le
/// colonnine lungo la strada: poi va avanti senza (`ColonnineConStato`).
const attesaDelloStato = Duration(seconds: 3);

/// Fa partire la lettura dello stato di tutta Italia senza aspettarla: chi
/// calcola un viaggio la chiede appena si sa che servirà, e intanto cerca la
/// strada. Senza Premium non fa niente.
void scaldaLoStatoDelleColonnine() {
  if (!GestorePremium.attivo.value) return;
  unawaited(statiDiTuttaItalia().then<void>((_) {}, onError: (Object _) {}));
}

/// La PUN, una per tutta l'app: le credenziali ospite, lo stato di tutta
/// Italia letto e quello di ogni colonnina toccata. Lo stato di tutta Italia
/// sono sette richieste e quasi nove megabyte: vale otto minuti, e chi lo
/// chiede mentre arriva — la mappa, il percorso — aspetta la stessa lettura.
final _pun = DisponibilitaPun(validitaTutti: const Duration(minutes: 8));

/// Lo stato di adesso di ogni punto di ricarica d'Italia (con Premium),
/// EVSE ID → `AVAILABLE`, `CHARGING`…: la mappa ne colora le colonnine, il
/// percorso ne sceglie le soste. Senza Premium, niente.
Future<Map<String, String>> statiDiTuttaItalia() =>
    GestorePremium.attivo.value ? _pun.statiDiTutti() : Future.value(const <String, String>{});

/// Libere e occupate adesso: dalla PUN per le colonnine che ne hanno gli EVSE
/// ID — gratis, punto per punto, chiesto da questo telefono —, da TomTom per
/// le altre, se c'è la chiave.
final FonteDisponibilita _disponibilita = DisponibilitaConPun(
  _pun,
  altra: Servizi.chiaveTomTom.isEmpty ? null : DisponibilitaTomTom(Servizi.chiaveTomTom),
);
final _pedaggiHere = Servizi.chiaveHere.isEmpty ? null : PedaggiHere(Servizi.chiaveHere);
final _traffico = Servizi.chiaveTomTom.isEmpty ? null : TrafficoTomTom(Servizi.chiaveTomTom);

/// Dove si cercano le mete: TomTom se c'è la chiave — i numeri civici e le
/// attività per categoria («farmacia», «benzinaio») — e Photon
/// (OpenStreetMap) insieme, non solo di riserva: i locali che conosce uno solo
/// dei due si trovano lo stesso (`LuoghiInsieme`). Chi scrive una categoria
/// («pub», «farmacia», «aziende») ha anche tutti quelli dei dintorni da
/// OpenStreetMap, in ordine di distanza (`LuoghiPerCategoria`). Con la
/// chiave di HERE si chiede anche HERE, che conosce le aziende dei registri
/// delle imprese («Verdi Servizi Napoli»).
FonteLuoghi luoghiPredefiniti({String chiave = Servizi.chiaveTomTom, String chiaveHere = Servizi.chiaveHere}) =>
    LuoghiInsieme(
      chiave.isEmpty ? const NessunLuogo() : ClienteTomTomLuoghi(chiave),
      ClientePhoton(),
      categorie: LuoghiPerCategoria(),
      altre: [if (chiaveHere.isNotEmpty) ClienteHereLuoghi(chiaveHere)],
    );

class GestoreViaggio extends ChangeNotifier {
  GestoreViaggio({
    required this.archivio,
    required this.auto,
    required this.posizione,
    this.costruisci = pianificatoreVero,
    this.consumo,
    this.ztl,
    this.primaDelViaggio,
    FonteLuoghi? luoghi,
    DateTime Function()? orologio,
  }) : luoghi = luoghi ?? luoghiPredefiniti(),
       _ora = orologio ?? DateTime.now;

  /// I permessi delle ZTL: la risposta alla domanda del percorso si ricorda
  /// lì. `null` nelle prove che non le guardano.
  final GestoreZtl? ztl;

  final Archivio archivio;
  final GestoreAuto auto;

  /// Chiamata appena si sa che si calcolerà un viaggio con le soste, prima
  /// di cercare la posizione e la strada: l'app ci fa partire le letture
  /// lunghe ([scaldaLoStatoDelleColonnine]). `null` nelle prove.
  final void Function()? primaDelViaggio;

  /// Dove si è adesso. `null` se il telefono non lo sa o non lo vuole dire.
  final Future<Punto?> Function() posizione;
  final CostruisciPianificatore costruisci;

  /// Il consumo imparato e la temperatura: le soste si calcolano su come
  /// consuma davvero la tua auto.
  final GestoreConsumo? consumo;
  final FonteLuoghi luoghi;
  final DateTime Function() _ora;

  StatoViaggio stato = const NessunViaggio();

  /// Il meteo previsto lungo la strada (per tutti), per il consumo: freddo,
  /// caldo e vento contro. `null`, o risposta `null`: si pianifica senza.
  Future<({double temperaturaC, double ventoControMs})?> Function(Punto da, Punto a)? stimaMeteo;

  /// Oltre questo si smette di aspettare e lo si dice.
  static const tempoMassimo = Duration(minutes: 2);

  /// Come si calcola il percorso: veloce o risparmio, cosa evitare.
  OpzioniPercorso opzioni = const OpzioniPercorso();

  /// Cambiate le opzioni si salvano e, se c'è un viaggio, si ricalcola.
  /// Con quanta batteria arrivare (in %), come nelle preferenze di ricarica;
  /// `null` finché non si è letto.
  double? minimoArrivo;

  /// Cambia la batteria all'arrivo (anche dall'auto): si salva e, se c'è una
  /// meta, si ricalcolano le soste.
  Future<void> cambiaMinimoArrivo(double percento) async {
    final p = await archivio.preferenze();
    await archivio.salvaPreferenze(p.copia(minimoArrivo: percento));
    minimoArrivo = percento;
    notifyListeners();
    if (destinazione case final d?) await pianifica(d);
  }

  Future<void> cambiaOpzioni(OpzioniPercorso o) async {
    final strade = !mapEquals(o.valhalla, opzioni.valhalla);
    opzioni = o;
    notifyListeners();
    await archivio.salvaOpzioniPercorso(o);
    if (strade && destinazione != null) await pianifica(destinazione!, conScelte: true);
  }

  /// Con cosa si è calcolato l'ultimo viaggio: temperatura, vento, correttivi.
  Condizioni? condizioni;

  /// Le colonnine dove l'utente ha deciso di fermarsi, per questo viaggio.
  final obbligate = <String>{};

  /// L'ultimo punto noto, per cercare i luoghi vicino a chi cerca.
  Punto? ultimaPosizione;

  Luogo? get destinazione => switch (stato) {
    NessunViaggio() => null,
    Calcolo(:final destinazione) || ViaggioPronto(:final destinazione) => destinazione,
    ErroreViaggio(:final destinazione) => destinazione,
  };

  /// Auto termica: un distributore dove passare prima della meta.
  Luogo? tappa;

  /// Le tappe del viaggio, prima della meta, in ordine.
  final tappe = <Luogo>[];

  /// Tutte quelle da cui passare: il distributore (se c'è), poi le tappe.
  List<Luogo> get _daPassare => [?tappa, ...tappe];

  /// I percorsi fra cui scegliere per questa meta, e quello scelto.
  List<PercorsoCalcolato> _scelte = const [];
  int _scelta = 0;

  /// Una meta nuova: le soste scelte per la vecchia non valgono più.
  Future<void> vaiA(Luogo destinazione) {
    obbligate.clear();
    tappa = null;
    tappe.clear();
    return pianifica(destinazione, conScelte: true);
  }

  /// Un viaggio pianificato che parte: le sue tappe, l'ultima è la meta. Le
  /// soste e il distributore di prima non valgono più.
  Future<void> vaiPerTappe(List<Luogo> tutte) {
    if (tutte.isEmpty) return Future.value();
    obbligate.clear();
    tappa = null;
    tappe
      ..clear()
      ..addAll(tutte.take(tutte.length - 1));
    return pianifica(tutte.last, conScelte: tappe.isEmpty);
  }

  /// Un viaggio lasciato a metà che si riprende (`ViaggioInCorso`): la meta
  /// con le sue tappe, il distributore e le soste scelte, da dove si è.
  Future<void> riprendi(
    Luogo destinazione, {
    List<Luogo> tappe = const [],
    Luogo? distributore,
    Iterable<String> obbligate = const [],
  }) {
    this.obbligate
      ..clear()
      ..addAll(obbligate);
    tappa = distributore;
    this.tappe
      ..clear()
      ..addAll(tappe);
    return pianifica(destinazione);
  }

  /// Quanto ci vuole da [da] (o da dove si è) passando per [per], senza
  /// toccare il viaggio aperto: per i viaggi pianificati. Con TomTom i tempi
  /// sono quelli del traffico di adesso. `null` se non si può calcolare.
  ///
  /// [conSoste]: con l'auto elettrica (e Premium, come le soste del viaggio
  /// aperto) anche il [piano] delle soste di ricarica su quella strada, con
  /// la batteria di adesso: per la casa, che lo preferisce al suo. `null`
  /// se non si può fare: la stima della strada resta buona lo stesso.
  Future<({Duration durata, double km, bool colTraffico, PianoViaggio? piano})?> stimaDellaStrada(
    Punto? da,
    List<Punto> per, {
    bool conSoste = false,
  }) async {
    if (per.isEmpty) return null;
    final partenza = da ?? await posizione() ?? ultimaPosizione;
    if (partenza == null) return null;
    final impostazioni = await archivio.impostazioni();
    if (impostazioni.mancante != null) return null;
    final preferenze = _preferenze ??= await archivio.preferenze();
    final pianificatore = costruisci(impostazioni, auto.veicolo, preferenze, opzioni);
    final tappe = per.sublist(0, per.length - 1);
    final p = await pianificatore.percorso(partenza: partenza, arrivo: per.last, tappe: tappe).timeout(tempoMassimo);
    PianoViaggio? piano;
    final batteria = auto.stato?.batteria;
    if (conSoste && auto.elettrica && GestorePremium.attivo.value && batteria != null) {
      try {
        final v = await pianificatore
            .pianifica(
              partenza: partenza,
              arrivo: per.last,
              tappe: tappe,
              scelto: p,
              batteria: batteria,
              condizioni: consumo?.condizioni(auto.stato, veicolo: auto.veicolo) ?? const Condizioni(),
            )
            .timeout(tempoMassimo);
        piano = v.piano;
      } catch (e) {
        debugPrint('soste del viaggio pianificato: $e');
      }
    }
    return (durata: p.durata, km: p.lunghezzaM / 1000, colTraffico: p.trafficoVero, piano: piano);
  }

  /// Il traffico di adesso sul percorso (per tutti, con la chiave TomTom);
  /// nelle prove se ne passa uno finto.
  Future<PercorsoCalcolato> Function(PercorsoCalcolato percorso)? trafficoFinto;

  Future<PercorsoCalcolato> Function(PercorsoCalcolato percorso)? get _trafficoAdesso =>
      trafficoFinto ?? _traffico?.applica;

  /// Chi rifà con TomTom la strada che resta, per il traffico in guida.
  /// `null`: quello vero, con la chiave delle impostazioni; nelle prove uno
  /// con le risposte finte.
  ClienteTomTom? tomtom;
  ClienteTomTom? _tomtomVero;

  Future<ClienteTomTom?> _clienteTomTom() async {
    if (tomtom case final t?) return t;
    final i = await archivio.impostazioni();
    if (!i.percorsiDaTomTom) return null;
    final vero = _tomtomVero;
    if (vero != null && vero.chiave == i.chiaveTomTom) return vero;
    return _tomtomVero = ClienteTomTom(i.chiaveTomTom);
  }

  /// Rilegge il traffico sul viaggio pronto (in guida, ogni tanto): stessa
  /// strada, tempi e code nuovi. `null` se non si può o non è cambiato
  /// niente.
  ///
  /// [percorsiM]: in guida, i metri già fatti. Coi percorsi di TomTom si
  /// rifà la strada da lì alla meta ([ClienteTomTom.trafficoDavanti]) e la
  /// si rimette sul percorso solo per la parte davanti
  /// ([conTrafficoDavanti]); senza, per loro non si fa niente.
  Future<ViaggioPronto?> aggiornaTraffico({double? percorsiM}) async {
    final s = stato;
    if (s is! ViaggioPronto) return null;
    // Il traffico a parte è per Valhalla, che non lo conosce. I tempi di
    // TomTom lo hanno già: rileggerlo lo sommava una seconda volta, e ogni
    // cinque minuti l'arrivo si spostava di tutto il ritardo. Per loro si
    // chiede a TomTom la strada che resta, e si sostituisce quella parte.
    if (TrafficoTomTom.haGiaIlTraffico(s.viaggio.percorso)) {
      return percorsiM == null ? null : _trafficoDavanti(s, percorsiM);
    }
    final t = _trafficoAdesso;
    if (t == null) return null;
    final PercorsoCalcolato p;
    try {
      p = await t(s.viaggio.percorso).timeout(const Duration(seconds: 25));
    } catch (_) {
      return null;
    }
    // Nel frattempo si è ricalcolato o annullato: il traffico vecchio non serve.
    if (!identical(stato, s)) return null;
    return _conTempiNuovi(s, p);
  }

  /// La strada che resta da [percorsiM], rifatta da TomTom col traffico di
  /// adesso, al posto della parte davanti del percorso di [s]. Se TomTom non
  /// risponde, o fa un'altra strada, o nel frattempo il viaggio è cambiato,
  /// `null` e non si tocca niente.
  Future<ViaggioPronto?> _trafficoDavanti(ViaggioPronto s, double percorsiM) async {
    final percorso = s.viaggio.percorso;
    final davanti = restoDelPercorso(percorso, percorsiM);
    if (davanti.length < 2) return null;
    final PercorsoCalcolato? rifatto;
    try {
      final c = await _clienteTomTom();
      if (c == null) return null;
      rifatto = await c.trafficoDavanti(davanti, opzioni: opzioni).timeout(const Duration(seconds: 25));
    } catch (e) {
      debugPrint('traffico davanti: $e');
      return null;
    }
    // Nel frattempo si è ricalcolato, annullato o rifatto un pezzo di
    // strada: il traffico di quella di prima non serve. Se invece è cambiata
    // solo la coda vista dall'auto (la strada è la stessa) vale lo stesso.
    final adesso = stato;
    if (rifatto == null || adesso is! ViaggioPronto || !identical(adesso.viaggio.percorso.punti, percorso.punti)) {
      return null;
    }
    final p = conTrafficoDavanti(adesso.viaggio.percorso, rifatto, percorsiM: percorsiM);
    if (p == null) {
      debugPrint('traffico davanti: TomTom fa un\'altra strada, resta il traffico di prima');
      return null;
    }
    return _conTempiNuovi(adesso, p);
  }

  /// [s] con il percorso [p]: la stessa strada coi tempi del traffico nuovo.
  ViaggioPronto _conTempiNuovi(ViaggioPronto s, PercorsoCalcolato p) {
    final nuovo = ViaggioPronto(
      s.destinazione,
      Viaggio(percorso: p, colonnine: s.viaggio.colonnine, piano: s.viaggio.piano),
      s.batteriaPartenza,
      calcolatoAlle: s.calcolatoAlle,
      termica: s.termica,
      senzaSoste: s.senzaSoste,
      scelte: s.scelte,
      scelta: s.scelta,
      tappe: s.tappe,
      // Stessa strada, tempi nuovi: la differenza va all'ora d'arrivo. Una
      // volta sola: il percorso nuovo ha i tempi nuovi al posto dei vecchi.
      scartoTraffico: s.scartoTraffico + (p.durata - s.viaggio.percorso.durata),
    );
    _imposta(nuovo);
    return nuovo;
  }

  /// Lo stesso viaggio con un pezzo di strada rifatto davanti (un senso
  /// unico che il percorso faceva contromano, `correggiContromano`): stesse
  /// soste, stessa meta, stesso arrivo. `null` se nel frattempo il percorso è
  /// cambiato ([vecchio] non è più quello del viaggio).
  ViaggioPronto? sostituisciPercorso(PercorsoCalcolato vecchio, PercorsoCalcolato nuovo) {
    final s = stato;
    if (s is! ViaggioPronto || !identical(s.viaggio.percorso, vecchio)) return null;
    final scelte = [for (final p in s.scelte) identical(p, vecchio) ? nuovo : p];
    _scelte = [for (final p in _scelte) identical(p, vecchio) ? nuovo : p];
    final pronto = ViaggioPronto(
      s.destinazione,
      Viaggio(percorso: nuovo, colonnine: s.viaggio.colonnine, piano: s.viaggio.piano),
      s.batteriaPartenza,
      calcolatoAlle: s.calcolatoAlle,
      termica: s.termica,
      senzaSoste: s.senzaSoste,
      scelte: scelte,
      scelta: s.scelta,
      tappe: s.tappe,
      scartoTraffico: s.scartoTraffico,
    );
    _imposta(pronto);
    return pronto;
  }

  /// Partiti, le strade proposte non servono più: i ricalcoli partono da
  /// dove si è.
  void dimenticaScelte() {
    _scelte = const [];
    _scelta = 0;
  }

  /// Un'altra delle strade proposte: si rifanno le soste su quella.
  Future<void> scegli(int i) async {
    final d = destinazione;
    if (d == null || i < 0 || i >= _scelte.length || i == _scelta) return;
    _scelta = i;
    obbligate.clear();
    await pianifica(d);
  }

  /// La risposta a «Hai il permesso per entrare?» di una ZTL sul percorso:
  /// si ricorda per quella ZTL. Col permesso si rifà il percorso, che ci
  /// passa; senza, il percorso è già quello giusto e la domanda sparisce.
  Future<void> rispondiZtl(ZonaLimitata zona, bool permesso) async {
    await ztl?.rispondi(zona, permesso);
    final d = destinazione;
    if (d == null) return;
    if (permesso) return pianifica(d, conScelte: _daPassare.isEmpty);
    final s = stato;
    if (s is! ViaggioPronto) return;
    PercorsoCalcolato senza(PercorsoCalcolato p) =>
        p.ztl?.daChiedere?.chiave == zona.chiave ? p.conZtl(p.ztl!.senzaDomanda()) : p;
    _scelte = [for (final p in _scelte) senza(p)];
    _imposta(
      ViaggioPronto(
        s.destinazione,
        Viaggio(percorso: senza(s.viaggio.percorso), colonnine: s.viaggio.colonnine, piano: s.viaggio.piano),
        s.batteriaPartenza,
        calcolatoAlle: s.calcolatoAlle,
        termica: s.termica,
        senzaSoste: s.senzaSoste,
        scelte: _scelte,
        scelta: s.scelta,
        tappe: s.tappe,
        scartoTraffico: s.scartoTraffico,
      ),
    );
  }

  /// Una tappa in più, prima della meta (in fondo, o in [posizione]).
  Future<void> aggiungiTappa(Luogo l, {int? posizione}) async {
    tappe.insert((posizione ?? tappe.length).clamp(0, tappe.length), l);
    _scelte = const [];
    final d = destinazione;
    if (d != null) await pianifica(d);
  }

  Future<void> togliTappa(int i) async {
    if (i < 0 || i >= tappe.length) return;
    tappe.removeAt(i);
    _scelte = const [];
    final d = destinazione;
    if (d != null) await pianifica(d, conScelte: tappe.isEmpty);
  }

  /// Cambia l'ordine: la tappa [da] va in [a].
  Future<void> spostaTappa(int da, int a) async {
    if (da < 0 || da >= tappe.length) return;
    final t = tappe.removeAt(da);
    tappe.insert(a.clamp(0, tappe.length), t);
    final d = destinazione;
    if (d != null) await pianifica(d);
  }

  /// La meta diventa una tappa e [nuova] la meta: «aggiungi una
  /// destinazione dopo».
  Future<void> proseguiVerso(Luogo nuova) async {
    final d = destinazione;
    if (d == null) return vaiA(nuova);
    tappe.add(d);
    _scelte = const [];
    await pianifica(nuova);
  }

  /// Le tappe raggiunte o già passate (entro [fattiM] del percorso) si
  /// tolgono: da qui si va verso la prossima.
  void tappeFatte(Punto qui, {double? fattiM}) {
    final p = stato is ViaggioPronto ? (stato as ViaggioPronto).viaggio.percorso : null;
    final linea = p == null ? null : Linea(p.punti);
    bool fatta(Luogo t) =>
        distanzaM(qui, t.posizione) < 60 ||
        (fattiM != null && linea != null && linea.proietta(t.posizione).lungoM <= fattiM);
    if (tappa case final t? when fatta(t)) tappa = null;
    while (tappe.isNotEmpty && fatta(tappe.first)) {
      tappe.removeAt(0);
    }
  }

  /// «Usa auto termica»: l'auto diventa termica (come in «La tua auto», e
  /// resta così) e il viaggio aperto si rifà subito, senza soste di ricarica.
  Future<void> passaATermica() async {
    await auto.impostaElettrica(false);
    obbligate.clear();
    final d = destinazione;
    if (d != null) await pianifica(d, conScelte: _daPassare.isEmpty);
  }

  /// «Fermati qui»: la colonnina diventa una sosta, e si ricalcola.
  Future<void> fermatiA(String idColonnina) async {
    final d = destinazione;
    if (d == null) return;
    obbligate.add(idColonnina);
    await pianifica(d);
  }

  Future<void> togliSosta(String idColonnina) async {
    final d = destinazione;
    if (d == null) return;
    obbligate.remove(idColonnina);
    await pianifica(d);
  }

  /// Dove ci si può fermare al posto di [sosta]: le colonnine lì attorno a
  /// cui si arriva, lei compresa. Vuoto se il viaggio ([di], o quello di
  /// adesso) non è pronto.
  List<AlternativaSosta> alternative(Sosta sosta, {ViaggioPronto? di}) {
    final s = di ?? stato;
    final piano = s is ViaggioPronto ? s.viaggio.piano : null;
    if (s is! ViaggioPronto || piano == null) return const [];
    return alternativeAllaSosta(
      piano: piano,
      sosta: sosta,
      colonnine: s.viaggio.colonnine,
      minimoSosta: (_preferenze ?? const PreferenzeRicarica()).minimoSosta,
    );
  }

  /// «Cambia sosta»: ci si ferma ad [a] e non più a [da], e si ricalcola.
  /// «Nel calcolo percorso mi deve far scegliere a me l'autogrill per la
  /// sosta.»
  Future<void> cambiaSosta(String da, String a) async {
    final d = destinazione;
    if (d == null || da == a) return;
    obbligate
      ..remove(da)
      ..add(a);
    await pianifica(d);
  }

  /// La strada proposta in guida, e presa: il viaggio si rifà su quella da
  /// dove si è, soste comprese. In guida ([inGuida]) il viaggio di prima
  /// resta finché non arriva il nuovo: vedi [pianifica].
  Future<void> seguiStrada(PercorsoCalcolato strada, {Punto? partenza, bool inGuida = false}) async {
    final d = destinazione;
    if (d == null) return;
    await pianifica(d, strada: strada, partenza: partenza, inGuida: inGuida);
  }

  /// Le strade fra cui scegliere da [partenza] alla meta di adesso, chieste
  /// in guida (il tasto «percorsi» dell'auto): le stesse di prima di partire
  /// — la più rapida, quella a risparmio, le altre — ma da dove si è. Il
  /// viaggio resta com'è: non si tocca lo stato, né le strade proposte alla
  /// partenza.
  ///
  /// Vuota se non ce ne sono almeno due, o con le tappe in mezzo (le strade
  /// proposte vanno da qui alla meta, e le tappe le salterebbero). `null` se
  /// non si sono potute chiedere: il server non risponde, mancano le
  /// impostazioni.
  Future<List<PercorsoCalcolato>?> stradeDaQui(Punto partenza) async {
    final d = destinazione;
    if (d == null || stato is! ViaggioPronto) return null;
    if (_daPassare.isNotEmpty) return const [];
    try {
      final impostazioni = await archivio.impostazioni();
      if (impostazioni.mancante != null) return null;
      final preferenze = _preferenze ??= await archivio.preferenze();
      final pianificatore = costruisci(impostazioni, auto.veicolo, preferenze, opzioni);
      if (pianificatore.alternative == null) return const [];
      final strade = await pianificatore.scelte(partenza: partenza, arrivo: d.posizione).timeout(tempoStradeDaQui);
      return strade.length < 2 ? const [] : strade;
    } catch (e) {
      debugPrint('strade da qui: $e');
      return null;
    }
  }

  /// Quanto si aspettano le strade chieste in guida: sull'auto intanto c'è
  /// «carico», e oltre questo si dice che non sono arrivate.
  static const tempoStradeDaQui = Duration(seconds: 30);

  /// [conScelte]: si cercano anche le strade alternative (una meta nuova,
  /// opzioni cambiate); in guida no, si ricalcola e basta. [strada]: il
  /// percorso c'è già (una strada a risparmio presa in guida). [partenza]:
  /// dove si è, se lo si sa già (in guida): niente posizione nuova da
  /// chiedere al GPS, che può metterci fino a dieci secondi.
  ///
  /// [inGuida]: si calcola senza togliere il viaggio di adesso, come
  /// [ricalcolaDa]. Con lo stato «Calcolo» in mezzo, in guida («Prendila»,
  /// «passa da», una tappa chiesta a voce) sparivano la linea e la scheda, e
  /// sull'auto restava «Calcolo il percorso…». Il viaggio nuovo si mette
  /// solo alla fine; se il calcolo non riesce resta quello di prima, senza
  /// errori sullo schermo.
  Future<void> pianifica(
    Luogo destinazione, {
    bool conScelte = false,
    PercorsoCalcolato? strada,
    Punto? partenza,
    bool inGuida = false,
  }) async {
    final prima = stato;
    final tieni = inGuida && prima is ViaggioPronto;
    final impostazioni = await archivio.impostazioni();
    if (impostazioni.mancante case final m?) {
      if (!tieni) _imposta(ErroreViaggio(m, destinazione: destinazione));
      return;
    }
    if (conScelte) {
      _scelte = const [];
      _scelta = 0;
    }
    if (!auto.elettrica) {
      return _percorsoSolo(
        destinazione,
        impostazioni,
        conScelte: conScelte,
        strada: strada,
        partenza: partenza,
        tieni: tieni ? prima : null,
      );
    }
    // Le soste di ricarica sono Premium: senza, l'elettrica ha il percorso
    // come la termica (e la scheda dice che le soste sono con Premium).
    if (!GestorePremium.attivo.value) {
      return _percorsoSolo(
        destinazione,
        impostazioni,
        conScelte: conScelte,
        senzaSoste: true,
        strada: strada,
        partenza: partenza,
        tieni: tieni ? prima : null,
      );
    }
    final batteria = auto.stato?.batteria;
    if (batteria == null) {
      if (tieni) return;
      // «Nel caso non trova vettura elettrica devi mostrare avviso»: senza
      // un'auto elettrica configurata chiedere la batteria era un vicolo
      // cieco. Si propone la termica; con l'elettrica, di scriverla.
      final perche = auto.elettricaConfigurata ? SenzaBatteria.batteriaIgnota : SenzaBatteria.nessunaElettrica;
      return _imposta(ErroreViaggio(perche.messaggio, destinazione: destinazione, senzaBatteria: perche));
    }
    primaDelViaggio?.call();
    final da = partenza ?? await posizione();
    if (da == null) {
      if (tieni) return;
      return _imposta(ErroreViaggio('Non so dove sei: attiva la posizione per GdANav.', destinazione: destinazione));
    }
    ultimaPosizione = da;
    final preferenze = _preferenze = await archivio.preferenze();
    minimoArrivo = preferenze.minimoArrivo;
    opzioni = await archivio.opzioniPercorso();
    final calcolo = Calcolo(destinazione);
    // In guida il viaggio di prima resta, e il nuovo vale solo se nel
    // frattempo nessuno l'ha cambiato.
    final segno = tieni ? prima : calcolo;
    if (!tieni) _imposta(calcolo);
    try {
      var condizioni = consumo?.condizioni(auto.stato, veicolo: auto.veicolo) ?? const Condizioni();
      if (await stimaMeteo?.call(da, destinazione.posizione) case final m?) {
        // La temperatura dell'auto, se la dice, vale più di quella del meteo
        // (che è della zona, e di un'ora): dal meteo il vento, e la
        // temperatura quando l'auto non la manda. Il clima e la batteria
        // dell'auto restano (`Condizioni.conAuto`).
        condizioni = Condizioni.daMeteo(
          temperaturaC: m.temperaturaC,
          ventoControMs: m.ventoControMs,
          fattoreConsumo: condizioni.fattoreConsumo,
          fattoriStrada: condizioni.fattoriStrada,
        ).conAuto(auto.stato);
      }
      this.condizioni = condizioni;
      final pianificatore = costruisci(impostazioni, auto.veicolo, preferenze, opzioni);
      final scelto = strada ?? await _scegli(pianificatore, da, destinazione, conScelte);
      final viaggio = await pianificatore
          .pianifica(
            partenza: da,
            arrivo: destinazione.posizione,
            tappe: [for (final t in _daPassare) t.posizione],
            scelto: scelto,
            batteria: batteria,
            condizioni: condizioni,
            obbligate: Set.of(obbligate),
            avanzamento: (f) {
              if (!identical(stato, calcolo)) return;
              calcolo.fase = f;
              notifyListeners();
            },
          )
          .timeout(tempoMassimo);
      // Nel frattempo l'utente può aver annullato o scelto un'altra meta.
      if (identical(stato, segno)) {
        _imposta(
          ViaggioPronto(
            destinazione,
            viaggio,
            batteria,
            calcolatoAlle: _ora(),
            scelte: _scelte,
            scelta: _scelta,
            tappe: List.of(tappe),
          ),
        );
      }
    } on TimeoutException {
      if (identical(stato, calcolo)) {
        _imposta(
          ErroreViaggio(switch (calcolo.fase) {
            FaseViaggio.colonnine => 'I server delle colonnine non rispondono. Riprova tra poco.',
            _ => 'Il calcolo ci mette troppo: i server sono lenti. Riprova tra poco.',
          }, destinazione: destinazione),
        );
      }
    } on ErrorePercorso catch (e) {
      if (identical(stato, calcolo)) _imposta(ErroreViaggio(_spiega(e), destinazione: destinazione));
    } catch (e) {
      if (identical(stato, calcolo)) {
        final messaggio = '$e'.contains('colonnine')
            ? 'Per questo viaggio servono soste, ma le colonnine non sono arrivate. Riprova tra poco.'
            : 'Il viaggio non si è potuto calcolare: $e';
        _imposta(ErroreViaggio(messaggio, destinazione: destinazione));
      }
    }
  }

  /* ─── Il ricalcolo in guida, fuori strada ──────────────────────────────────
   *
   * Uscire di strada e aspettare era la parte lenta: il ricalcolo era il
   * calcolo di un viaggio nuovo da capo. Rileggeva le impostazioni, chiedeva
   * al GPS una posizione nuova (fino a dieci secondi) quando la guida l'aveva
   * appena avuta, chiedeva il meteo e, per l'elettrica, tutte le colonnine
   * lungo la strada e il loro stato. E nel frattempo toglieva il viaggio:
   * sulla mappa niente linea, sullo schermo «Calcolo il percorso…».
   *
   * Fuori strada di qualche centinaio di metri la meta è la stessa, le soste
   * pure, e le colonnine del corridoio anche. Così qui si rifà solo il
   * percorso, dalla posizione che si ha (con la direzione in cui si va, vedi
   * PuntoInMoto), con le soste che restano come obbligate e le colonnine già
   * note; il meteo resta quello di prima. Il viaggio vecchio resta sullo
   * schermo finché non arriva il nuovo, e se il nuovo non arriva resta lui:
   * la prossima posizione fuori strada riprova.
   */

  /// Le preferenze dell'ultimo calcolo: il ricalcolo in guida non le rilegge.
  PreferenzeRicarica? _preferenze;

  /// Il percorso nuovo da [partenza] alla stessa meta, in fretta: vedi sopra.
  /// [fattiM]: quanto del viaggio di adesso è già fatto (le soste prima non
  /// valgono più). [batteria]: quella di adesso, se la si sa meglio
  /// dell'auto. `true` se il viaggio nuovo è arrivato.
  ///
  /// [rifaiLeSoste]: il consumo vero si è allontanato dal piano, e le soste
  /// si scelgono di nuovo (fra le colonnine già note) invece di restare
  /// obbligate. Anche questo senza togliere il viaggio dallo schermo: col
  /// calcolo intero, in autostrada, la linea spariva e in auto restava
  /// «Calcolo il percorso per…» senza nessuna uscita in vista.
  Future<bool> ricalcolaDa(Punto partenza, {double fattiM = 0, double? batteria, bool rifaiLeSoste = false}) async {
    final d = destinazione, prima = stato;
    if (d == null || prima is! ViaggioPronto) return false;
    final impostazioni = await archivio.impostazioni();
    if (impostazioni.mancante != null) return false;
    final preferenze = _preferenze ??= await archivio.preferenze();
    final pianificatore = costruisci(impostazioni, auto.veicolo, preferenze, opzioni);
    final tappe = [for (final t in _daPassare) t.posizione];
    // La temperatura e il clima di adesso, non quelli della partenza: in un
    // viaggio lungo fuori cambia, e il riscaldatore con lei. Il vento resta
    // quello del meteo.
    final adesso = (condizioni ?? const Condizioni()).conAuto(auto.stato);
    final ViaggioPronto nuovo;
    try {
      if (prima.soloPercorso || prima.viaggio.piano == null) {
        final percorso = await pianificatore
            .percorso(partenza: partenza, arrivo: d.posizione, tappe: tappe)
            .timeout(tempoMassimo);
        nuovo = ViaggioPronto(
          d,
          Viaggio(percorso: percorso, colonnine: const [], piano: null),
          prima.senzaSoste ? auto.stato?.batteria ?? prima.batteriaPartenza : prima.batteriaPartenza,
          calcolatoAlle: _ora(),
          termica: prima.termica,
          senzaSoste: prima.senzaSoste,
          tappe: List.of(this.tappe),
        );
      } else {
        final carica = batteria ?? auto.stato?.batteria ?? prima.batteriaPartenza;
        // Le soste ancora davanti restano: il percorso nuovo ci deve passare.
        final soste = {
          if (!rifaiLeSoste)
            for (final s in prima.viaggio.piano!.soste)
              if (s.colonnina.distanzaM > fattiM) s.colonnina.id,
        };
        final note = [for (final c in prima.viaggio.colonnine) ?c.dettaglio];
        // Senza i dettagli delle colonnine (un viaggio vecchio) le soste non si
        // rifanno da lì: si richiedono, come in un calcolo intero.
        final viaggio = await pianificatore
            .pianifica(
              partenza: partenza,
              arrivo: d.posizione,
              tappe: tappe,
              batteria: carica,
              condizioni: adesso,
              obbligate: {...obbligate, ...soste},
              colonnineNote: note.isEmpty && soste.isNotEmpty ? null : note,
            )
            .timeout(tempoMassimo);
        nuovo = ViaggioPronto(d, viaggio, carica, calcolatoAlle: _ora(), tappe: List.of(this.tappe));
      }
    } catch (e) {
      debugPrint('ricalcolo in guida: $e');
      return false;
    }
    // Nel frattempo si è annullato, o scelta un'altra meta: non vale più.
    if (!identical(stato, prima)) return false;
    ultimaPosizione = partenza;
    condizioni = adesso;
    _imposta(nuovo);
    return true;
  }

  /// Auto termica: il percorso e basta, come un navigatore normale. Anche
  /// per l'elettrica senza Premium ([senzaSoste]).
  Future<void> _percorsoSolo(
    Luogo destinazione,
    Impostazioni impostazioni, {
    bool conScelte = false,
    bool senzaSoste = false,
    PercorsoCalcolato? strada,
    Punto? partenza,
    StatoViaggio? tieni,
  }) async {
    partenza ??= await posizione();
    if (partenza == null) {
      if (tieni != null) return;
      return _imposta(ErroreViaggio('Non so dove sei: attiva la posizione per GdANav.', destinazione: destinazione));
    }
    ultimaPosizione = partenza;
    opzioni = await archivio.opzioniPercorso();
    final calcolo = Calcolo(destinazione);
    // [tieni]: il viaggio in guida, che resta sullo schermo (vedi pianifica).
    final segno = tieni ?? calcolo;
    if (tieni == null) _imposta(calcolo);
    condizioni = null;
    try {
      final pianificatore = costruisci(impostazioni, auto.veicolo, _preferenze = await archivio.preferenze(), opzioni);
      final scelto = strada ?? await _scegli(pianificatore, partenza, destinazione, conScelte);
      final percorso = await pianificatore
          .percorso(
            partenza: partenza,
            arrivo: destinazione.posizione,
            tappe: [for (final t in _daPassare) t.posizione],
            scelto: scelto,
          )
          .timeout(tempoMassimo);
      if (identical(stato, segno)) {
        _imposta(
          ViaggioPronto(
            destinazione,
            Viaggio(percorso: percorso, colonnine: const [], piano: null),
            senzaSoste ? auto.stato?.batteria ?? 0 : 0,
            calcolatoAlle: _ora(),
            termica: !senzaSoste,
            senzaSoste: senzaSoste,
            scelte: _scelte,
            scelta: _scelta,
            tappe: List.of(tappe),
          ),
        );
      }
    } on TimeoutException {
      if (identical(stato, calcolo)) {
        _imposta(
          ErroreViaggio(
            'Il calcolo ci mette troppo: i server sono lenti. Riprova tra poco.',
            destinazione: destinazione,
          ),
        );
      }
    } on ErrorePercorso catch (e) {
      if (identical(stato, calcolo)) _imposta(ErroreViaggio(_spiega(e), destinazione: destinazione));
    } catch (e) {
      if (identical(stato, calcolo)) {
        _imposta(ErroreViaggio('Il viaggio non si è potuto calcolare: $e', destinazione: destinazione));
      }
    }
  }

  /// Il percorso da usare fra quelli proposti: senza tappe, con
  /// [conScelte] si chiedono le alternative (col traffico, la più veloce
  /// prima); poi si usa quella scelta. `null`: si calcola il percorso
  /// normale.
  Future<PercorsoCalcolato?> _scegli(
    PianificatoreViaggio pianificatore,
    Punto partenza,
    Luogo destinazione,
    bool conScelte,
  ) async {
    if (_daPassare.isNotEmpty) {
      _scelte = const [];
      return null;
    }
    if (conScelte && pianificatore.alternative != null) {
      try {
        _scelte = await pianificatore
            .scelte(partenza: partenza, arrivo: destinazione.posizione)
            .timeout(const Duration(seconds: 60));
      } catch (_) {
        _scelte = const [];
      }
      _scelta = 0;
    }
    if (_scelte.length < 2) {
      _scelte = const [];
      return null;
    }
    return _scelte[_scelta.clamp(0, _scelte.length - 1)];
  }

  void annulla() {
    obbligate.clear();
    tappa = null;
    tappe.clear();
    _scelte = const [];
    _imposta(const NessunViaggio());
  }

  static String _spiega(ErrorePercorso e) => switch (e.stato) {
    401 || 403 => 'Il server dei percorsi non ci fa entrare in questo momento. Riprova tra poco.',
    429 => 'Il server dei percorsi è molto carico. Riprova tra un minuto.',
    400 when _senzaStrada(e.messaggio) => 'Non esiste una strada fra qui e la destinazione.',
    _ => 'Il server dei percorsi ha risposto: ${e.messaggio}',
  };

  /// «Non c'è strada»: Valhalla lo dice «No path», TomTom «NO_ROUTE_FOUND».
  static bool _senzaStrada(String m) =>
      m.contains('No path') || m.toUpperCase().contains('NO_ROUTE') || m.contains('ROUTE_NOT_FOUND');

  void _imposta(StatoViaggio s) {
    stato = s;
    notifyListeners();
  }
}

/// Le colonnine intorno a [qui] adatte all'auto, lente comprese, dalla più
/// vicina; con Premium anche libere e occupate adesso. Per «Colonnine vicine»
/// sull'auto e sul telefono: senza Premium l'elenco c'è lo stesso, con lo
/// stato che dice la fonte (spesso nessuno) invece di quello in tempo reale.
///
/// [operatoriEsclusi] è la scelta fatta nelle preferenze di ricarica: quello
/// che non si vuole vedere non si vede nemmeno qui. Senza, si vede tutto.
Future<List<Colonnina>> colonnineVicine(
  Punto qui,
  ProfiloVeicolo veicolo, {
  double km = 15,
  int quante = 8,
  int conStato = 10,
  Set<String> operatoriEsclusi = const {},
}) async {
  final fonte = ColonnineLocali(archivioColonnine(), riserva: ClienteColonnineRelay(Uri.parse(Servizi.segnalazioni)));
  final adatte = [
    for (final c in await fonte.lungo([qui], distanzaKm: km))
      if (c.potenzaNominalePer(veicolo.connettori) > 0 &&
          !operatoreEscluso(c, operatoriEsclusi) &&
          distanzaM(qui, c.posizione) <= km * 1000)
        c,
  ]..sort((a, b) => distanzaM(qui, a.posizione).compareTo(distanzaM(qui, b.posizione)));
  final prime = adatte.take(quante).toList();
  final d = GestorePremium.attivo.value ? _disponibilita : null;
  if (d == null) return prime;
  // Lo stato solo per le più vicine (TomTom le serve una alla volta e ne
  // regala poche al giorno); le altre quando si toccano.
  return Future.wait([
    for (final (i, c) in prime.indexed)
      i < conStato ? d.aggiorna(c).timeout(const Duration(seconds: 30)).catchError((Object _) => c) : Future.value(c),
  ]);
}

/// Le colonnine vicine senza gli operatori che in «Ricarica» non si vogliono
/// vedere. La potenza minima no: vale per le soste del viaggio, e intorno a
/// te si vedono tutte, anche le lente.
///
/// È la porta da cui passano l'elenco del telefono e quello dell'auto, così
/// la scelta vale in tutt'e due senza che nessuno se la debba ricordare.
Future<List<Colonnina>> colonnineVicineComeSiVuole(
  Punto qui,
  ProfiloVeicolo veicolo,
  Archivio archivio, {
  double km = 15,
  int quante = 8,
}) async {
  final p = await archivio.preferenze();
  return colonnineVicine(qui, veicolo, km: km, quante: quante, operatoriEsclusi: p.operatoriEsclusi);
}

/// Tutte le colonnine dell'archivio adatte a [veicolo], per la mappa di
/// tutta Italia: anche le lente, senza gli operatori che in «Ricarica» non si
/// vogliono vedere. La potenza minima vale per le soste, non qui.
Future<List<Colonnina>> colonnineDellArchivioComeSiVuole(
  ProfiloVeicolo veicolo,
  Archivio archivio, {
  Future<ArchivioColonnine>? da,
}) async {
  final p = await archivio.preferenze();
  final a = await (da ?? archivioColonnine());
  return [
    for (final c in a.tutte)
      if (c.potenzaNominalePer(veicolo.connettori) > 0 && !operatoreEscluso(c, p.operatoriEsclusi)) c,
  ];
}

/// Lo stato di adesso di una colonnina (con Premium); senza, com'era.
Future<Colonnina> statoColonninaAdesso(Colonnina c) async {
  final d = GestorePremium.attivo.value ? _disponibilita : null;
  if (d == null) return c;
  return d.aggiorna(c).timeout(const Duration(seconds: 10));
}
