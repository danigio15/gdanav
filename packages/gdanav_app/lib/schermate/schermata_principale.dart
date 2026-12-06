import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../componenti/tachimetro.dart';
import '../componenti/avviso_di_casa.dart' show SchedaAvvisoDiCasa;
import '../componenti/avvisi_in_guida.dart';
import '../componenti/mini_lettore.dart' show InvitoMusica, MiniLettore;
import '../componenti/riquadro_manovra.dart';
import '../componenti/scheda_auto.dart';
import '../componenti/vetro.dart';
import '../mappa/controllo_mappa.dart';
import '../mappa/mappa_3d.dart' show mappa3dPossibile;
import '../mappa/scelta_vista.dart';
import '../mappa/mappa_viaggio.dart';
import '../stato/archivio.dart';
import '../stato/avvisi_strada.dart';
import '../stato/gestore_auto.dart';
import '../stato/foto_auto.dart';
import '../stato/gestore_consumo.dart';
import '../stato/gestore_premium.dart';
import '../stato/viaggi_pianificati.dart';
import '../stato/gestore_guida.dart';
import '../stato/gestore_luoghi.dart';
import '../stato/gestore_mappe_offline.dart';
import '../stato/gestore_meteo.dart';
import '../stato/gestore_casa_in_guida.dart';
import '../stato/gestore_persone.dart';
import '../stato/gestore_segnalazioni.dart';
import '../stato/gestore_posizione.dart';
import '../stato/gestore_viaggio.dart';
import '../stato/gestore_vicini.dart';
import '../stato/gestore_ztl.dart';
import '../stato/percorso_per_assistenza.dart';
import '../stato/voce.dart';
import 'abbina_home_assistant.dart';
import 'avvisi_guida.dart';
import 'notifiche_nel_navigatore.dart';
import 'cerca_destinazione.dart';
import 'dettaglio_colonnina.dart';
import 'diagnosi_auto.dart';
import 'fonte_dati_auto.dart';
import 'fonte_gdahome.dart';
import 'importa_google.dart';
import 'la_tua_auto.dart';
import 'mappe_offline.dart';
import 'opzioni_percorso.dart';
import 'pannello_partenza.dart';
import 'pianifica_i_viaggi.dart';
import 'pianificatore.dart';
import 'premium.dart';
import 'ricarica.dart';
import 'scheda_viaggio.dart';
import 'distributori.dart';
import 'scheda_punto.dart';
import 'segnala.dart';
import 'schermata_guida.dart';
import 'strade_risparmio.dart';
import 'voce_guida.dart';
import 'zone_ztl.dart';

/// La mappa al posto di quella vera (nelle prove e nelle immagini); `null`:
/// quella vera (la si chiede di nuovo a ogni cambio del controllo).
typedef CostruisciMappa = Widget? Function(BuildContext context, ControlloMappa controllo);

class SchermataPrincipale extends StatefulWidget {
  const SchermataPrincipale({
    super.key,
    required this.auto,
    required this.viaggio,
    required this.archivio,
    required this.guida,
    required this.posizione,
    this.mappa,
    this.chiediPosizione,
    this.luoghi,
    this.pianificati,
    this.segnalazioni,
    this.meteo,
    this.vicini,
    this.persone,
    this.casaInGuida,
    this.consumo,
    this.fotoAuto,
    this.premium,
    this.mappeOffline,
    this.ztl,
    this.menuOspite,
    this.iconaOspite,
    this.apriIlMenu,
    this.apriIlPianificatore,
    this.vociOspite = const [],
    this.soloImpostazioni = false,
    this.chiudiImpostazioni,
    this.ospitata = false,
  });

  /// GdANav sta dentro un'altra app (GdAHome), come una sua sezione: lo dice
  /// [GdanavDentro]. Lì il motore può girare senza schermo (acceso dall'auto,
  /// col telefono in tasca), e allora la mappa non è «in vista» finché l'app
  /// non è davvero davanti.
  final bool ospitata;

  /// Solo le impostazioni, in una pagina, senza la mappa: chi ospita GdANav
  /// le apre quando il navigatore è sullo schermo dell'auto, e sul telefono
  /// non deve partire una seconda mappa (né il GPS, né le segnalazioni).
  final bool soloImpostazioni;

  /// La «X» della pagina delle impostazioni: la chiude chi l'ha aperta.
  final VoidCallback? chiudiImpostazioni;

  /// Le voci che chi ospita GdANav aggiunge al suo menu (GdAHome: i comandi
  /// rapidi in auto). Stanno sotto «GdAHome».
  final List<VoceOspite> vociOspite;

  /// Dentro un'altra app (GdAHome): accanto al menu di GdANav, in alto, un
  /// secondo tasto apre il menu di quell'app, come i tre trattini della sua
  /// plancia. Il disegno del tasto e' [iconaOspite] (il suo marchio).
  final VoidCallback? menuOspite;
  final Widget? iconaOspite;

  /// Messo a `true` da chi ospita GdANav: si apre il menu di GdANav (le sue
  /// impostazioni), e torna `false`.
  final ValueNotifier<bool>? apriIlMenu;

  /// Messo a `true` da chi ospita GdANav: si apre «Pianifica i viaggi» (o
  /// Premium, se è chiuso), sopra la mappa, e torna `false`. GdAHome lo usa
  /// per la voce del suo menu laterale. Vale con la mappa: nella pagina delle
  /// sole impostazioni ([soloImpostazioni]) non si guarda.
  final ValueNotifier<bool>? apriIlPianificatore;

  final GestoreAuto auto;
  final GestoreViaggio viaggio;
  final Archivio archivio;
  final GestoreGuida guida;
  final GestorePosizione posizione;

  /// Casa, Lavoro e recenti; se manca se ne crea uno sull'archivio.
  final GestoreLuoghi? luoghi;

