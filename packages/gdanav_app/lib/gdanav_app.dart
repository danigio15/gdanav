import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gdanav_core/gdanav_core.dart' show ClienteValhalla, Luogo, Punto;

import 'auto/ponte_auto.dart';
import 'schermate/aggiorna_gdanav.dart';
import 'schermate/schermata_principale.dart';
import 'stato/archivio.dart';
import 'stato/dimostrazione.dart';
import 'stato/scelte_avvisi.dart';
import 'stato/gestore_aggiornamento.dart';
import 'stato/gestore_auto.dart';
import 'stato/foto_auto.dart';
import 'stato/gestore_consumo.dart';
import 'stato/gestore_premium.dart';
import 'stato/gestore_guida.dart';
import 'stato/gestore_risparmio.dart';
import 'stato/gestore_luoghi.dart';
import 'stato/gestore_meteo.dart';
import 'componenti/mini_lettore.dart';
import 'componenti/musica_di_casa.dart';
import 'componenti/riquadro_manovra.dart' show dimensioneIndicazioni;
import 'stato/gestore_casa_in_guida.dart';
import 'stato/gestore_persone.dart';
import 'stato/gestore_posizione.dart';
import 'stato/gestore_segnalazioni.dart';
import 'stato/gestore_vicini.dart';
import 'stato/licenza.dart';
import 'stato/gestore_viaggio.dart';
import 'stato/gestore_edifici.dart';
import 'stato/sensori_di_marcia.dart';
import 'stato/gestore_ztl.dart';
import 'stato/strade_osm.dart';
import 'stato/viaggi_pianificati.dart';
import 'stato/prova_di_guida.dart';
import 'stato/posizione.dart';
import 'stato/voce.dart';
import 'sorgenti/sorgente_gdahome.dart';
import 'tema.dart';

// Quello che serve a chi ospita GdANav per dargli l'auto: la fonte GdAHome e
// la lettura che le si manda.
export 'package:gdanav_core/gdanav_core.dart' show Punto, StatoAuto, TipoSorgente;

export 'risorse.dart' show logoGdanav;
export 'schermate/schermata_principale.dart' show VoceOspite;
export 'sorgenti/sorgente_gdahome.dart';
export 'componenti/avviso_di_casa.dart';
export 'componenti/mini_lettore.dart';
export 'componenti/musica_di_casa.dart';
export 'schermate/notifiche_nel_navigatore.dart';
export 'stato/gestore_casa_in_guida.dart' show GestoreCasaInGuida;
export 'stato/gestore_persone.dart' show GestorePersone, PersonaSullaMappa;

