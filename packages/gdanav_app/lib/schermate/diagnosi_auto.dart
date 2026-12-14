import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../stato/sensori_di_marcia.dart';
import '../stato/strade_osm.dart';
import '../tema.dart';

const _canale = MethodChannel('gdanav/diagnosi');

/// «Android Auto» nel menu: cosa vede il telefono, e cosa fare se GdANav
/// non compare sull'auto. Su iPhone, «CarPlay»: cosa controllare.
Future<void> mostraDiagnosiAuto(BuildContext context) async {
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (contesto) => const SafeArea(child: AiutoCarPlay()),
    );
    return;
  }
  Map<Object?, Object?>? dati;
  try {
    dati = await _canale.invokeMethod<Map<Object?, Object?>>('androidAuto');
  } catch (_) {
    dati = null;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (contesto) => SafeArea(child: DiagnosiAuto(dati: dati)),
  );
}

class DiagnosiAuto extends StatelessWidget {
  const DiagnosiAuto({super.key, required this.dati});

  /// `null` dove il controllo non si può fare (iPhone, prove).
  final Map<Object?, Object?>? dati;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = dati;
    Widget voce(String titolo, bool? ok, String dettaglio) => ListTile(
      dense: true,
      leading: Icon(
        ok == null ? Icons.help_outline : (ok ? Icons.check_circle : Icons.cancel),
        color: ok == null
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : (ok ? ColoriGdanav.di(context).libera : ColoriGdanav.di(context).guasta),
      ),
      title: Text(titolo),
      subtitle: Text(dettaglio),
    );
    final versione = d?['androidAuto'] as String?;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('Android Auto', style: t.titleLarge),
          ),
          if (d == null)
            voce('Controllo non disponibile', null, 'Su questo telefono non si può leggere.')
          else ...[
            voce(
              'Servizio per l\'auto',
              d['servizio'] == true && d['navigazione'] == true && d['descrittore'] == true,
              d['servizio'] == true ? 'Registrato come app di navigazione' : 'Non registrato: reinstalla l\'app',
            ),
            voce(
              'Android Auto sul telefono',
              versione != null,
              versione == null ? 'Non trovato: installalo dal Play Store' : 'Versione $versione',
            ),
            voce('Installata da', null, (d['installatore'] as String?) ?? 'file APK (fuori dal Play Store)'),
            voce('Telefono', null, '${d['telefono']} · Android ${d['android']}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('Il traffico sull\'auto', style: t.titleMedium),
            ),
            for (final (titolo, ok, dettaglio) in vociTraffico(d['traffico'])) voce(titolo, ok, dettaglio),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('Il calore in guida', style: t.titleMedium),
            ),
            for (final (titolo, ok, dettaglio) in vociCalore(switch (d['traffico']) {
              final Map m => m['calore'],
              _ => null,
            }))
              voce(titolo, ok, dettaglio),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text('La freccia: frenate e ripartenze', style: t.titleMedium),
          ),
          for (final (titolo, ok, dettaglio) in vociFreccia(SensoriDiMarcia.attuale)) voce(titolo, ok, dettaglio),
          const DiarioDeiSensi(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text('Se GdANav non compare sull\'auto', style: t.titleMedium),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(
              '1. Impostazioni di Android Auto → in fondo tocca 10 volte «Versione».\n'
              '2. Menu ⋮ → Impostazioni sviluppatore → attiva «Origini sconosciute».\n'
              '3. Impostazioni del telefono → App → Android Auto → Arresto forzato.\n'
              '4. Scollega e ricollega il telefono all\'auto.\n'
              '5. Impostazioni di Android Auto → «Personalizza avvio app»: GdANav deve esserci.',
            ),
          ),
        ],
      ),
    );
  }
}