  /// I viaggi pianificati (il Pianificatore); `null` nelle prove.
  final GestoreViaggiPianificati? pianificati;

  /// Le segnalazioni della comunità; se manca se ne crea uno sui servizi cablati.
  final GestoreSegnalazioni? segnalazioni;

  /// Il meteo lungo la strada (Premium); `null` nelle prove.
  final GestoreMeteo? meteo;

  /// Distributori o colonnine intorno, sulla mappa.
  final GestoreVicini? vicini;

  /// Le persone di casa sulla mappa, quando GdANav sta dentro GdAHome.
  final GestorePersone? persone;

  /// Gli avvisi di casa e la musica in guida ([GestoreCasaInGuida]).
  final GestoreCasaInGuida? casaInGuida;

  /// Il consumo imparato, da mostrare in «La tua auto».
  final GestoreConsumo? consumo;
  final GestoreFotoAuto? fotoAuto;

  /// Android Auto e Home Assistant; `null` (prove): tutto sbloccato.
  final GestorePremium? premium;

  /// Le mappe scaricate; se manca, quelle vere di MapLibre.
  final GestoreMappeOffline? mappeOffline;

  /// Le ZTL e le aree pedonali: sulla mappa, gli avvisi e i permessi.
  /// `null` nelle prove che non le guardano.
  final GestoreZtl? ztl;

  /// Chiede il permesso della posizione; nelle prove non c'è.
  final Future<bool> Function()? chiediPosizione;

  /// Nelle prove e nelle anteprime si passa un'altra mappa: quella vera vuole
  /// il codice nativo.
  final CostruisciMappa? mappa;

  @override
  State<SchermataPrincipale> createState() => _SchermataPrincipaleState();
}

class _SchermataPrincipaleState extends State<SchermataPrincipale> {
  /// La vista si ricorda: in 3D la mappa ti segue anche senza una meta. Il
  /// 3D aumentato, fuori dalla guida, è il 3D; in guida la scena 3D.
  late final controllo = ControlloMappa(
    salvaVista: widget.archivio.salvaVistaMappa,
    aumentataPossibile: mappa3dPossibile,
    salvaAumentataNonVa: widget.archivio.salvaAumentataNonVa,
    dimenticaAumentataNonVa: widget.archivio.dimenticaAumentataNonVa,
  );
  PreferenzeRicarica _preferenze = const PreferenzeRicarica();
  late final GestoreLuoghi luoghi = widget.luoghi ?? (GestoreLuoghi(widget.archivio)..carica());
  late final GestoreSegnalazioni segnalazioni = widget.segnalazioni ?? GestoreSegnalazioni(posizione: widget.posizione);

  /// Gli avvisi lungo la strada: senza percorso, quelli che si hanno davanti.
  late final _avvisi = AvvisiStrada.di(widget.guida, segnalazioni);

  GestoreViaggio get viaggio => widget.viaggio;