/// Accende tutto quello che GdANav tiene in piedi — l'auto, il viaggio, la
/// guida, la posizione, le segnalazioni — e torna l'app pronta da disegnare.
///
/// La chiama `main` nell'app GdANav, e la chiama GdAHome la prima volta che si
/// apre la sezione del navigatore: lì il portachiavi è un altro ([portachiavi],
/// per non mescolare le chiavi della casa con quelle di GdANav) e Android Auto
/// lo decide lei ([conLAuto]). Lì c'è anche [GdAHome]: l'auto della
/// sezione Auto della sua plancia, coi dati in tempo reale dalla casa, senza
/// abbinamento.
///
/// Premium (Home Assistant e la batteria letta dall'auto, il percorso con le
/// soste e le colonnine in tempo reale, Android Auto e CarPlay; il resto è per
/// tutti):
/// - **GdANav da sola**: l'abbonamento di GdANav dal Play Store o dall'App
///   Store, oppure un codice regalo riscattato per questo telefono (le
///   licenze di `docs/LICENZE.md` di GdAHome);
/// - **dentro un'altra app** ([premiumOspite], gdahome): lo decide lei. Se lì
///   è stato comprato il suo Premium è tutto sbloccato; se no, GdANav dice di
///   comprarlo lì, senza il negozio di GdANav;
/// - [senzaPremium]: tutto sbloccato e niente voce «Premium» (per chi non ha
///   ancora i pagamenti).
///
/// [guidaInAutoSenzaPremium]: l'app ospite lascia guidare in auto anche senza
/// Premium. GdAHome lo fa finché non c'è una casa abbinata: il navigatore in
/// macchina parte base, e da quando c'è una casa segue il suo abbonamento.
/// Gli extra di Premium restano di Premium.
///
/// [persone]: quelli di casa sulla mappa, li mette l'app ospite (GdAHome).
///
/// [notificheDiCasa]: le notifiche della casa, già aperte, come le mostra il
/// telefono (GdAHome): in guida diventano gli avvisi di casa sopra la mappa,
/// sul telefono e sullo schermo dell'auto ([GestoreCasaInGuida]).
/// [tastoDiCasa] riceve il tasto premuto su un avviso (la notifica e l'id del
/// tasto): lo esegue l'app ospite, con le sue regole.
///
/// [lettore]: chi comanda la musica in guida; di serie il lettore del
/// telefono ([LettoreDelTelefono]), dove c'è.
///
/// Le versioni troppo vecchie ([GestoreAggiornamento]) si fermano solo in
/// GdANav da sola: dentro un'altra app ([premiumOspite], [GdAHome] o
/// [senzaPremium]) ci pensa lei.
Future<GdanavApp> preparaGdanav({
  FlutterSecureStorage? portachiavi,
  bool conLAuto = true,
  SorgenteGdahome? gdahome,
  ValueListenable<bool>? premiumOspite,
  bool senzaPremium = false,
  ValueListenable<bool>? guidaInAutoSenzaPremium,
  GestorePersone? persone,
  Stream<Map<String, Object?>>? notificheDiCasa,
  void Function(Map<String, Object?> notifica, String tasto)? tastoDiCasa,
  LettoreMusicale? lettore,
}) async {
  final archivio = Archivio(portachiavi);
  // Solo nelle build per le foto della CI (GDANAV_DIMOSTRAZIONE): un viaggio
  // finto con le code. Nelle altre è `null` e non cambia niente.
  final dimostrazione = Dimostrazione.daCompilazione;
  final aggiornamento = GestoreAggiornamento.per(
    archivio: archivio,
    premiumOspite: premiumOspite,
    gdahome: gdahome,
    senzaPremium: senzaPremium,
  );
  // L'ultima versione minima salvata vale subito; il relay conferma dopo.
  await aggiornamento?.avvia();
  // Premium: si sa subito se è sbloccato; il negozio del telefono (Play Store
  // o App Store) e il quadro delle licenze confermano dopo.
  final premium = senzaPremium
      ? GestorePremium(archivio: archivio, tuttoSbloccato: true)
      : premiumOspite != null
      ? GestorePremium(archivio: archivio, ospite: premiumOspite)
      : GestorePremium(archivio: archivio, negozio: negozioDelTelefono(), licenze: ClienteLicenze());
  await premium.carica();
  // Tornando davanti si richiede la licenza: tolta, chiude subito.
  AppLifecycleListener(onResume: premium.alRitorno);
  final auto = GestoreAuto(archivio: archivio, gdahome: gdahome)..premium = premium.sbloccato;
  await auto.avvia();
  autoSegueIlPremium(auto, premium);
  // Il consumo imparato del modello scelto; cambiando auto si cambia storia.
  final consumo = GestoreConsumo(archivio);
  await consumo.carica(auto.veicolo.id);
  auto.addListener(() => consumo.carica(auto.veicolo.id));
  // Le ZTL: i permessi servono a ogni percorso; le zone si leggono quando
  // servono (un percorso, la mappa), non adesso.
  final ztl = GestoreZtl(archivio);
  await ztl.carica();
  GestoreZtl.attuale = ztl;
  // Gli edifici veri della scena 3D, da Overture: il pacchetto della zona si
  // scarica quando serve, su una rete che non si paga a consumo.
  GestoreEdifici.attuale ??= GestoreEdifici();
  // Il GPS già acceso per la mappa (creato più sotto): se ha appena parlato,
  // il percorso parte da lì senza chiedere un'altra lettura.
  GestorePosizione? gpsAcceso;
  final viaggio = GestoreViaggio(
    archivio: archivio,
    auto: auto,
    posizione: dimostrazione?.posizione ?? () async => gpsAcceso?.quiSeFresca() ?? await posizioneAttuale(),
    primaDelViaggio: dimostrazione == null ? scaldaLoStatoDelleColonnine : null,
    costruisci: dimostrazione?.pianificatore ?? pianificatoreVero,
    consumo: consumo,
    ztl: ztl,
  );
  viaggio.opzioni = await archivio.opzioniPercorso();
  // Premium comprato o scaduto con un viaggio aperto: si ricalcola, con le
  // soste o senza.
  var eraPremium = premium.sbloccato;
  premium.addListener(() {
    if (premium.sbloccato == eraPremium) return;
    eraPremium = premium.sbloccato;
    if (viaggio.stato is ViaggioPronto && viaggio.destinazione != null) {
      unawaited(viaggio.pianifica(viaggio.destinazione!));
    }
  });
  // Le strade a risparmio: in guida la strada si confronta con le altre, col
  // modello di consumo dell'auto (TomTom).
  final risparmio = GestoreRisparmio(archivio: archivio, auto: auto, cerca: cercaConTomTom(archivio), ztl: ztl);
  await risparmio.carica();
  GestoreRisparmio.attuale = risparmio;
  // La prova di guida di Android Auto: posizioni finte al posto del GPS.
  final prova = ProvaDiGuida(acceleratore: dimostrazione == null ? 1 : Dimostrazione.acceleratore);
  // Volume e velocità della voce, scelti l'ultima volta (dal menu dell'auto).
  regolazioniVoce.value = await archivio.regolazioniDellaVoce();
  // E la voce scelta («Voce di guida» nel menu).
  voceScelta.value = await archivio.voceDiGuida();
  // E quanto è grande il riquadro della manovra in guida.
  dimensioneIndicazioni.value = await archivio.dimensioneIndicazioni();
  final guida = GestoreGuida(
    viaggio: viaggio,
    auto: auto,
    // Nella dimostrazione solo le posizioni finte: il GPS vero, senza
    // permesso, non deve fermare quelle.
    posizioni: prova.posizioni(dimostrazione == null ? posizioniGuida : Stream<Punto>.empty),
    voce: VoceTelefono(),
    consumo: consumo,
    risparmio: risparmio,
    archivio: archivio,
    audioIniziale: await archivio.modoAudio(),
    avvisi: ScelteAvvisi(await archivio.scelteAvvisi(), (s) => unawaited(archivio.salvaScelteAvvisi(s))),
    // Mai contromano: le strade vere (OpenStreetMap) dei prossimi chilometri.
    strade: StradeOsm(TessereOpenFreeMap().call).attorno,
    // Le frenate quando succedono: l'accelerometro del telefono. Non nella
    // dimostrazione, dove le posizioni sono finte e il telefono è fermo.
    sensori: dimostrazione != null
        ? null
        : SensoriDiMarcia.attuale = SensoriDiMarcia(
            velocitaAuto: () {
              final kmh = auto.velocitaAuto(), alle = auto.velocitaLettaAlle;
              return kmh == null || alle == null ? null : (ms: kmh / 3.6, alle: alle);
            },
            taraturaSalvata: await archivio.taraturaAccelerometro(),
            salvaTaratura: (json) => unawaited(archivio.salvaTaraturaAccelerometro(json)),
          ),
  );
  // La velocità dell'auto entra anche qui: serve a sapere se si è fermi, e da
  // fermi il segnaposto non deve girare dietro al ballonzolamento del GPS.
  final posizione = gpsAcceso = GestorePosizione(
    archivio: archivio,
    letture: prova.letture(dimostrazione == null ? lettureGps : Stream<Lettura>.empty),
    velocitaDellAuto: auto.velocitaAuto,
    // Il limite anche senza navigazione: dallo stesso server dei percorsi.
    chiediLimite: (tracciato) async {
      final i = await archivio.impostazioni();
      final v = ClienteValhalla(
        Uri.parse(i.valhalla.endsWith('/') ? i.valhalla : '${i.valhalla}/'),
        chiave: i.chiaveValhalla.isEmpty ? null : i.chiaveValhalla,
      );
      try {
        return await v.limiteQui(tracciato);
      } finally {
        v.chiudi();
      }
    },
    limiteSenzaGuida: () => !guida.attiva,
  );
  await posizione.carica();
  // Gli avvisi di casa e la musica in guida.
  final ilLettore = lettore ?? (kIsWeb ? null : LettoreDelTelefono());
  final casaInGuida = GestoreCasaInGuida(
    archivio: archivio,
    notifiche: notificheDiCasa,
    onAzione: tastoDiCasa,
    lettore: ilLettore,
    inGuida: () => guida.attiva,
    guida: guida,
    voce: guida.annuncia,
    // Dentro GdAHome: le radio e le playlist della casa, da suonare in auto.
    musicaDiCasa: gdahome == null
        ? null
        : GestoreMusicaDiCasa(
            chiedi: () => gdahome.chiedi,
            lettore: ilLettore is SuonaDallaCasa ? ilLettore as SuonaDallaCasa : null,
            archivio: archivio,
            // Su Android le app della musica sul telefono (Spotify c'è?);
            // sull'iPhone non si sa e non serve: Spotify si apre e basta.
            installate: switch (ilLettore) {
              final AvvioDellaMusica a when defaultTargetPlatform == TargetPlatform.android => () async => {
                for (final x in (await a.elencoApp()).app) x.pacchetto,
              },
              _ => null,
            },
          ),
  );
  await casaInGuida.carica();
  final segnalazioni = GestoreSegnalazioni(posizione: posizione, autovelox: archivioAutovelox());
  // Il meteo lungo la strada (per tutti): nel consumo e sullo schermo.
  final meteo = GestoreMeteo(viaggio: viaggio, posizione: posizione);
  viaggio.stimaMeteo = meteo.stima;
  // Distributori o colonnine intorno, sulla mappa del telefono e dell'auto.
  final vicini = GestoreVicini(auto: auto, posizione: posizione);
  final luoghi = GestoreLuoghi(archivio);
  await luoghi.carica();
  // I viaggi pianificati: dentro GdAHome nella casa, da sola nel telefono.
  final pianificati = GestoreViaggiPianificati(
    fonteDeiViaggi(archivio, gdahome),
    // Per la casa, con l'elettrica, anche le soste di ricarica del telefono.
    calcolaStima: (da, per, {conSoste = false}) async {
      final s = await viaggio.stimaDellaStrada(da, per, conSoste: conSoste);
      if (s == null) return null;
      final soste = SostaPianificata.dalPiano(s.piano);
      return StimaViaggio(
        durata: s.durata,
        km: s.km,
        colTraffico: s.colTraffico,
        soste: soste,
        arrivo: soste == null ? null : s.piano?.batteriaArrivo,
      );
    },
  );
  gdahome?.addListener(() => pianificati.cambiaFonte(fonteDeiViaggi(archivio, gdahome, pianificati.fonte)));
  unawaited(pianificati.carica());
  // Le colonnine dentro l'app: si leggono mentre si guarda la mappa.
  unawaited(archivioColonnine());
  final fotoAuto = GestoreFotoAuto();
  await fotoAuto.carica();
  // Aperta da Android Auto la schermata del telefono non c'è: la posizione
  // parte subito, se il permesso è già stato dato.
  // Nella dimostrazione le posizioni sono finte: il segnaposto e il
  // tachimetro le seguono anche senza il permesso del GPS.
  if (dimostrazione != null || await haPosizione()) posizione.avvia();
  // Le segnalazioni servono anche con l'app aperta solo sull'auto.
  segnalazioni.avvia();
  // Un viaggio lasciato a metà (l'app chiusa da Android durante una sosta)
  // si riprende da dove si è: vedi `ViaggioInCorso`. Non nella dimostrazione.
  if (dimostrazione == null) unawaited(guida.riprendiIlViaggioSalvato());
  // Lo schermo dell'auto: solo dove Android Auto è di GdANav.
  PonteAuto? ponteAuto;
  if (conLAuto) {
    final ponte = ponteAuto = PonteAuto(
      viaggio: viaggio,
      guida: guida,
      posizione: posizione,
      luoghi: luoghi,
      pianificati: pianificati,
      auto: auto,
      segnalazioni: segnalazioni,
      vicini: vicini,
      prova: prova,
      ztl: ztl,
      // Le persone di casa anche sulla mappa dell'auto, come sul telefono.
      persone: persone,
      // Il GPS dell'auto, quando lo passa: davanti a quello del telefono.
      gpsDellAuto: gpsDellAuto,
      // Gli avvisi di casa e la musica anche sullo schermo dell'auto.
      casaInGuida: casaInGuida,
    )..avvia();
    // Una versione da aggiornare spegne anche l'auto: lì si dice di
    // aggiornare GdANav sul telefono.
    void premiumInAuto() => ponte.premium(
      premium.sbloccato,
      ospite: premium.daOspite,
      aggiorna: aggiornamento?.daAggiornare ?? false,
      guidaInAuto: premium.sbloccato || (guidaInAutoSenzaPremium?.value ?? false),
    );
    premiumInAuto();
    premium.addListener(premiumInAuto);
    aggiornamento?.addListener(premiumInAuto);
    guidaInAutoSenzaPremium?.addListener(premiumInAuto);
  }
  if (dimostrazione != null) {
    unawaited(
      dimostrazione.avvia(auto: auto, viaggio: viaggio, guida: guida, prova: prova)
      // La posizione finta la tiene accesa il ponte dell'auto, come nella
      // prova di guida: se no, al primo cambio della guida la spegne.
      .then((_) {
        if (dimostrazione != Dimostrazione.strade) ponteAuto?.provaDiGuida();
      }),
    );
  }
  return GdanavApp(
    archivio: archivio,
    auto: auto,
    viaggio: viaggio,
    guida: guida,
    posizione: posizione,
    segnalazioni: segnalazioni,
    meteo: meteo,
    vicini: vicini,
    luoghi: luoghi,
    pianificati: pianificati,
    consumo: consumo,
    fotoAuto: fotoAuto,
    premium: senzaPremium ? null : premium,
    aggiornamento: aggiornamento,
    chiediPosizione: chiediPosizione,
    ztl: ztl,
    persone: persone,
    casaInGuida: casaInGuida,
  );
}

