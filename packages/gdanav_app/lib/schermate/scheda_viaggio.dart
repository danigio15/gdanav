import 'package:flutter/material.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../componenti/anello_batteria.dart';
import '../componenti/grafico_batteria.dart';
import '../componenti/itinerario.dart';
import '../componenti/meteo_viaggio.dart';
import '../componenti/stato_colonnina.dart';
import '../componenti/ztl.dart';
import '../mappa/dati_viaggio.dart';
import '../stato/gestore_meteo.dart';
import '../stato/gestore_risparmio.dart';
import '../stato/gestore_viaggio.dart';
import '../tema.dart';
import 'dettaglio_colonnina.dart';
import 'opzioni_percorso.dart';

String durata(Duration d) {
  final ore = d.inHours, minuti = d.inMinutes % 60;
  if (ore == 0) return '$minuti min';
  return '$ore h ${minuti.toString().padLeft(2, '0')}';
}

String orario(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Il riquadro in basso: sta calcolando, il viaggio con le sue soste, o
/// cosa non va.
class SchedaViaggio extends StatelessWidget {
  const SchedaViaggio({
    super.key,
    required this.gestore,
    required this.onAvvia,
    this.soglia = 15,
    this.meteo,
    this.onCercaTappa,
    this.onPremium,
    this.risparmio,
    this.onScriviBatteria,
    this.onConfiguraAuto,
  });

  final GestoreViaggio gestore;

  /// Senza batteria: apre dove la si scrive a mano (e poi si riprova).
  /// `null`: niente tasto.
  final Future<void> Function()? onScriviBatteria;

  /// Senza auto elettrica: apre «La tua auto». `null`: niente tasto.
  final Future<void> Function()? onConfiguraAuto;

  /// I consumi delle strade fra cui scegliere, e quale risparmia energia.
  final GestoreRisparmio? risparmio;

  /// Apre la schermata Premium (le soste di ricarica); `null`: niente tasto.
  final VoidCallback? onPremium;

  /// Apre la ricerca per una tappa in più; `null`: niente tappe.
  final Future<Luogo?> Function()? onCercaTappa;

  /// Il meteo lungo la strada (Premium); `null` nelle prove.
  final GestoreMeteo? meteo;
  final VoidCallback onAvvia;
  final double soglia;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gestore,
      builder: (context, _) => switch (gestore.stato) {
        NessunViaggio() => const SizedBox.shrink(),
        Calcolo(:final destinazione, :final fase) => _Piccola(
          titolo: destinazione.nome,
          onChiudi: gestore.annulla,
          children: [
            Text(switch (fase) {
              FaseViaggio.percorso => 'Calcolo il percorso…',
              FaseViaggio.colonnine => 'Cerco le colonnine lungo la strada…',
              FaseViaggio.soste => 'Scelgo le soste…',
            }, key: const Key('fase-calcolo')),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: null, minHeight: 6),
            ),
            const SizedBox(height: 6),
            Text(
              'Passo ${fase.index + 1} di ${FaseViaggio.values.length}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        ErroreViaggio(:final senzaBatteria?, :final messaggio, :final destinazione) => _Piccola(
          titolo: destinazione?.nome ?? 'Viaggio',
          onChiudi: gestore.annulla,
          children: [
            _SenzaBatteria(
              perche: senzaBatteria,
              messaggio: messaggio,
              dettaglio: senzaBatteria == SenzaBatteria.batteriaIgnota ? gestore.auto.percheSenzaDati : null,
              onTermica: gestore.passaATermica,
              onScriviBatteria: onScriviBatteria,
              onConfiguraAuto: onConfiguraAuto,
              onRiprova: destinazione == null ? null : () => gestore.pianifica(destinazione),
            ),
          ],
        ),
        ErroreViaggio(:final messaggio, :final destinazione) => _Piccola(
          titolo: destinazione?.nome ?? 'Viaggio',
          onChiudi: gestore.annulla,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: ColoriGdanav.di(context).piena),
                const SizedBox(width: 12),
                Expanded(child: Text(messaggio)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                if (destinazione != null)
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => gestore.pianifica(destinazione),
                      child: const Text('Riprova'),
                    ),
                  ),
              ],
            ),
          ],
        ),
        final ViaggioPronto pronto => _Pronta(
          pronto: pronto,
          gestore: gestore,
          soglia: soglia,
          onAvvia: onAvvia,
          meteo: meteo,
          onCercaTappa: onCercaTappa,
          onPremium: onPremium,
          risparmio: risparmio,
        ),
      },
    );
  }
}