  @override
  void initState() {
    super.initState();
    _ricaricaPreferenze();
    // Solo le impostazioni: niente mappa, posizione né segnalazioni.
    if (widget.soloImpostazioni) return;
    unawaited(
      controllo.carica(
        widget.archivio.vistaMappa(),
        nonVa: widget.archivio.aumentataNonVa(),
        prima: widget.archivio.vistaPrimaDellAumentata(),
      ),
    );
    widget.chiediPosizione?.call().then((ok) {
      if (ok) widget.posizione.avvia();
    });
    segnalazioni.avvia();
    // La mappa davanti: gli avvisi di casa passano anche senza percorso
    // ([_diciSeInVista], la prima volta da `didChangeDependencies`).
    _vita = AppLifecycleListener(onStateChange: (_) => _diciSeInVista());
    widget.guida.addListener(_guidaDaFuori);
    widget.apriIlMenu?.addListener(_menuDaFuori);
    widget.apriIlPianificatore?.addListener(_pianificatoreDaFuori);
    // Chiesto prima che la schermata ci fosse: si apre appena c'è.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _menuDaFuori();
      _pianificatoreDaFuori();
    });
  }

  void _pianificatoreDaFuori() {
    final chiesto = widget.apriIlPianificatore;
    if (chiesto == null || !chiesto.value || !mounted) return;
    chiesto.value = false;
    _pianificatore();
  }

  /// «Pianifica i viaggi»: dal menu, dalla scheda sulla mappa o da chi
  /// ospita GdANav. Senza Premium, Premium.
  void _pianificatore() {
    final g = widget.pianificati;
    if (g == null) return;
    final premium = widget.premium;
    if (premium != null && !premium.sbloccato) {
      _apri(SchermataPremium(premium: premium, perche: 'Il pianificatore'));
      return;
    }
    _apri(
      SchermataPianificatore(
        gestore: g,
        scegli: (titolo) => _scegli(titolo: titolo),
        avvia: _avviaPianificato,
        premium: premium == null ? null : () => _apri(SchermataPremium(premium: premium, perche: 'Il pianificatore')),
      ),
    );
  }

  void _menuDaFuori() {
    final chiesto = widget.apriIlMenu;
    if (chiesto == null || !chiesto.value || !mounted) return;
    chiesto.value = false;
    _menu();
  }

  var _inGuida = false;
  AppLifecycleListener? _vita;

  /// Se questa schermata si vede: chi ospita GdANav tiene le sezioni
  /// nascoste con gli orologi fermi (`TickerMode`), e così fa il navigatore
  /// con le pagine sotto quella in cima. Lo si ascolta, senza farsi
  /// ricostruire a ogni cambio (la mappa non cambia aspetto per questo).
  ValueListenable<TickerModeData>? _orologi;

  void _seguiGliOrologi() {
    if (widget.soloImpostazioni) return;
    final nuovi = TickerMode.getValuesNotifier(context);
    if (!identical(nuovi, _orologi)) {
      _orologi?.removeListener(_inVistaFraPoco);
      _orologi = nuovi..addListener(_inVistaFraPoco);
    }
    _inVistaFraPoco();
  }

  /// Gli orologi cambiano mentre lo schermo si sta ricostruendo: quello che
  /// ne segue (la coda degli avvisi che si svuota, e chi la mostra che si
  /// rifà) aspetta che abbia finito.
  void _inVistaFraPoco() => scheduleMicrotask(() {
    if (mounted) _diciSeInVista();
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _seguiGliOrologi();
  }

  /// Spostata in un altro punto dell'albero: gli orologi possono essere altri.
  @override
  void activate() {
    super.activate();
    _seguiGliOrologi();
  }

  /// La mappa del telefono è in vista, per gli avvisi di casa a mappa
  /// libera: l'app è davanti (`resumed`) e questa sezione si vede davvero.
  ///
  /// Senza uno stato del ciclo di vita (`null`) dipende: in GdANav da sola è
  /// l'app appena aperta, o una prova, e vale; dentro un'altra app è il
  /// motore acceso dall'auto senza schermo, e non vale. Prima valeva sempre:
  /// a fine viaggio la coda non si svuotava mai, e l'urgente di ieri tornava
  /// sullo schermo dell'auto al viaggio di oggi.
  void _diciSeInVista() {
    if (widget.soloImpostazioni) return;
    final stato = WidgetsBinding.instance.lifecycleState;
    final davanti = stato == AppLifecycleState.resumed || (stato == null && !widget.ospitata);
    widget.casaInGuida?.mappaInVista(davanti && (_orologi?.value.enabled ?? true));
  }

  Future<void> _avvia() async {
    if (_inGuida) return;
    _inGuida = true;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SchermataGuida(
          guida: widget.guida,
          posizione: widget.posizione,
          segnalazioni: segnalazioni,
          vicini: widget.vicini,
          ztl: widget.ztl,
          persone: widget.persone,
          casaInGuida: widget.casaInGuida,
          mappa: widget.mappa,
          meteo: widget.meteo,
        ),
      ),
    );
    _inGuida = false;
    // In guida il 3D aumentato può essersi spento da solo (il telefono non
    // ce la fa): la vista e il perché si rileggono.
    unawaited(
      controllo.ricarica(
        widget.archivio.vistaMappa(),
        nonVa: widget.archivio.aumentataNonVa(),
        prima: widget.archivio.vistaPrimaDellAumentata(),
      ),
    );
  }

  /// La guida partita dall'auto: anche il telefono passa alla guida.
  void _guidaDaFuori() {
    if (widget.guida.attiva && !_inGuida && mounted) _avvia();
  }

  @override
  void dispose() {
    if (!widget.soloImpostazioni) {
      _vita?.dispose();
      _orologi?.removeListener(_inVistaFraPoco);
      widget.casaInGuida?.mappaInVista(false);
      widget.guida.removeListener(_guidaDaFuori);
      widget.apriIlMenu?.removeListener(_menuDaFuori);
      widget.apriIlPianificatore?.removeListener(_pianificatoreDaFuori);
      if (widget.segnalazioni == null) segnalazioni.dispose();
    }
    controllo.dispose();
    super.dispose();
  }

  Future<void> _ricaricaPreferenze() async {
    final p = await widget.archivio.preferenze();
    if (mounted) setState(() => _preferenze = p);
  }

  Future<Luogo?> _scegli({String titolo = 'Dove andiamo?'}) => Navigator.of(context).push<Luogo>(
    MaterialPageRoute(
      builder: (_) => CercaDestinazione(
        luoghi: viaggio.luoghi,
        vicinoA: widget.posizione.qui ?? viaggio.ultimaPosizione,
        salvati: luoghi,
        titolo: titolo,
      ),
    ),
  );

  Future<void> _cerca() async {
    final luogo = await _scegli();
    if (luogo != null) await _vai(luogo);
  }

  /// Un viaggio pianificato che parte adesso: con le sue tappe, come una
  /// meta scelta qui (il pannello della partenza, poi la guida).
  Future<void> _avviaPianificato(ViaggioPianificato v) async {
    if (widget.guida.attiva) await widget.guida.ferma();
    await viaggio.vaiPerTappe([for (final t in v.tappe) t.luogo]);
  }

  Future<void> _vai(Luogo luogo) async {
    await luoghi.usato(luogo);
    await viaggio.vaiA(luogo);
  }

  /// La foto della propria auto: dalla galleria o scattata, copiata fra i
  /// file dell'app.
  Future<void> _foto() async {
    final da = await showModalBottomSheet<Object>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Scegli dalla galleria'),
              onTap: () => Navigator.of(c).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Scatta una foto'),
              onTap: () => Navigator.of(c).pop(ImageSource.camera),
            ),
            if (widget.auto.foto != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Togli la foto'),
                onTap: () => Navigator.of(c).pop('togli'),
              ),
          ],
        ),
      ),
    );
    if (da == 'togli') return widget.auto.impostaFoto(null);
    if (da is! ImageSource) return;
    try {
      final scelta = await ImagePicker().pickImage(source: da, maxWidth: 1200, imageQuality: 85);
      if (scelta == null) return;
      final cartella = await getApplicationDocumentsDirectory();
      // Un nome nuovo ogni volta: così l'immagine vecchia non resta in memoria.
      final destinazione = '${cartella.path}/auto_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(scelta.path).copy(destinazione);
      final vecchia = widget.auto.foto;
      await widget.auto.impostaFoto(destinazione);
      if (vecchia != null) await File(vecchia).delete().catchError((Object _) => File(vecchia));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Foto non caricata: $e')));
    }
  }

  Future<void> _preferito(TipoPreferito tipo) async {
    final gia = tipo == TipoPreferito.casa ? luoghi.casa : luoghi.lavoro;
    if (gia != null) return _vai(gia.luogo);
    await _imposta(tipo);
  }

  Future<void> _imposta(TipoPreferito tipo, {Preferito? vecchio}) async {
    final nome = switch (tipo) {
      TipoPreferito.casa => 'Casa',
      TipoPreferito.lavoro => 'Lavoro',
      TipoPreferito.altro => 'un preferito',
    };
    final luogo = await _scegli(titolo: 'Indirizzo di ${nome == 'un preferito' ? nome : nome.toLowerCase()}');
    if (luogo == null || !mounted) return;
    var etichetta = vecchio?.nome ?? '';
    if (tipo == TipoPreferito.altro) {
      etichetta = await _chiediNome(luogo.nome) ?? '';
      if (!mounted) return;
    }
    if (vecchio != null) await luoghi.togli(vecchio);
    await luoghi.salva(Preferito(tipo, luogo, nome: etichetta));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${Preferito(tipo, luogo, nome: etichetta).etichetta} salvato')));
    }
  }

  Future<String?> _chiediNome(String proposto) {
    final c = TextEditingController(text: proposto);
    return showDialog<String>(
      context: context,
      builder: (contesto) => AlertDialog(
        title: const Text('Come lo chiami?'),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.of(contesto).pop(), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.of(contesto).pop(c.text.trim()), child: const Text('Salva')),
        ],
      ),
    );
  }

  void _modificaPreferito(Preferito p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (contesto) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(p.etichetta, style: Theme.of(contesto).textTheme.titleLarge),
              subtitle: Text(p.luogo.nome),
            ),
            ListTile(
              leading: const Icon(Icons.edit_location_alt_outlined),
              title: const Text('Cambia indirizzo'),
              onTap: () {
                Navigator.of(contesto).pop();
                _imposta(p.tipo, vecchio: p);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Rimuovi'),
              onTap: () {
                Navigator.of(contesto).pop();
                luoghi.togli(p);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _apri(Widget schermata) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => schermata));
    await _ricaricaPreferenze();
    // Auto o preferenze cambiate: il viaggio aperto si ricalcola. Anche se
    // mancava la batteria: l'auto appena configurata può averla portata.
    final rifai = switch (viaggio.stato) {
      ViaggioPronto() || ErroreViaggio(senzaBatteria: _?) => true,
      _ => false,
    };
    if (rifai && viaggio.destinazione != null) await viaggio.pianifica(viaggio.destinazione!);
  }

  /// «Scrivi la batteria» dalla scheda del viaggio: il foglio della fonte
  /// dati, dove la si scrive a mano; chiuso, si riprova il viaggio.
  Future<void> _scriviBatteria() async {
    await _fonteDatiAuto();
    if (viaggio.stato case ErroreViaggio(senzaBatteria: _?, :final destinazione?)) {
      await viaggio.pianifica(destinazione);
    }
  }

  /// «Dimensione indicazioni»: il riquadro della manovra in guida, piccolo
  /// lontano dalla svolta (automatica) o sempre grande (normale).
  void _dimensioneIndicazioni() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (contesto) => SafeArea(
        top: false,
        child: ValueListenableBuilder(
          valueListenable: dimensioneIndicazioni,
          builder: (contesto, scelta, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('Dimensione indicazioni', style: Theme.of(contesto).textTheme.titleLarge),
              ),
              for (final d in DimensioneIndicazioni.values)
                ListTile(
                  key: Key('indicazioni-${d.name}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(d.nome),
                  subtitle: Text(d.spiegazione),
                  trailing: d == scelta
                      ? Icon(Icons.check_rounded, color: Theme.of(contesto).colorScheme.primary)
                      : null,
                  selected: d == scelta,
                  onTap: () {
                    dimensioneIndicazioni.value = d;
                    unawaited(widget.archivio.salvaDimensioneIndicazioni(d));
                    Navigator.of(contesto).pop();
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// «Fonte dati auto»: senza Premium le fonti automatiche portano a Premium.
  Future<void> _fonteDatiAuto() => mostraFonteDatiAuto(
    context,
    widget.auto,
    consumo: widget.consumo,
    onPremium: widget.premium == null
        ? null
        : () => _apri(SchermataPremium(premium: widget.premium!, perche: 'La batteria letta dall\'auto')),
  );

  void _menu() {
    showModalBottomSheet<void>(
      context: context,
      // Alto quanto le voci e, sui telefoni piccoli, scorrevole: niente di tagliato.
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (contesto) => _vociMenu(contesto, chiudi: () => Navigator.of(contesto).pop()),
    );
  }

  /// Le voci del menu: nel foglio sopra la mappa ([_menu]) o da sole, in una
  /// pagina ([SchermataPrincipale.soloImpostazioni]). [chiudi] chiude il
  /// foglio prima di aprire una voce; nella pagina non c'è niente da chiudere.
  Widget _vociMenu(BuildContext contesto, {required VoidCallback chiudi}) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.auto,
        widget.viaggio,
        luoghi,
        widget.guida.avvisi,
        dimensioneIndicazioni,
        ?widget.premium,
        ?widget.pianificati,
        ?widget.casaInGuida,
      ]),
      builder: (contesto, _) {
        void vai(Widget w) {
          chiudi();
          _apri(w);
        }

        final ha = widget.auto.abbinamento;
        final sbloccato = widget.premium?.sbloccato ?? true;
        final salvati = luoghi.altri.length;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TestaMenu(
                  auto: widget.auto,
                  onTap: () => vai(LaTuaAuto(auto: widget.auto, posizione: widget.posizione, consumo: widget.consumo)),
                ),
                // Le voci di chi ospita GdANav (GdAHome): in cima, sotto l'auto.
                if (widget.vociOspite.isNotEmpty)
                  _GruppoMenu(
                    titolo: 'GdAHome',
                    voci: [
                      for (final v in widget.vociOspite)
                        _VoceMenu(
                          icona: v.icona,
                          colore: const Color(0xFFEA580C),
                          titolo: v.titolo,
                          sotto: v.sotto,
                          onTap: () {
                            chiudi();
                            v.apri();
                          },
                        ),
                    ],
                  ),
                _GruppoMenu(
                  titolo: 'Viaggio',
                  voci: [
                    if (widget.pianificati case final g?)
                      _VoceMenu(
                        key: const Key('menu-pianificatore'),
                        icona: Icons.event_rounded,
                        colore: const Color(0xFF2563EB),
                        titolo: 'Pianifica i viaggi',
                        sotto: !sbloccato
                            ? 'Premium'
                            : switch (g.viaggi.length) {
                                0 => 'Viaggi programmati, di ogni settimana e a tappe',
                                1 => '1 viaggio pianificato',
                                final n => '$n viaggi pianificati',
                              },
                        onTap: () {
                          chiudi();
                          _pianificatore();
                        },
                      ),
                    _VoceMenu(
                      icona: Icons.alt_route_rounded,
                      colore: const Color(0xFF2563EB),
                      titolo: 'Percorso',
                      sotto: widget.viaggio.opzioni.riassunto,
                      onTap: () => vai(
                        OpzioniPercorsoSchermata(
                          iniziali: widget.viaggio.opzioni,
                          onCambia: widget.viaggio.cambiaOpzioni,
                        ),
                      ),
                    ),
                    _VoceMenu(
                      key: const Key('menu-avvisi'),
                      icona: Icons.campaign_rounded,
                      colore: const Color(0xFF7C3AED),
                      titolo: 'Avvisi in guida',
                      sotto: widget.guida.avvisi.riassunto,
                      onTap: () => vai(AvvisiGuidaSchermata(scelte: widget.guida.avvisi)),
                    ),
                    _VoceMenu(
                      key: const Key('menu-voce'),
                      icona: Icons.record_voice_over_rounded,
                      colore: const Color(0xFF0891B2),
                      titolo: 'Voce di guida',
                      sotto: [
                        voceScelta.value?.etichetta ?? 'Predefinita',
                        regolazioniVoce.value.$1.nome.toLowerCase(),
                        regolazioniVoce.value.$2.nome.toLowerCase(),
                      ].join(' · '),
                      onTap: () => vai(VoceGuidaSchermata(archivio: widget.archivio)),
                    ),
                    _VoceMenu(
                      key: const Key('menu-indicazioni'),
                      icona: Icons.turn_right_rounded,
                      colore: const Color(0xFF475569),
                      titolo: 'Dimensione indicazioni',
                      sotto: dimensioneIndicazioni.value.nome,
                      onTap: () {
                        chiudi();
                        _dimensioneIndicazioni();
                      },
                    ),
                    // Gli avvisi di casa (dentro GdAHome) e la musica in guida.
                    if (widget.casaInGuida case final c? when c.coda != null || c.lettore != null)
                      _VoceMenu(
                        key: const Key('menu-casa-e-musica'),
                        icona: c.coda != null ? Icons.notifications_active_rounded : Icons.music_note_rounded,
                        colore: const Color(0xFFEA580C),
                        titolo: c.coda != null ? 'Casa e musica in guida' : 'Musica in guida',
                        sotto: [
                          if (c.coda != null) c.avvisiAccesi ? 'Avvisi di casa accesi' : 'Avvisi di casa spenti',
                          if (c.lettore != null) c.musica ? 'musica accesa' : 'musica spenta',
                        ].join(' · ').replaceFirstMapped(RegExp(r'^m'), (m) => 'M'),
                        onTap: () => vai(NotificheNelNavigatoreSchermata(gestore: c)),
                      ),
                    if (widget.ztl case final z?)
                      _VoceMenu(
                        key: const Key('menu-ztl'),
                        icona: Icons.do_not_disturb_on_rounded,
                        colore: const Color(0xFFDC2626),
                        titolo: 'ZTL e aree pedonali',
                        sotto: switch (z.scelte.permessi.length) {
                          0 => z.scelte.sullaMappa ? 'Sulla mappa, e i tuoi permessi' : 'I tuoi permessi',
                          final n => '$n ZTL a cui hai risposto',
                        },
                        onTap: () => vai(ZoneZtlSchermata(ztl: z)),
                      ),
                    if (widget.guida.risparmio case final r?)
                      _VoceMenu(
                        key: const Key('menu-risparmio'),
                        icona: Icons.eco_rounded,
                        colore: const Color(0xFF16A34A),
                        titolo: 'Strade a risparmio',
                        sotto: riassuntoRisparmio(r.soglie),
                        onTap: () => vai(StradeRisparmioSchermata(risparmio: r)),
                      ),
                    // Ricarica e fonte della batteria servono solo all'elettrica.
                    if (widget.auto.elettrica)
                      _VoceMenu(
                        icona: Icons.ev_station_rounded,
                        colore: const Color(0xFF16A34A),
                        titolo: 'Ricarica',
                        sotto: riassuntoPreferenze(_preferenze),
                        onTap: () => vai(PreferenzeRicaricaSchermata(archivio: widget.archivio)),
                      ),
                    _VoceMenu(
                      key: const Key('menu-importa-google'),
                      icona: Icons.bookmarks_rounded,
                      colore: const Color(0xFFEA4335),
                      titolo: 'Importa da Google Maps',
                      sotto: salvati == 0 ? 'I posti salvati, come preferiti' : '$salvati posti salvati',
                      onTap: () =>
                          vai(ImportaGoogleMaps(luoghi: luoghi, fonte: viaggio.luoghi, vicinoA: widget.posizione.qui)),
                    ),
                  ],
                ),
                _GruppoMenu(
                  titolo: 'Auto e collegamenti',
                  voci: [
                    if (widget.auto.elettrica)
                      _VoceMenu(
                        icona: Icons.battery_charging_full_rounded,
                        colore: const Color(0xFF0D9488),
                        titolo: 'Fonte dati auto',
                        sotto: sbloccato ? 'Da dove arriva la batteria' : 'A mano; dall\'auto con Premium',
                        onTap: () {
                          chiudi();
                          _fonteDatiAuto();
                        },
                      ),
                    // Dentro GdAHome la casa c'è già: niente codice QR per
                    // abbinare Home Assistant (vedi `conHomeAssistant`).
                    if (conHomeAssistant(widget.auto))
                      _VoceMenu(
                        icona: Icons.home_rounded,
                        colore: const Color(0xFF0EA5E9),
                        titolo: 'Home Assistant',
                        sotto: !sbloccato
                            ? 'Premium'
                            : ha == null
                            ? 'Non collegata'
                            : 'Collegata${ha.nomeAuto.isEmpty ? '' : ' a ${ha.nomeAuto}'}',
                        onTap: () => vai(
                          sbloccato
                              ? AbbinaHomeAssistant(gestore: widget.auto)
                              : SchermataPremium(premium: widget.premium!, perche: 'Home Assistant'),
                        ),
                      ),
                    // GdAHome: l'auto della plancia di GdAHome, da sola. Niente
                    // Premium e niente abbinamento: dentro GdAHome la casa c'è già.
                    _VoceMenu(
                      icona: Icons.cottage_rounded,
                      colore: const Color(0xFFEA580C),
                      titolo: 'GdAHome',
                      // Dentro GdAHome, senza Premium, la batteria dalla casa non arriva.
                      sotto: sbloccato || widget.auto.gdahome == null
                          ? riassuntoGdahome(widget.auto)
                          : 'La batteria dalla casa è con Premium',
                      onTap: () {
                        if (!sbloccato && widget.auto.gdahome != null) {
                          return vai(SchermataPremium(premium: widget.premium!, perche: 'La batteria da GdAHome'));
                        }
                        chiudi();
                        mostraFonteGdahome(context, widget.auto);
                      },
                    ),
                    _VoceMenu(
                      icona: Icons.directions_car_filled_rounded,
                      colore: const Color(0xFF475569),
                      titolo: PannelloPremium.schermoAuto,
                      sotto: sbloccato ? 'Se non compare sull\'auto' : 'Premium',
                      onTap: () {
                        if (!sbloccato) {
                          return vai(SchermataPremium(premium: widget.premium!, perche: PannelloPremium.schermoAuto));
                        }
                        chiudi();
                        mostraDiagnosiAuto(context);
                      },
                    ),
                  ],
                ),
                _GruppoMenu(
                  titolo: 'Mappe e abbonamento',
                  voci: [
                    _VoceMenu(
                      icona: Icons.download_for_offline_rounded,
                      colore: const Color(0xFF7C3AED),
                      titolo: 'Mappe offline',
                      sotto: 'Le regioni da usare senza rete',
                      onTap: () => vai(
                        MappeOffline(
                          gestore: widget.mappeOffline ?? GestoreMappeOffline(ArchivioMapLibre()),
                          qui: widget.posizione.qui,
                        ),
                      ),
                    ),
                    // Il percorso di adesso, negli appunti: per rifare uguale un
                    // difetto della linea (vedi `percorso_per_assistenza.dart`).
                    if (widget.viaggio.stato case ViaggioPronto(:final viaggio))
                      _VoceMenu(
                        icona: Icons.content_copy_rounded,
                        colore: const Color(0xFF0E7490),
                        titolo: 'Copia il percorso per l\'assistenza',
                        sotto: 'Da incollare a chi ti aiuta: resta sul telefono',
                        onTap: () async {
                          final messaggi = ScaffoldMessenger.maybeOf(context);
                          await Clipboard.setData(ClipboardData(text: percorsoPerLAssistenza(viaggio.percorso)));
                          chiudi();
                          messaggi?.showSnackBar(const SnackBar(content: Text('Percorso copiato negli appunti')));
                        },
                      ),
                    if (widget.premium case final p?)
                      _VoceMenu(
                        icona: Icons.workspace_premium_rounded,
                        colore: const Color(0xFFD97706),
                        titolo: 'Premium',
                        sotto: p.sbloccato
                            ? 'Attivo: tutto sbloccato'
                            : 'Batteria, soste e ${PannelloPremium.schermoAuto}',
                        onTap: () => vai(SchermataPremium(premium: p)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.soloImpostazioni) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Navigatore e auto'),
          leading: widget.chiudiImpostazioni == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Chiudi',
                  onPressed: widget.chiudiImpostazioni,
                ),
        ),
        body: SafeArea(top: false, child: _vociMenu(context, chiudi: () {})),
      );
    }
    final alto = MediaQuery.paddingOf(context).top;
    final schermo = MediaQuery.sizeOf(context).height;
    final traverso = MediaQuery.sizeOf(context).width > schermo;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child:
                widget.mappa?.call(context, controllo) ??
                MappaViaggio(
                  gestore: viaggio,
                  controllo: controllo,
                  posizione: widget.posizione,
                  segnalazioni: segnalazioni,
                  onPuntoScelto: (p) => viaggio.vaiA(
                    Luogo(
                      nome: 'Punto sulla mappa',
                      posizione: Punto(p.latitude, p.longitude),
                      descrizione: '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}',
                    ),
                  ),
                  onColonnina: (id) => mostraColonnina(context, viaggio, id),
                  vicini: widget.vicini,
                  persone: widget.persone,
                  ztl: widget.ztl,
                  risparmio: widget.guida.risparmio,
                  onPunto: (p) => mostraPunto(
                    context,
                    p,
                    vicini: widget.vicini,
                    qui: widget.posizione.qui,
                    carburante: widget.auto.carburante,
                    onVai: _vai,
                  ),
                ),
          ),
          // In alto: il menu quadrato di Waze e la batteria.
          Positioned(
            left: 16,
            right: 16,
            top: alto + 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(
                  message: 'Menu',
                  child: Vetro(
                    raggio: 18,
                    onTap: _menu,
                    child: const SizedBox.square(dimension: 60, child: Icon(Icons.menu_rounded, size: 32)),
                  ),
                ),
                if (widget.menuOspite case final apri?) ...[
                  const SizedBox(width: 10),
                  Tooltip(
                    message: 'Menu dell\'app',
                    child: Vetro(
                      raggio: 18,
                      onTap: apri,
                      child: SizedBox.square(
                        dimension: 60,
                        child: Center(child: widget.iconaOspite ?? const Icon(Icons.home_rounded, size: 30)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Senza percorso, in macchina: l'autovelox o la segnalazione che si
          // ha davanti, come in guida; sotto, l'avviso di casa (dentro
          // GdAHome), a sinistra dei tasti della mappa.
          // Di traverso il tachimetro sta in alto a sinistra: gli avvisi
          // vanno in alto al centro, fra il menu e i tasti della mappa.
          Positioned(
            left: traverso ? 160 : 4,
            right: traverso ? 160 : 80,
            top: traverso ? alto + 10 : alto + 74,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: traverso ? 440 : double.infinity),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListenableBuilder(
                      listenable: _avvisi,
                      builder: (context, _) => switch (_avvisi.davanti) {
                        (final s, final m) => AvvisoSegnalazione(
                          key: const Key('avviso-senza-percorso'),
                          segnalazione: s,
                          metri: m,
                        ),
                        null => const SizedBox.shrink(),
                      },
                    ),
                    if (widget.casaInGuida?.coda case final coda?)
                      ListenableBuilder(
                        listenable: Listenable.merge([viaggio, widget.posizione]),
                        builder: (context, _) => viaggio.stato is NessunViaggio
                            ? SchedaAvvisoDiCasa(coda: coda, inMovimento: widget.posizione.velocitaAdesso() >= 3)
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 16,
            top: alto + 10,
            child: ListenableBuilder(
              listenable: Listenable.merge([controllo, widget.auto, ?widget.persone]),
              builder: (context, _) => Column(
                children: [
                  Vetro(
                    forma: BoxShape.circle,
                    child: SizedBox.square(
                      dimension: 60,
                      child: SceltaVista(
                        key: const Key('2d-3d'),
                        controllo: controllo,
                        stile: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _BottoneMappa(
                    tooltip: 'Dove sono',
                    onPressed: controllo.centra,
                    child: Icon(Icons.near_me_rounded, size: 28, color: Theme.of(context).colorScheme.primary),
                  ),
                  // Dentro GdAHome: dove sono quelli di casa, tutti insieme.
                  if (widget.persone case final persone? when persone.persone.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _BottoneMappa(
                      key: const Key('persone-di-casa'),
                      tooltip: 'Persone di casa',
                      onPressed: persone.mostraTutte,
                      child: const Icon(Icons.groups_rounded, size: 28, color: Color(0xFF7C3AED)),
                    ),
                  ],
                  // Auto termica: i distributori qui intorno.
                  if (!widget.auto.elettrica) ...[
                    const SizedBox(height: 14),
                    BottoneDistributori(
                      onTap: () => mostraDistributori(
                        context,
                        qui: widget.posizione.qui,
                        carburante: widget.auto.carburante,
                        onScegli: _vai,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // «Pianifica i viaggi», sotto il menu, a sinistra dei tasti della
          // mappa: solo a mappa libera, senza un avviso davanti, e dove sta
          // sopra il foglio della partenza (in orizzontale no).
          if (widget.pianificati case final g? when alto + 84 + 110 < schermo * 0.5)
            Positioned(
              left: 16,
              right: 92,
              top: alto + 84,
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      g,
                      viaggio,
                      widget.guida,
                      _avvisi,
                      ?widget.premium,
                      ?widget.casaInGuida?.coda,
                    ]),
                    builder: (context, _) {
                      final coda = widget.casaInGuida?.coda;
                      final libero =
                          viaggio.stato is NessunViaggio &&
                          !widget.guida.attiva &&
                          _avvisi.davanti == null &&
                          coda?.attuale == null &&
                          coda?.gruppo == null;
                      if (!libero) return const SizedBox.shrink();
                      return SchedaPianificaIViaggi(
                        gestore: g,
                        sbloccato: widget.premium?.sbloccato ?? true,
                        onTap: _pianificatore,
                      );
                    },
                  ),
                ),
              ),
            ),
          ListenableBuilder(
            listenable: viaggio,
            builder: (context, _) {
              final libero = viaggio.stato is NessunViaggio;
              return Stack(
                children: [
                  if (libero)
                    Positioned(
                      right: 16,
                      bottom: schermo * 0.5 + 14,
                      child: BottoneSegnala(onTap: () => mostraSegnala(context, segnalazioni)),
                    ),
                  // Senza percorso, andando: la velocità e il limite della
                  // strada, come in guida. Da fermi niente, la mappa è libera.
                  if (libero)
                    Positioned(
                      left: 16,
                      bottom: schermo * 0.5 + 14,
                      child: ListenableBuilder(
                        listenable: widget.posizione,
                        builder: (context, _) {
                          final v = widget.posizione.velocitaAdesso();
                          if (v < 5) return const SizedBox.shrink();
                          return Tachimetro(
                            key: const Key('tachimetro-senza-percorso'),
                            velocitaKmh: v,
                            limiteKmh: widget.posizione.limiteKmh,
                          );
                        },
                      ),
                    ),
                  Positioned.fill(
                    child: libero
                        ? PannelloPartenza(
                            luoghi: luoghi,
                            onCerca: _cerca,
                            onVai: _vai,
                            onPreferito: _preferito,
                            onNuovo: () => _imposta(TipoPreferito.altro),
                            onModificaPreferito: _modificaPreferito,
                            // La musica, come in Waze: in cima al pannello,
                            // larga quanto lui. Non copre la mappa né i tasti,
                            // e si sposta col pannello.
                            musica: switch (widget.casaInGuida) {
                              final c? when c.lettore != null => _MusicaNelPannello(
                                casa: c,
                                posizione: widget.posizione,
                              ),
                              _ => null,
                            },
                            schedaAuto: ListenableBuilder(
                              listenable: widget.posizione,
                              builder: (context, _) => SchedaAuto(
                                auto: widget.auto,
                                segnaposto: widget.posizione.segnaposto,
                                onApriAuto: () => _apri(
                                  LaTuaAuto(auto: widget.auto, posizione: widget.posizione, consumo: widget.consumo),
                                ),
                                onFonte: _fonteDatiAuto,
                                onFoto: _foto,
                                fotoCatalogo: widget.fotoAuto,
                              ),
                            ),
                          )
                        : SchedaViaggio(
                            gestore: viaggio,
                            onAvvia: _avvia,
                            soglia: _preferenze.minimoArrivo,
                            meteo: widget.meteo,
                            onCercaTappa: () => _scegli(titolo: 'Aggiungi una tappa'),
                            onPremium: widget.premium == null
                                ? null
                                : () =>
                                      _apri(SchermataPremium(premium: widget.premium!, perche: 'Le soste di ricarica')),
                            risparmio: widget.guida.risparmio,
                            onScriviBatteria: _scriviBatteria,
                            onConfiguraAuto: () => _apri(
                              LaTuaAuto(auto: widget.auto, posizione: widget.posizione, consumo: widget.consumo),
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A mappa libera, in cima al pannello di partenza: il mini-lettore, o da
/// fermi l'invito per il permesso (una volta). Con «Musica nel navigatore»
/// spenta, o senza un lettore aperto, niente.
class _MusicaNelPannello extends StatelessWidget {
  const _MusicaNelPannello({required this.casa, required this.posizione});

  final GestoreCasaInGuida casa;
  final GestorePosizione posizione;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([casa, posizione, ?casa.lettore]),
    builder: (context, _) {
      final v = posizione.velocitaAdesso();
      final Widget? musica = switch (casa.lettoreInGuida) {
        final l? when !l.permesso =>
          casa.invitoDaMostrare && v < 3 ? InvitoMusica(lettore: l, onVisto: casa.segnaInvitoVisto) : null,
        final l? => MiniLettore(lettore: l, inMovimento: v >= 3, dallaCasa: casa.musicaDiCasa),
        null => null,
      };
      if (musica == null) return const SizedBox.shrink();
      return Padding(padding: const EdgeInsets.only(bottom: 6), child: musica);
    },
  );
}

class _BottoneMappa extends StatelessWidget {
  const _BottoneMappa({super.key, required this.tooltip, required this.onPressed, required this.child});

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Vetro(
      forma: BoxShape.circle,
      onTap: onPressed,
      child: SizedBox.square(dimension: 60, child: Center(child: child)),
    ),
  );
}

/// In cima al menu: la tua auto, grande, da toccare per cambiarla.
class _TestaMenu extends StatelessWidget {
  const _TestaMenu({required this.auto, required this.onTap});

  final GestoreAuto auto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final t = tema.textTheme;
    final batteria = auto.elettrica ? auto.stato?.batteria : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: tema.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: tema.colorScheme.primary, borderRadius: BorderRadius.circular(16)),
                  child: Icon(
                    auto.elettrica ? Icons.electric_car_rounded : Icons.directions_car_rounded,
                    color: tema.colorScheme.onPrimary,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('La tua auto', style: t.labelLarge?.copyWith(color: tema.colorScheme.onPrimaryContainer)),
                      Text(
                        auto.elettrica ? auto.veicolo.nome : (auto.plugin ? 'Auto plug-in' : 'Auto termica'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleLarge?.copyWith(
                          color: tema.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (batteria != null)
                        Text(
                          '${batteria.round()}% di batteria',
                          style: t.bodyMedium?.copyWith(color: tema.colorScheme.onPrimaryContainer),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: tema.colorScheme.onPrimaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Un gruppo del menu: il titolo piccolo e le voci in una scheda sola.
class _GruppoMenu extends StatelessWidget {
  const _GruppoMenu({required this.titolo, required this.voci});

  final String titolo;
  final List<Widget> voci;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Text(
            titolo.toUpperCase(),
            style: tema.textTheme.labelMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Material(
          color: tema.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, v) in voci.indexed) ...[
                if (i > 0)
                  Divider(height: 1, indent: 64, color: tema.colorScheme.outlineVariant.withValues(alpha: 0.5)),
                v,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _VoceMenu extends StatelessWidget {
  const _VoceMenu({
    super.key,
    required this.icona,
    required this.colore,
    required this.titolo,
    required this.sotto,
    required this.onTap,
  });

  final IconData icona;
  final Color colore;
  final String titolo;
  final String sotto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: colore, borderRadius: BorderRadius.circular(11)),
        child: Icon(icona, color: Colors.white, size: 22),
      ),
      title: Text(titolo, style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Text(sotto, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Icon(Icons.chevron_right_rounded, color: tema.colorScheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}

/// Una voce del menu di GdANav che mette chi lo ospita.
class VoceOspite {
  const VoceOspite({required this.icona, required this.titolo, required this.sotto, required this.apri});

  final IconData icona;
  final String titolo;
  final String sotto;

  /// Cosa fa: chi ospita apre la sua schermata, col suo vestito.
  final VoidCallback apri;
}