/// Da dove leggere i viaggi pianificati: la casa, se chi ospita GdANav sa
/// chiederle qualcosa; se no il telefono. [prima]: quella di adesso, che
/// resta se non è cambiato niente.
@visibleForTesting
FonteViaggi fonteDeiViaggi(Archivio archivio, SorgenteGdahome? gdahome, [FonteViaggi? prima]) {
  final chiedi = gdahome?.chiedi;
  if (chiedi == null) return prima is FonteViaggiDelTelefono ? prima : FonteViaggiDelTelefono(archivio);
  if (prima is FonteViaggiDellaCasa && identical(prima.chiedi, chiedi)) return prima;
  return FonteViaggiDellaCasa(chiedi);
}

/// La batteria letta dall'auto segue Premium: da adesso, e a ogni cambio.
///
/// Dal campo, dentro GdAHome con la casa Premium: «La batteria letta
/// dall'auto fa parte di Premium: scrivila a mano», e in macchina «Non so
/// quanta batteria hai». Il Premium della casa arrivava mentre l'auto si
/// accendeva (`GestoreAuto.avvia`, che legge l'archivio): l'avviso partiva
/// quando ancora nessuno ascoltava, e l'auto restava senza Premium fino al
/// cambio dopo, cioè mai. Ci si mette in ascolto e si guarda subito com'è.
@visibleForTesting
void autoSegueIlPremium(GestoreAuto auto, GestorePremium premium) {
  premium.addListener(() => auto.consentiPremium(premium.sbloccato));
  unawaited(auto.consentiPremium(premium.sbloccato));
}

