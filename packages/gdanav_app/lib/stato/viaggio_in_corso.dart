import 'dart:convert';

import 'package:gdanav_core/gdanav_core.dart';

/// Il viaggio che si sta facendo, come si salva sul telefono.
///
/// Dal campo: «se mi fermo all'autogrill scompare il percorso alla
/// ripartenza, e anche il pedaggio». Spenta l'auto il viaggio resta in sosta
/// (`GestoreGuida.inSosta`); ma una sosta dura, il telefono è in tasca, e
/// Android può chiudere l'app: riaperta, non c'era più niente. Con questo si
/// ritrova la meta con le sue tappe e le soste scelte, e quello che il
/// viaggio ha già contato — strada fatta, pedaggio pagato, ricariche — così
/// il riepilogo dell'arrivo è quello di tutto il viaggio.
class ViaggioInCorso {
  const ViaggioInCorso({
    required this.destinazione,
    required this.partitoAlle,
    required this.salvatoAlle,
    this.tappe = const [],
    this.distributore,
    this.obbligate = const [],
    this.metri = 0,
    this.euroPedaggio = 0,
    this.pedaggioStimato = false,
    this.batteriaInizio,
    this.batteria,
    this.ricariche = const [],
    this.daChiedere,
    this.kmMisurati = 0,
    this.whMisurati = 0,
    this.inSosta = false,
    this.massimaKmh,
    this.secondiInMoto = 0,
  });

  final Luogo destinazione;

  /// Dove si passa prima della meta, in ordine; e il distributore, se c'è.
  final List<Luogo> tappe;
  final Luogo? distributore;

  /// Le colonnine dove si è scelto di fermarsi.
  final List<String> obbligate;
  final DateTime partitoAlle, salvatoAlle;

  /// La strada fatta e il pedaggio pagato fin qui.
  final double metri, euroPedaggio;
  final bool pedaggioStimato;

  /// La batteria alla partenza, e l'ultima che ha detto l'auto: se alla
  /// ripresa è più alta, in sosta si è ricaricato.
  final double? batteriaInizio, batteria;
  final List<RicaricaInViaggio> ricariche;
  final int? daChiedere;
  final double kmMisurati, whMisurati;

  /// Salvato in sosta (auto spenta), non in marcia.
  final bool inSosta;

  /// Le statistiche del viaggio: la velocità più alta vista fin qui, e i
  /// secondi passati in movimento (la media si fa su quelli). Dopo una sosta
  /// non ripartono da zero.
  final double? massimaKmh;
  final int secondiInMoto;

  /// Per quanto si ritrova un viaggio lasciato in sosta: una ricarica, un
  /// pranzo. Dopo è un altro giorno.
  static const dopoUnaSosta = Duration(hours: 6);

  /// E uno lasciato in marcia (l'app chiusa da Android, o da chi guida): solo
  /// se è appena successo.
  static const inMarcia = Duration(minutes: 15);

  /// Più vicino di così alla meta non si riprende: si è arrivati.
  static const arrivatiEntroM = 300.0;

  /// Si riprende adesso ([ora]), da [qui] se si sa dove si è?
  bool vale(DateTime ora, {Punto? qui}) {
    final passato = ora.difference(salvatoAlle);
    if (passato.isNegative || passato > (inSosta ? dopoUnaSosta : inMarcia)) return false;
    return qui == null || distanzaM(qui, destinazione.posizione) > arrivatiEntroM;
  }

  String aJson() => jsonEncode({
    'destinazione': _luogo(destinazione),
    'tappe': [for (final t in tappe) _luogo(t)],
    'distributore': ?(distributore == null ? null : _luogo(distributore!)),
    'obbligate': obbligate,
    'partito': partitoAlle.toIso8601String(),
    'salvato': salvatoAlle.toIso8601String(),
    'metri': metri,
    'pedaggio': euroPedaggio,
    'pedaggio_stimato': pedaggioStimato,
    'batteria_inizio': ?batteriaInizio,
    'batteria': ?batteria,
    'ricariche': [
      for (final r in ricariche) {'dove': r.dove, 'kwh': r.kwh, 'stima': ?r.euroStimati, 'pagati': ?r.euroPagati},
    ],
    'da_chiedere': ?daChiedere,
    'km_misurati': kmMisurati,
    'wh_misurati': whMisurati,
    'in_sosta': inSosta,
    'massima': ?massimaKmh,
    'in_moto': secondiInMoto,
  });

  /// `null` se non c'è, o non si legge: un viaggio salvato male non si riprende.
  static ViaggioInCorso? daJson(String? testo) {
    if (testo == null || testo.isEmpty) return null;
    try {
      final j = jsonDecode(testo);
      if (j is! Map) return null;
      final meta = _daLuogo(j['destinazione']);
      final partito = DateTime.tryParse('${j['partito']}'), salvato = DateTime.tryParse('${j['salvato']}');
      if (meta == null || partito == null || salvato == null) return null;
      final ricariche = [
        for (final r in j['ricariche'] as List? ?? const [])
          if (r is Map && r['kwh'] is num)
            RicaricaInViaggio(
              dove: '${r['dove'] ?? ''}',
              kwh: (r['kwh'] as num).toDouble(),
              euroStimati: (r['stima'] as num?)?.toDouble(),
              euroPagati: (r['pagati'] as num?)?.toDouble(),
            ),
      ];
      final chiedi = (j['da_chiedere'] as num?)?.toInt();
      return ViaggioInCorso(
        destinazione: meta,
        tappe: [for (final t in j['tappe'] as List? ?? const []) ?_daLuogo(t)],
        distributore: _daLuogo(j['distributore']),
        obbligate: [
          for (final id in j['obbligate'] as List? ?? const [])
            if (id is String) id,
        ],
        partitoAlle: partito,
        salvatoAlle: salvato,
        metri: (j['metri'] as num?)?.toDouble() ?? 0,
        euroPedaggio: (j['pedaggio'] as num?)?.toDouble() ?? 0,
        pedaggioStimato: j['pedaggio_stimato'] == true,
        batteriaInizio: (j['batteria_inizio'] as num?)?.toDouble(),
        batteria: (j['batteria'] as num?)?.toDouble(),
        ricariche: ricariche,
        daChiedere: chiedi != null && chiedi >= 0 && chiedi < ricariche.length ? chiedi : null,
        kmMisurati: (j['km_misurati'] as num?)?.toDouble() ?? 0,
        whMisurati: (j['wh_misurati'] as num?)?.toDouble() ?? 0,
        inSosta: j['in_sosta'] == true,
        massimaKmh: (j['massima'] as num?)?.toDouble(),
        secondiInMoto: (j['in_moto'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> _luogo(Luogo l) => {
    'nome': l.nome,
    'descrizione': l.descrizione,
    'lat': l.posizione.lat,
    'lon': l.posizione.lon,
  };

  static Luogo? _daLuogo(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lon = j['lon'];
    if (lat is! num || lon is! num || !lat.isFinite || !lon.isFinite) return null;
    return Luogo(
      nome: '${j['nome'] ?? ''}',
      descrizione: '${j['descrizione'] ?? ''}',
      posizione: Punto(lat.toDouble(), lon.toDouble()),
    );
  }
}