/// Le soste non si calcolano senza batteria. Prima chiedere di scriverla era
/// tutto, e senza un'auto elettrica configurata era un vicolo cieco: adesso
/// si propone anche l'auto termica, e quale tasto viene prima dipende dal
/// [perche].
class _SenzaBatteria extends StatelessWidget {
  const _SenzaBatteria({
    required this.perche,
    required this.messaggio,
    required this.onTermica,
    this.dettaglio,
    this.onScriviBatteria,
    this.onConfiguraAuto,
    this.onRiprova,
  });

  final SenzaBatteria perche;
  final String messaggio;

  /// Perché l'auto non dice la batteria, quando lo si sa.
  final String? dettaglio;
  final Future<void> Function() onTermica;
  final Future<void> Function()? onScriviBatteria;
  final Future<void> Function()? onConfiguraAuto;
  final VoidCallback? onRiprova;

  @override
  Widget build(BuildContext context) {
    final nessuna = perche == SenzaBatteria.nessunaElettrica;
    final t = Theme.of(context).textTheme;
    final termica = nessuna
        ? FilledButton.icon(
            key: const Key('usa-termica'),
            onPressed: onTermica,
            icon: const Icon(Icons.local_gas_station),
            label: const Text('Usa auto termica'),
          )
        : OutlinedButton.icon(
            key: const Key('usa-termica'),
            onPressed: onTermica,
            icon: const Icon(Icons.local_gas_station),
            label: const Text('Usa auto termica'),
          );
    final scrivi = switch (onScriviBatteria) {
      final f? when nessuna => TextButton.icon(
        key: const Key('scrivi-batteria'),
        onPressed: f,
        icon: const Icon(Icons.battery_unknown),
        label: const Text('Scrivi la batteria'),
      ),
      final f? => FilledButton.icon(
        key: const Key('scrivi-batteria'),
        onPressed: f,
        icon: const Icon(Icons.battery_unknown),
        label: const Text('Scrivi la batteria'),
      ),
      null => null,
    };
    final configura = switch (onConfiguraAuto) {
      final f? when nessuna => TextButton.icon(
        key: const Key('configura-auto'),
        onPressed: f,
        icon: const Icon(Icons.electric_car),
        label: const Text('Configura auto'),
      ),
      _ => null,
    };
    final riprova = switch (onRiprova) {
      final f? when !nessuna => TextButton(onPressed: f, child: const Text('Riprova')),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(nessuna ? Icons.electric_car_outlined : Icons.battery_unknown, color: ColoriGdanav.di(context).piena),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(messaggio, key: const Key('senza-batteria'), style: t.bodyLarge),
                  if (dettaglio case final d?) ...[
                    const SizedBox(height: 4),
                    Text(d, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Senza elettrica prima la termica; con l'elettrica prima la batteria.
        if (nessuna) ...[
          termica,
          if (configura != null || scrivi != null) ...[
            const SizedBox(height: 4),
            Wrap(alignment: WrapAlignment.center, children: [?configura, ?scrivi]),
          ],
        ] else ...[
          if (scrivi != null) ...[scrivi, const SizedBox(height: 8)],
          termica,
          if (riprova != null) ...[const SizedBox(height: 4), Center(child: riprova)],
        ],
      ],
    );
  }
}

class _Piccola extends StatelessWidget {
  const _Piccola({required this.titolo, required this.onChiudi, required this.children});