class GdanavApp extends StatelessWidget {
  const GdanavApp({
    super.key,
    required this.archivio,
    required this.auto,
    required this.viaggio,
    required this.guida,
    required this.posizione,
    this.mappa,
    this.chiediPosizione,
    this.segnalazioni,
    this.meteo,
    this.vicini,
    this.luoghi,
    this.pianificati,
    this.consumo,
    this.fotoAuto,
    this.premium,
    this.aggiornamento,
    this.ztl,
    this.persone,
    this.casaInGuida,
  });

  final Archivio archivio;
  final GestoreAuto auto;
  final GestoreViaggio viaggio;
  final GestoreGuida guida;
  final GestorePosizione posizione;
  final Future<bool> Function()? chiediPosizione;
  final GestoreSegnalazioni? segnalazioni;
  final GestoreMeteo? meteo;
  final GestoreVicini? vicini;
  final GestoreLuoghi? luoghi;

  /// I viaggi pianificati (il Pianificatore): `null` nelle prove.
  final GestoreViaggiPianificati? pianificati;
  final GestoreConsumo? consumo;
  final GestoreFotoAuto? fotoAuto;

  /// `null` nelle prove: tutto sbloccato.
  final GestorePremium? premium;

  /// Le versioni troppo vecchie: se questa lo è, al posto di tutto c'è
  /// [SchermataAggiorna]. `null` dentro un'altra app e nelle prove.
  final GestoreAggiornamento? aggiornamento;

