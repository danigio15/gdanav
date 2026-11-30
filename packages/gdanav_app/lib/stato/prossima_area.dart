import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../risorse.dart';
import 'gestore_guida.dart';

/// La prossima area di servizio (o di sosta) sul percorso, mentre si guida
/// in autostrada o in superstrada: una riga sobria in guida, e la stessa
/// sull'auto. Una per guida, condivisa fra il telefono e lo schermo
/// dell'auto, come gli avvisi della strada.
///
/// Le aree vengono dall'archivio dentro l'app ([archivioAree]); quelle
/// lungo il percorso si cercano una volta per percorso, e a ogni passo si
/// guarda solo quale è la prossima.
class ProssimaArea extends ChangeNotifier {
  ProssimaArea._(this.guida, this._archivio) {
    guida.addListener(_aggiorna);
  }

  static final _perGuida = Expando<ProssimaArea>();

  /// Quella della [guida]; la prima volta con l'[archivio] dato (di suo
  /// quello dentro l'app).
  static ProssimaArea di(GestoreGuida guida, {Future<ArchivioAree>? archivio}) =>
      _perGuida[guida] ??= ProssimaArea._(guida, archivio ?? archivioAree());

  final GestoreGuida guida;
  final Future<ArchivioAree> _archivio;

  /// Fin dove si guarda: oltre, «la prossima» non serve a decidere niente.
  static const entroM = 80000.0;

  /// Lasciata la strada veloce (un cantiere a 90, un tratto lento), la riga
  /// resta ancora per tanto: non va e viene.
  static const resta = 3000.0;

  /// La prossima, se si è su una strada a carreggiate separate e ce n'è una
  /// entro [entroM]; e quanti metri mancano.
  AreaSulPercorso? prossima;
  double metri = 0;

  ArchivioAree? _letto;
  List<Punto>? _punti;
  List<AreaSulPercorso> _lungo = const [];
  double? _veloceFinoA;

  void _aggiorna() {
    final a = guida.attiva ? guida.avanzamento : null, punti = guida.pronto?.viaggio.percorso.punti;
    AreaSulPercorso? nuova;
    var m = 0.0;
    if (a != null && punti != null) {
      if (!identical(punti, _punti)) {
        _punti = punti;
        _lungo = const [];
        _veloceFinoA = null;
        _cerca(punti);
      }
      if (aCarreggiateSeparate(limiteKmh: a.limiteKmh, velocitaStradaKmh: a.velocitaStradaKmh)) {
        _veloceFinoA = a.percorsiM + resta;
      }
      if (a.percorsiM <= (_veloceFinoA ?? -1)) {
        nuova = prossimaArea(_lungo, a.percorsiM, entroM: entroM);
        if (nuova != null) m = nuova.metri - a.percorsiM;
      }
    }
    // Si ridisegna solo quando cambia quello che si legge: l'area, o i km
    // (al decimo).
    if (nuova?.area.id != prossima?.area.id || (m / 100).round() != (metri / 100).round()) {
      prossima = nuova;
      metri = m;
      notifyListeners();
    }
  }

  /// Le aree lungo il percorso, quando l'archivio è pronto.
  void _cerca(List<Punto> punti) {
    void conLArchivio(ArchivioAree archivio) {
      _letto = archivio;
      if (!identical(punti, _punti)) return;
      _lungo = archivio.quante == 0 ? const [] : archivio.lungo(Linea(punti));
      _aggiorna();
    }

    if (_letto case final a?) {
      conLArchivio(a);
    } else {
      unawaited(_archivio.then(conLArchivio, onError: (Object _) {}));
    }
  }

  @override
  void dispose() {
    guida.removeListener(_aggiorna);
    super.dispose();
  }
}

/// I simboli di quello che c'è, per una riga di testo (sull'auto): «⛽ ⚡ ☕».
/// GPL e metano col loro nome: la benzina c'è quasi sempre, loro no.
String simboliServizi(AreaServizio a) => [
  if (a.carburante) ['⛽', ...a.carburantiSpeciali].join(' '),
  if (a.servizi.contains(Servizio.ricarica)) '⚡',
  if (a.servizi.contains(Servizio.bar)) '☕',
  if (a.servizi.contains(Servizio.ristorante)) '🍴',
  if (a.servizi.contains(Servizio.market)) '🛒',
  if (a.servizi.contains(Servizio.bagni)) '🚻',
].join(' ');

/// La riga intera: «Area di servizio Colle Est · 12 km · ⛽ ⚡ ☕».
String rigaArea(AreaServizio a, double metri) =>
    [a.titolo, distanzaBreve(metri), simboliServizi(a)].where((s) => s.isNotEmpty).join(' · ');

/// Le aree di servizio e di sosta dentro l'app: si leggono una volta, su un
/// altro filo. Senza archivio (non ancora preparato), nessuna.
Future<ArchivioAree> archivioAree() => _aree ??= _leggiAree();
Future<ArchivioAree>? _aree;

Future<ArchivioAree> _leggiAree() async {
  try {
    final testo = await rootBundle.loadString('$radiceRisorse/aree.json');
    return await Isolate.run(() => ArchivioAree.leggi(testo));
  } catch (e) {
    debugPrint('archivio aree: $e');
    return ArchivioAree.vuoto;
  }
}