/// Da dove la freccia sa le frenate quando succedono: la velocità del
/// cruscotto (se l'auto la dice ad Android Auto) e l'accelerometro del
/// telefono (tarato guidando). «Quando mi fermo la freccia va avanti»: qui
/// si vede se la freccia ha l'una o l'altra, o solo il GPS in ritardo.
List<(String, bool?, String)> vociFreccia(SensoriDiMarcia? s, {DateTime? ora}) {
  if (s == null) return [('Non disponibile', null, 'In questa modalità i sensori non si usano.')];
  final adesso = ora ?? DateTime.now();
  final prima = s.primaCruscotto, ultima = s.ultimaCruscotto;
  final String cruscotto;
  bool? okCruscotto;
  if (s.lettureCruscotto == 0 || prima == null || ultima == null) {
    cruscotto = 'Non arriva: l\'auto non la dice ad Android Auto (si usa il GPS del telefono).';
    okCruscotto = false;
  } else {
    final secondi = ultima.difference(prima).inMilliseconds / 1000;
    final alSecondo = secondi > 0 ? (s.lettureCruscotto - 1) / secondi : 0.0;
    final eta = adesso.difference(ultima).inSeconds;
    cruscotto =
        'Arriva: ${alSecondo.toStringAsFixed(1).replaceAll('.', ',')} volte al secondo'
        '${eta > 5 ? ', l\'ultima ${eta}s fa' : ''}.';
    okCruscotto = alSecondo >= 1;
  }
  final a = s.stima;
  final String accelerometro;
  bool? okAccelerometro;
  if (!s.accelerometroSentito) {
    accelerometro = 'Non ancora sentito: avvia una guida.';
  } else if (!a.tarata) {
    accelerometro = 'Si sta tarando: qualche frenata e ripartenza col telefono fermo nel supporto.';
  } else {
    final r = a.ritardoGpsMisurato;
    accelerometro =
        'Tarato (${(a.qualita * 100).round()}%)'
        '${a.ripresa ? ' · dal viaggio di prima' : ''}'
        '${r == null ? '' : ' · GPS in ritardo di ${(r.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s'}.';
    okAccelerometro = true;
  }
  return [
    ('Velocità dell\'auto', okCruscotto, cruscotto),
    ('Accelerometro del telefono', okAccelerometro, accelerometro),
  ];
}

/// Cosa ha visto del traffico la mappa dell'auto nell'ultimo viaggio
/// (`DiagnosiTraffico.kt`): se lo strato c'è, quanti riquadri di TomTom sono
/// arrivati e quanti no, quante code c'erano sullo schermo. «Sul telefono il
/// traffico si vede, su Android Auto no»: qui si capisce se i riquadri non
/// arrivano o se sullo schermo non c'era niente da disegnare.
List<(String, bool?, String)> vociTraffico(Object? dati) {
  if (dati is! Map || dati.isEmpty) {
    return [('Non ancora visto', null, 'Apri GdANav sull\'auto e guida qualche minuto, poi torna qui.')];
  }
  int n(String k) => (dati[k] as num?)?.toInt() ?? 0;
  final arrivati = n('arrivati'), errori = n('errori'), massimo = n('massimo'), inizio = n('inizio');
  final ultimo = dati['ultimo_errore'] as String?;
  return [
    if (inizio > 0) ('Ultimo viaggio', null, 'Dalle ${_ora(DateTime.fromMillisecondsSinceEpoch(inizio))}'),
    switch (dati['strato']) {
      true => ('Strato del traffico', true, 'C\'è nella mappa dell\'auto'),
      false => ('Strato del traffico', false, 'Non c\'è: l\'app è senza la chiave TomTom'),
      _ => ('Strato del traffico', null, 'La mappa dell\'auto non si è ancora caricata'),
    },
    (
      'Riquadri da TomTom',
      errori > 0 ? false : (arrivati > 0 ? true : null),
      [
            '$arrivati arrivati',
            if (errori > 0) '$errori con errore',
            if (arrivati == 0 && errori == 0) 'nessuno chiesto ancora',
          ].join(', ') +
          (ultimo != null && errori > 0 ? '\nUltimo errore: $ultimo' : ''),
    ),
    if (massimo > 0)
      (
        'Code sullo schermo',
        true,
        'Fino a $massimo tratti insieme; all\'ultimo controllo ${n('tratti')}, '
            'zoom ${((dati['zoom'] as num?) ?? 0).toStringAsFixed(1)}',
      )
    else if (arrivati > 0)
      (
        'Code sullo schermo',
        null,
        'I riquadri sono arrivati, ma dove sei passato non c\'era traffico da disegnare. '
            'Col tasto «−» sull\'auto si vedono più strade.',
      ),
    ...vociScena3d(dati['scena3d']),
  ];
}

/// La scena 3D sull'auto nell'ultimo viaggio (`DiagnosiTraffico.scena3d`): in
/// che processo girava, quanti pixel fa un punto della pagina, la superficie
/// e le aree che Android Auto ha lasciato libere, lo zoom scelto coi tasti.
///
/// «Schermo a metà, piccolo, non è centrata la navigazione; zoom in e zoom
/// out non va»: sull'auto non si vede perché. Qui sì, e basta una foto di
/// questa scheda per saperlo.
List<(String, bool?, String)> vociScena3d(Object? testo) {
  if (testo is! String || testo.isEmpty) return const [];
  final Object? letto;
  try {
    letto = jsonDecode(testo);
  } on FormatException {
    return const [];
  }
  if (letto is! Map) return const [];
  final Map j = letto;
  double? n(String k) => (j[k] as num?)?.toDouble();
  String uno(double? v) => v == null ? '?' : v.toStringAsFixed(2).replaceAll('.', ',');
  final dove = switch (j['dove']) {
    'processo' => 'nel suo processo',
    'app' => 'dentro l\'app',
    _ => 'spenta',
  };
  final zoom = n('zoom') ?? 0;
  final guasto = j['guasto'] as String?;
  final quando = (j['quando'] as num?)?.toInt() ?? 0;
  return [
    (
      'Scena 3D sull\'auto',
      j['dove'] == 'spenta' ? null : true,
      [
        'Girava $dove; aperta ${(j['aperte'] as num?)?.toInt() ?? 0} volte.',
        'Un punto della pagina: ${uno(n('scala'))} pixel (l\'auto ne dichiara ${uno(n('densita'))}).',
        'Superficie ${(j['larghezza'] as num?)?.toInt() ?? 0}×${(j['altezza'] as num?)?.toInt() ?? 0}; '
            'libera ${j['visibile'] ?? 'tutta'}; stabile ${j['stabile'] ?? 'tutta'}.',
        'Margini detti alla scena: sopra ${n('sopra')?.round() ?? 0}, sinistra ${n('sinistra')?.round() ?? 0}, '
            'destra ${n('destra')?.round() ?? 0} punti.',
        'Zoom scelto coi tasti: ${zoom >= 0 ? '+' : '−'}${uno(zoom.abs())} livelli.',
        if (guasto != null && guasto.isNotEmpty) 'Ultimo guasto della scena nel suo processo: $guasto.',
        if (quando > 0) 'Alle ${_ora(DateTime.fromMillisecondsSinceEpoch(quando))}.',
      ].join('\n'),
    ),
  ];
}

/// Quanto scaldava il telefono e quanti fotogrammi faceva davvero la scena
/// 3D sull'auto nell'ultimo viaggio (`DiagnosiCalore.kt`): lo stato termico
/// di Android, il margine prima della frenata, i gradi della batteria, per
/// quanto la scena si è alleggerita, i fotogrammi al secondo in marcia e da
/// fermi.
///
/// «Il telefono si surriscalda»: da fuori non si vede né quanto caldo sente
/// Android né quanto disegna la scena. Qui sì, e basta una foto di questa
/// scheda per saperlo.
List<(String, bool?, String)> vociCalore(Object? testo) {
  const niente = [('Non ancora misurato', null, 'Guida qualche minuto con la mappa 3D sull\'auto, poi torna qui.')];
  if (testo is! String || testo.isEmpty) return niente;
  final Object? letto;
  try {
    letto = jsonDecode(testo);
  } on FormatException {
    return niente;
  }
  if (letto is! Map || letto.isEmpty) return niente;
  final Map j = letto;
  double? n(String k, [Map? da]) => ((da ?? j)[k] as num?)?.toDouble();
  int i(String k, [Map? da]) => ((da ?? j)[k] as num?)?.toInt() ?? 0;
  String v(double? x, [int cifre = 1]) => x == null ? '?' : x.toStringAsFixed(cifre).replaceAll('.', ',');
  String durata(int secondi) => secondi < 90 ? '$secondi s' : '${(secondi / 60).round()} min';
  String stato(int? s) => switch (s) {
    null => '?',
    0 => 'normale',
    1 => 'tiepido',
    2 => 'caldo',
    3 => 'molto caldo',
    4 => 'critico',
    _ => 'emergenza',
  };

  final statoMassimo = (j['stato_massimo'] as num?)?.toInt();
  final margineMassimo = n('margine_massimo');
  final batteriaMassima = n('batteria_massima');
  final cariche = i('cariche');
  final carica = [
    if (cariche & 4 != 0) 'senza fili',
    if (cariche & 2 != 0) 'USB',
    if (cariche & 1 != 0) 'presa',
    if (cariche & 8 != 0) 'base',
  ];
  final inizio = i('inizio'), quando = i('quando');
  final calore = [
    if (inizio > 0 && quando > 0)
      'Dalle ${_ora(DateTime.fromMillisecondsSinceEpoch(inizio))} alle ${_ora(DateTime.fromMillisecondsSinceEpoch(quando))}.',
    statoMassimo == null
        ? 'Android non dice lo stato termico (serve Android 10).'
        : 'Android: al massimo «${stato(statoMassimo)}», all\'ultimo «${stato((j['stato'] as num?)?.toInt())}».',
    if (margineMassimo != null)
      'Margine prima della frenata: fino a ${v(margineMassimo, 2)}, all\'ultimo ${v(n('margine'), 2)} '
          '(a 1 Android frena; la scena si alleggerisce da 0,85).',
    if (batteriaMassima != null)
      'Batteria: da ${v(n('batteria_prima'))} fino a ${v(batteriaMassima)} °C, all\'ultimo ${v(n('batteria'))} °C; '
          '${carica.isEmpty ? 'non in carica' : 'in carica (${carica.join(', ')})'}.',
  ];

  final livelli = [for (final s in (j['secondi_al_livello'] as List?) ?? const []) (s as num?)?.toInt() ?? 0];
  int livello(int l) => l < livelli.length ? livelli[l] : 0;
  final alleggerita = livello(1) + livello(2) + livello(3);
  final scena = [
    'Piena per ${durata(livello(0))}; alleggerita di uno per ${durata(livello(1))}, '
        'di due per ${durata(livello(2))}, al minimo per ${durata(livello(3))}.',
    if (i('secondi_in_uso') > 0) 'Col telefono in uso (vale almeno uno) per ${durata(i('secondi_in_uso'))}.',
    if (i('secondi_nascosta') > 0) 'Con un\'altra app sullo schermo dell\'auto per ${durata(i('secondi_nascosta'))}.',
  ];

  final inMarcia = n('fps_in_marcia'), voluti = n('fps_voluti'), daFermi = n('fps_da_fermi');
  final fotogrammi = [
    inMarcia == null
        ? 'In marcia: ancora troppo poco per dirlo.'
        : 'In marcia ${v(inMarcia)} al secondo'
              '${voluti == null ? '' : ' (ne voleva ${v(voluti)})'}'
              '${n('fps_piu_lento') == null ? '' : '; il quarto di minuto più lento ${v(n('fps_piu_lento'))}'}'
              ', su ${durata(i('secondi_in_marcia'))}.',
    if (daFermi != null) 'Da fermi ${v(daFermi)} al secondo, su ${durata(i('secondi_da_fermi'))}.',
    'Disegno ${v(n('ms_disegno'))} ms; ${i('larghezza')}×${i('altezza')} pixel; '
        '${(i('triangoli') / 1000).round()} mila triangoli.',
  ];

  // Gli ultimi pezzi del viaggio (cinque minuti l'uno): un'ora e mezza.
  final pezzi = [
    for (final p in (j['pezzi'] as List?) ?? const [])
      if (p is Map) p,
  ];
  final storia = [
    for (final p in pezzi.length > 18 ? pezzi.sublist(pezzi.length - 18) : pezzi)
      [
        '+${i('minuto', p)} min',
        if (p['stato'] != null) stato((p['stato'] as num).toInt()),
        if (p['margine'] != null) 'margine ${v(n('margine', p), 2)}',
        if (p['batteria'] != null) '${v(n('batteria', p))} °C',
        'livello ${i('livello', p)}',
        if (p['fps'] != null) '${v(n('fps', p))} al secondo',
      ].join(' · '),
  ];

  return [
    ('Calore del telefono', statoMassimo == null ? null : statoMassimo <= 1, calore.join('\n')),
    ('Scena 3D alleggerita', livelli.isEmpty ? null : alleggerita == 0, scena.join('\n')),
    (
      'Fotogrammi della scena',
      inMarcia == null || voluti == null ? null : inMarcia >= voluti * 0.8,
      fotogrammi.join('\n'),
    ),
    if (storia.isNotEmpty) ('Lungo il viaggio', null, storia.join('\n')),
  ];
}

String _ora(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} del ${d.day}/${d.month}';

/// Su iPhone non c'è niente da leggere: CarPlay mostra GdANav da sé, se il
/// telefono è collegato e l'app è consentita.
class AiutoCarPlay extends StatelessWidget {
  const AiutoCarPlay({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CarPlay', style: t.titleLarge),
          const SizedBox(height: 12),
          Text('Se GdANav non compare sull\'auto', style: t.titleMedium),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              '1. Impostazioni dell\'iPhone → Generali → CarPlay: l\'auto deve esserci.\n'
              '2. Tocca l\'auto → Personalizza: GdANav deve essere fra le app mostrate.\n'
              '3. Impostazioni → Tempo di utilizzo → Restrizioni: CarPlay non deve essere bloccato.\n'
              '4. Impostazioni → GdANav → Posizione: «Sempre», così la guida continua con lo schermo del telefono spento.\n'
              '5. Scollega e ricollega l\'iPhone all\'auto.',
            ),
          ),
          const DiarioDeiSensi(),
        ],
      ),
    );
  }
}

/// Gli ultimi controlli dei sensi unici («mai contromano»): se le strade vere
/// sono arrivate, cosa si è guardato e cosa si è corretto.
class DiarioDeiSensi extends StatelessWidget {
  const DiarioDeiSensi({super.key, this.voci});

  /// Di solito il diario di questo telefono; le prove ne passano uno.
  final List<String>? voci;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final righe = voci ?? diarioSensi.voci;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('I sensi unici', style: t.titleMedium),
          const SizedBox(height: 4),
          Text(
            righe.isEmpty ? 'Ancora nessun controllo: si fanno in guida.' : righe.join('\n'),
            key: const Key('diario-sensi'),
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}