  /// Nelle prove e nelle anteprime si passa un'altra mappa: quella vera vuole
  /// il codice nativo.
  final CostruisciMappa? mappa;

  /// Le ZTL e le aree pedonali: sulla mappa, gli avvisi e i permessi.
  final GestoreZtl? ztl;

  /// Le persone di casa sulla mappa: le mette chi ospita GdANav (GdAHome).
  /// `null` in GdANav da sola.
  final GestorePersone? persone;

  /// Gli avvisi di casa sopra la mappa in guida (il campanello, il fumo:
  /// li manda chi ospita GdANav) e il mini-lettore musicale.
  final GestoreCasaInGuida? casaInGuida;

  /// Porta a un punto scelto da chi ospita GdANav: calcola il viaggio fin lì,
  /// e la meta si chiama [nome]. GdAHome lo usa per «Apri in mappa» sulla
  /// scheda di una persona: invece della mappa di Home Assistant, il
  /// navigatore con la strada per arrivarci.
  ///
  /// Coordinate fuori scala non portano da nessuna parte: si torna senza fare
  /// niente.
  Future<void> portamiA({required String nome, required double lat, required double lon, String descrizione = ''}) {
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) return Future.value();
    return viaggio.vaiA(Luogo(nome: nome, posizione: Punto(lat, lon), descrizione: descrizione));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GdANav',
      debugShowCheckedModeBanner: false,
      theme: temaGdanav(Brightness.light),
      darkTheme: temaGdanav(Brightness.dark),
      home: schermata(),
      builder: aggiornamento == null
          ? null
          : (context, figlio) => ListenableBuilder(
              listenable: aggiornamento!,
              builder: (context, _) =>
                  aggiornamento!.daAggiornare ? const SchermataAggiorna() : figlio ?? const SizedBox(),
            ),
    );
  }

  /// La prima schermata, senza l'app intorno: la usa [GdanavDentro].
  Widget schermata({
    VoidCallback? menuOspite,
    Widget? iconaOspite,
    ValueNotifier<bool>? apriIlMenu,
    ValueNotifier<bool>? apriIlPianificatore,
    List<VoceOspite> vociOspite = const [],
    bool soloImpostazioni = false,
    VoidCallback? chiudiImpostazioni,
    bool ospitata = false,
  }) => SchermataPrincipale(
    soloImpostazioni: soloImpostazioni,
    chiudiImpostazioni: chiudiImpostazioni,
    ospitata: ospitata,
    menuOspite: menuOspite,
    iconaOspite: iconaOspite,
    apriIlMenu: apriIlMenu,
    apriIlPianificatore: apriIlPianificatore,
    vociOspite: vociOspite,
    auto: auto,
    viaggio: viaggio,
    archivio: archivio,
    guida: guida,
    posizione: posizione,
    mappa: mappa,
    chiediPosizione: chiediPosizione,
    segnalazioni: segnalazioni,
    meteo: meteo,
    vicini: vicini,
    persone: persone,
    casaInGuida: casaInGuida,
    luoghi: luoghi,
    pianificati: pianificati,
    consumo: consumo,
    fotoAuto: fotoAuto,
    premium: premium,
    ztl: ztl,
  );
}