  final String titolo;
  final VoidCallback onChiudi;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: 8,
            shadowColor: Colors.black38,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 10, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(titolo, style: Theme.of(context).textTheme.titleLarge)),
                      IconButton(onPressed: onChiudi, icon: const Icon(Icons.close), tooltip: 'Chiudi'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pronta extends StatelessWidget {
  const _Pronta({
    required this.pronto,
    required this.gestore,
    required this.soglia,
    required this.onAvvia,
    this.meteo,
    this.onCercaTappa,
    this.onPremium,
    this.risparmio,
  });

  final Future<Luogo?> Function()? onCercaTappa;
  final VoidCallback? onPremium;
  final GestoreRisparmio? risparmio;

  final GestoreMeteo? meteo;
  final ViaggioPronto pronto;
  final GestoreViaggio gestore;
  final double soglia;
  final VoidCallback onAvvia;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    final v = pronto.viaggio;
    final piano = v.piano;
    final km = v.percorso.lunghezzaM / 1000;
    final soste = piano?.soste ?? const <Sosta>[];
    final idSoste = {for (final s in soste) s.colonnina.id};
    final altre = v.colonnine.where((c) => !idSoste.contains(c.id)).toList();

    // Le strade fra cui scegliere e le tappe: sotto «Avvia», come per tutti.
    final cerca = onCercaTappa;
    Future<void> aggiungiTappa() async {
      if (await cerca?.call() case final l?) await gestore.aggiungiTappa(l);
    }

    // Le ZTL e le aree pedonali: cosa fa il percorso, e la domanda del
    // permesso la prima volta che passerebbe da una ZTL attiva.
    // Il pedaggio, stimato con classe e tariffa delle opzioni. Si dice
    // «senza pedaggi» solo se un'altra strada li avrebbe.
    final tariffa = gestore.opzioni.tariffaPedaggio;
    final pedaggio = tariffa.stima(v.percorso);
    final altrePagano = pronto.scelte.any((p) => !tariffa.stima(p).senzaPedaggi);
    final rigaPedaggio = <Widget>[
      if (!pedaggio.senzaPedaggi || altrePagano)
        RigaPedaggio(
          costo: pedaggio,
          onTap: () => mostraOpzioniPercorso(context, gestore.opzioni, gestore.cambiaOpzioni),
        ),
    ];

    final ztl = <Widget>[
      if (v.percorso.ztl case final z? when !z.vuota) RigaZtl(ztl: z),
      DomandaZtl(percorso: v.percorso, onRisposta: gestore.rispondiZtl),
    ];

    final stradeETappe = <Widget>[
      if (pronto.scelte.length > 1) ...[
        const SizedBox(height: 18),
        Text('Strade', style: t.titleSmall),
        const SizedBox(height: 8),
        ScelteStrada(
          scelte: pronto.scelte,
          scelta: pronto.scelta,
          onScegli: gestore.scegli,
          consumo: switch (risparmio) {
            final r? => (p) => consumoStrada(p, r.stima),
            null => null,
          },
          unita: risparmio?.unita ?? 'kWh',
          // La batteria all'arrivo solo senza soste: con una sosta la strada
          // che consuma meno fa caricare di meno, non arrivare più carichi.
          arrivo: pronto.soloPercorso || (piano?.soste.isNotEmpty ?? true) ? null : piano?.batteriaArrivo,
          capacitaKwh: gestore.auto.veicolo.capacitaUtileKwh,
          minimoPercento: risparmio?.soglie.minimoPercento ?? 5,
          pedaggio: tariffa.stima,
        ),
      ],
      if (pronto.tappe.isNotEmpty) ...[
        const SizedBox(height: 18),
        Itinerario(
          destinazione: pronto.destinazione,
          tappe: pronto.tappe,
          onAggiungi: cerca == null ? null : aggiungiTappa,
          onTogli: gestore.togliTappa,
          onSposta: gestore.spostaTappa,
        ),
      ],
    ];

    return Align(
      alignment: Alignment.bottomCenter,
      /* Su un pieghevole aperto o un tablet il pannello non va da un bordo
       * all'altro: resta largo quanto un telefono, e la mappa si vede ai lati. */
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: DraggableScrollableSheet(
          initialChildSize: 0.46,
          minChildSize: 0.2,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.2, 0.46, 0.92],
          builder: (context, scorrimento) => Material(
            color: tema.colorScheme.surface,
            elevation: 12,
            shadowColor: Colors.black45,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: ListView(
              controller: scorrimento,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tema.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pronto.destinazione.nome,
                            style: t.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (pronto.destinazione.descrizione.isNotEmpty)
                            Text(
                              pronto.destinazione.descrizione,
                              style: t.bodyMedium?.copyWith(color: muto),
                              maxLines: 1,
                            ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: gestore.annulla,
                      icon: const Icon(Icons.close),
                      tooltip: 'Chiudi',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ActionChip(
                      key: const Key('opzioni-percorso'),
                      avatar: const Icon(Icons.tune, size: 18),
                      label: Text(gestore.opzioni.riassunto),
                      onPressed: () => mostraOpzioniPercorso(context, gestore.opzioni, gestore.cambiaOpzioni),
                    ),
                    if (cerca != null)
                      ActionChip(
                        key: const Key('aggiungi-tappa-chip'),
                        avatar: const Icon(Icons.add_location_alt_outlined, size: 18),
                        label: const Text('Tappa'),
                        onPressed: aggiungiTappa,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (pronto.soloPercorso) ...[
                  // Auto termica (o elettrica senza Premium): un navigatore
                  // normale, arrivo e via.
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Arrivo ',
                          style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w400),
                        ),
                        TextSpan(text: orario(pronto.arrivoAlle!), style: t.headlineSmall),
                      ],
                    ),
                  ),
                  Text(
                    '${durata(v.percorso.durata)} · ${km.round()} km',
                    key: const Key('durata-termica'),
                    style: t.titleMedium?.copyWith(color: muto),
                  ),
                  RigaTraffico(percorso: v.percorso),
                  ...rigaPedaggio,
                  ...ztl,
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onAvvia,
                      icon: const Icon(Icons.navigation),
                      label: const Text('Avvia'),
                    ),
                  ),
                  // Elettrica senza Premium: subito sotto «Avvia», che resta in vista.
                  if (pronto.senzaSoste) ...[
                    const SizedBox(height: 12),
                    AvvisoSosteConPremium(batteria: pronto.batteriaPartenza, onPremium: onPremium),
                  ],
                  ...stradeETappe,
                  // Il meteo lungo la strada è per tutti.
                  if (meteo case final m?) MeteoLungoLaStrada(meteo: m),
                ] else if (piano == null) ...[
                  Text('${km.round()} km', style: t.headlineSmall),
                  ...rigaPedaggio,
                  ...ztl,
                  const SizedBox(height: 6),
                  const Text(
                    'Con questa batteria non ci si arriva, e lungo la strada non ci sono colonnine adatte abbastanza vicine. '
                    'Prova ad abbassare la potenza minima nelle preferenze di ricarica.',
                  ),
                  ...stradeETappe,
                ] else ...[
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Arrivo ',
                          style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w400),
                        ),
                        TextSpan(text: orario(pronto.arrivoAlle!), style: t.headlineSmall),
                      ],
                    ),
                  ),
                  Text('${durata(piano.durata)} · ${km.round()} km', style: t.titleMedium?.copyWith(color: muto)),
                  RigaTraffico(percorso: v.percorso),
                  ...rigaPedaggio,
                  ...ztl,
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: onAvvia,
                      icon: const Icon(Icons.navigation),
                      label: const Text('Avvia'),
                    ),
                  ),
                  ...stradeETappe,
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _Dato(
                          icona: AnelloBatteria(batteria: piano.batteriaArrivo, dimensione: 30, spessore: 4),
                          valore: '${piano.batteriaArrivo.round()}%',
                          etichetta: "all'arrivo",
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Dato(
                          icona: Icon(Icons.ev_station, color: ColoriGdanav.di(context).libera),
                          valore: soste.isEmpty ? 'Nessuna' : durata(piano.ricarica),
                          etichetta: switch (soste.length) {
                            0 => 'sosta',
                            1 => '1 sosta',
                            final n => '$n soste',
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Dato(
                          icona: Icon(Icons.bolt, color: tema.colorScheme.primary),
                          // Con la virgola, come i kWh delle strade qui sopra.
                          valore:
                              '${piano.energiaKwh.toStringAsFixed(piano.energiaKwh < 10 ? 1 : 0).replaceAll('.', ',')} kWh',
                          etichetta: 'consumo',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text('Batteria lungo il viaggio', style: t.titleSmall),
                  const SizedBox(height: 8),
                  GraficoBatteria(piano: piano, soglia: soglia),
                  if (meteo case final m?) MeteoLungoLaStrada(meteo: m, condizioni: gestore.condizioni),
                  const SizedBox(height: 20),
                  Text(soste.isEmpty ? 'Soste' : 'Le soste', style: t.titleSmall),
                  const SizedBox(height: 8),
                  if (soste.isEmpty)
                    _Riga(
                      icona: Icon(Icons.check_circle, color: ColoriGdanav.di(context).libera),
                      testo: 'Ci arrivi senza fermarti.',
                    )
                  else
                    for (final (i, s) in soste.indexed)
                      _SchedaSosta(
                        numero: i + 1,
                        sosta: s,
                        onTap: () => mostraColonnina(context, gestore, s.colonnina.id),
                        // Solo se c'è fra cosa scegliere.
                        onCambia: gestore.alternative(s).length > 1
                            ? () => scegliSosta(context, gestore, i + 1, s)
                            : null,
                      ),
                ],
                if (altre.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Colonnine lungo la strada', style: t.titleSmall),
                  Text('Toccane una per fermarti lì.', style: t.bodySmall?.copyWith(color: muto)),
                  const SizedBox(height: 4),
                  for (final c in altre.take(12))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: coloreStato(context, statoDi(c.disponibilita)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      minLeadingWidth: 12,
                      title: Text(c.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${(c.distanzaM / 1000).round()} km · ${c.potenzaKw.round()} kW · ${testoDisponibilita(c.disponibilita)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => mostraColonnina(context, gestore, c.id),
                    ),
                ],
                const SizedBox(height: 16),
                Text(
                  pronto.soloPercorso
                      ? 'Mappa: © OpenFreeMap © OpenStreetMap contributors'
                      : 'Colonnine: © OpenStreetMap contributors, © Open Charge Map contributors, ${Pun.attribuzione} · '
                            'Mappa: © OpenFreeMap © OpenStreetMap contributors',
                  style: t.bodySmall?.copyWith(color: muto),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.icona, required this.valore, required this.etichetta});

  final Widget icona;
  final String valore;
  final String etichetta;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 30,
              child: Align(alignment: Alignment.centerLeft, child: icona),
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(valore, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
            Text(etichetta, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _Riga extends StatelessWidget {
  const _Riga({required this.icona, required this.testo});
  final Widget icona;
  final String testo;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          icona,
          const SizedBox(width: 12),
          Expanded(child: Text(testo)),
        ],
      ),
    ),
  );
}

/// «Cambia sosta»: le colonnine attorno a una sosta del piano a cui si
/// arriva, con la batteria all'arrivo; toccandone una ci si ferma lì e il
/// viaggio si ricalcola. «Nel calcolo percorso mi deve far scegliere a me
/// l'autogrill per la sosta.»
Future<void> scegliSosta(BuildContext context, GestoreViaggio gestore, int numero, Sosta sosta) async {
  final scelte = gestore.alternative(sosta);
  final scelta = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ScegliSosta(numero: numero, scelte: scelte),
  );
  if (scelta != null) await gestore.cambiaSosta(sosta.colonnina.id, scelta);
}

class _ScegliSosta extends StatelessWidget {
  const _ScegliSosta({required this.numero, required this.scelte});

  final int numero;
  final List<AlternativaSosta> scelte;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          children: [
            Text('Dove ti fermi? · sosta $numero', style: t.titleLarge),
            Text('Scegli tu la colonnina: le soste dopo si ricalcolano.', style: t.bodyMedium?.copyWith(color: muto)),
            const SizedBox(height: 8),
            for (final a in scelte)
              ListTile(
                key: Key('scelta-sosta-${a.colonnina.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  a.programmata ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: a.programmata ? tema.colorScheme.primary : muto,
                ),
                title: Text(a.colonnina.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(rigaAlternativa(a)),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${a.batteriaArrivo.round()}%', style: t.titleMedium),
                    Text("all'arrivo", style: t.labelSmall?.copyWith(color: muto)),
                  ],
                ),
                onTap: () => Navigator.of(context).pop(a.programmata ? null : a.colonnina.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _SchedaSosta extends StatelessWidget {
  const _SchedaSosta({required this.numero, required this.sosta, required this.onTap, this.onCambia});

  final int numero;
  final Sosta sosta;
  final VoidCallback onTap;

  /// «Cambia sosta»; `null` se lì attorno non ce ne sono altre.
  final VoidCallback? onCambia;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = sosta.colonnina;
    final colore = coloreStato(context, statoDi(c.disponibilita));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: colore,
                  child: Text(
                    '$numero',
                    style: t.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.nome, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        'Al km ${(c.distanzaM / 1000).round()} · ricarichi dal ${sosta.batteriaArrivo.round()}% '
                        'al ${sosta.batteriaPartenza.round()}% in ${durata(sosta.ricarica)}',
                        style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          BadgePotenza(c.potenzaKw),
                          BadgeDisponibilita(c.disponibilita),
                          if (c.obbligata)
                            Chip(
                              label: const Text('Scelta da te'),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              labelStyle: t.labelMedium,
                            ),
                        ],
                      ),
                      if (onCambia != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: Key('cambia-sosta-$numero'),
                            onPressed: onCambia,
                            icon: const Icon(Icons.swap_horiz),
                            label: const Text('Cambia sosta'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Elettrica senza Premium: il percorso c'è, le soste di ricarica no. Lo dice
/// chiaro, con il tasto per Premium.
class AvvisoSosteConPremium extends StatelessWidget {
  const AvvisoSosteConPremium({super.key, required this.batteria, this.onPremium});

  /// La batteria scritta a mano alla partenza (0: non scritta).
  final double batteria;
  final VoidCallback? onPremium;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final t = tema.textTheme;
    final s = tema.colorScheme;
    return Container(
      key: const Key('soste-con-premium'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: s.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.ev_station, color: s.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Le soste di ricarica sono con Premium',
                      style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      batteria > 0
                          ? 'Parti col ${batteria.round()}% scritto a mano: GdANav ti porta a destinazione, '
                                'ma non sceglie dove fermarti a caricare.'
                          : 'GdANav ti porta a destinazione, ma non sceglie dove fermarti a caricare.',
                      style: t.bodySmall?.copyWith(color: s.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (onPremium != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('apri-premium-soste'),
                onPressed: onPremium,
                icon: const Icon(Icons.workspace_premium, size: 18),
                label: const Text('Scopri Premium'),
              ),
            ),
        ],
      ),
    );
  }
}
