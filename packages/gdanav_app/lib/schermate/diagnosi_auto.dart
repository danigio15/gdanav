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