/// GdANav dentro un'altra app: GdAHome, che lo apre come una sua sezione.
///
/// Ha il suo tema e il suo navigatore: le schermate che GdANav apre sopra la
/// mappa restano dentro la sezione, col vestito di GdANav, e il resto
/// dell'app — la barra, il menu — resta dov'è. Il tasto Indietro lo decide chi
/// ospita: con [navigatore] in mano chiude prima le schermate di GdANav.
class GdanavDentro extends StatelessWidget {
  const GdanavDentro({
    super.key,
    required this.app,
    this.navigatore,
    this.menuOspite,
    this.iconaOspite,
    this.apriIlMenu,
    this.apriIlPianificatore,
    this.vociOspite = const [],
    this.soloImpostazioni = false,
    this.chiudiImpostazioni,
  });

  /// Solo le impostazioni di GdANav, senza mappa: vedi
  /// [SchermataPrincipale.soloImpostazioni].
  final bool soloImpostazioni;
  final VoidCallback? chiudiImpostazioni;

  /// Il disegno del tasto del menu di chi ospita (il suo marchio).
  final Widget? iconaOspite;

  /// Le voci che chi ospita aggiunge al menu di GdANav.
  final List<VoceOspite> vociOspite;

  final GdanavApp app;
  final GlobalKey<NavigatorState>? navigatore;

  /// Il menu di chi ospita: lo apre il suo tasto, accanto al menu di GdANav.
  final VoidCallback? menuOspite;

  /// Per aprire da fuori il menu di GdANav (le sue impostazioni).
  final ValueNotifier<bool>? apriIlMenu;

  /// Per aprire da fuori «Pianifica i viaggi» sopra la mappa (la voce del
  /// menu di GdAHome): vedi [SchermataPrincipale.apriIlPianificatore].
  final ValueNotifier<bool>? apriIlPianificatore;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: temaGdanav(MediaQuery.platformBrightnessOf(context)),
      child: HeroControllerScope.none(
        child: Navigator(
          key: navigatore,
          onGenerateRoute: (impostazioni) => MaterialPageRoute<void>(
            settings: impostazioni,
            builder: (_) => app.schermata(
              menuOspite: menuOspite,
              iconaOspite: iconaOspite,
              apriIlMenu: apriIlMenu,
              apriIlPianificatore: apriIlPianificatore,
              vociOspite: vociOspite,
              soloImpostazioni: soloImpostazioni,
              chiudiImpostazioni: chiudiImpostazioni,
              // Dentro un'altra app la mappa è «in vista» solo se lo è
              // davvero (vedi `SchermataPrincipale.ospitata`).
              ospitata: true,
            ),
          ),
        ),
      ),
    );
  }
}
