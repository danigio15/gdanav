import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../risorse.dart';
import 'gestore_auto.dart';
import 'gestore_guida.dart';

/// Quello che c'è in un'area di servizio, come lo dicono i cartelli
/// dell'autostrada e nel loro ordine. Lo stesso elenco fa i cartelli del
/// telefono (`CartelloArea`) e quelli dello schermo dell'auto, che riceve i
/// nomi e ci mette le stesse icone.
enum ServizioCartello { ricarica, parcheggio, carburante, ristorante, bar, bagni, market }

/// Quello che c'è sul cartello di [a], a parole, per chi lo ascolta:
/// «ricarica, parcheggio, carburante GPL, ristorante».
String serviziAParole(AreaServizio a) => [
  for (final s in serviziCartello(a))
    s == ServizioCartello.carburante && a.carburantiSpeciali.isNotEmpty
        ? 'carburante ${a.carburantiSpeciali.join(' e ')}'
        : s.name,
].join(', ');

/// I servizi di [a] da mettere sul cartello. Il parcheggio c'è sempre: è
/// un'area di servizio.
List<ServizioCartello> serviziCartello(AreaServizio a) => [
  if (a.servizi.contains(Servizio.ricarica)) ServizioCartello.ricarica,
  ServizioCartello.parcheggio,
  if (a.carburante) ServizioCartello.carburante,
  if (a.servizi.contains(Servizio.ristorante)) ServizioCartello.ristorante,
  if (a.servizi.contains(Servizio.bar)) ServizioCartello.bar,
  if (a.servizi.contains(Servizio.bagni)) ServizioCartello.bagni,
  if (a.servizi.contains(Servizio.market)) ServizioCartello.market,
];

/// La prossima area di servizio (o di sosta) sul percorso, mentre si guida
/// in autostrada o in superstrada: una riga sobria in guida, e la stessa
/// sull'auto. Una per guida, condivisa fra il telefono e lo schermo
/// dell'auto, come gli avvisi della strada.
///
/// Le aree vengono dall'archivio dentro l'app ([archivioAree]); quelle
/// lungo il percorso si cercano una volta per percorso, e a ogni passo si
/// guarda solo quale è la prossima.
///
/// Solo le aree dove l'auto trova la sua energia ([alimentazione]): le
/// colonnine per l'elettrica, il suo carburante per la termica, l'uno o
/// l'altro per la plug-in. Le aree di sosta, senza niente, no.
class ProssimaArea extends ChangeNotifier {
  ProssimaArea._(this.guida, this._archivio) {
    guida.addListener(_aggiorna);
    guida.auto.addListener(_aggiorna);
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

  /// Le aree di servizio ancora davanti sul percorso, in ordine, fino
  /// all'arrivo: quelle dei cartelli verdi, e dell'elenco che si apre
  /// toccandoli. Tutte, non solo quelle dove l'auto trova la sua energia:
  /// il cartello dice cosa c'è, come quello vero. Le aree di sosta (un
  /// parcheggio e basta) no.
  ///
  /// Dal campo, davanti al navigatore di serie dell'auto: «riusciamo a farlo
  /// così, le informazioni autogrill, e se clicchi ti fa vedere tutti quelli
  /// lungo il tragitto».
  List<AreaSulPercorso> davanti = const [];

  /// La strada fatta sul percorso, per dire quanto manca a ognuna.
  double percorsiM = 0;

  /// Quanti metri mancano a un'area di [davanti].
  double mancano(AreaSulPercorso a) => math.max(0, a.metri - percorsiM);

  /// Le prime [quante] davanti, se la prima è entro [entroM]: i cartelli da
  /// tenere in vista. Più in là non c'è niente da decidere.
  List<AreaSulPercorso> cartelli([int quante = 2]) =>
      davanti.isEmpty || mancano(davanti.first) > entroM ? const [] : davanti.take(quante).toList();

  /// Con che cosa va l'auto scelta in «La tua auto».
  Alimentazione get alimentazione => alimentazioneDi(guida.auto);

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
        final auto = alimentazione;
        nuova = prossimaArea(_lungo, a.percorsiM, entroM: entroM, serve: (area) => serveAllAuto(area, auto));
        if (nuova != null) m = nuova.metri - a.percorsiM;
      }
    }
    // I cartelli: tutte le aree di servizio davanti, su ogni strada.
    final fatti = a?.percorsiM ?? 0;
    final avanti = a != null && punti != null
        ? areeDavanti(_lungo, fatti, vale: (area) => !area.sosta)
        : const <AreaSulPercorso>[];
    // Si ridisegna solo quando cambia quello che si legge: l'area, o i km
    // (al decimo).
    final cambia =
        nuova?.area.id != prossima?.area.id ||
        (m / 100).round() != (metri / 100).round() ||
        avanti.length != davanti.length ||
        // Una qualunque, non solo la prima: dopo un ricalcolo le aree più
        // avanti possono cambiare, e l'elenco aperto le deve seguire.
        [for (var i = 0; i < avanti.length; i++) avanti[i].area.id != davanti[i].area.id].contains(true) ||
        (avanti.isNotEmpty && (fatti / 100).round() != (percorsiM / 100).round());
    davanti = avanti;
    percorsiM = fatti;
    if (cambia) {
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
    guida.auto.removeListener(_aggiorna);
    super.dispose();
  }
}

/// Con che cosa va l'[auto]: elettrica, termica (col suo carburante) o
/// plug-in.
Alimentazione alimentazioneDi(GestoreAuto auto) => auto.elettrica
    ? const Alimentazione.elettrica()
    : auto.plugin
    ? Alimentazione.plugin(auto.carburante)
    : Alimentazione.termica(auto.carburante);

/// I simboli di quello che c'è, per una riga di testo (sull'auto): «⛽ ⚡ ☕».
/// GPL e metano col loro nome: la benzina c'è quasi sempre, loro no. Con
/// l'[auto], dell'energia solo la sua: all'elettrica non si dice il
/// carburante, alla termica non si dicono le colonnine.
String simboliServizi(AreaServizio a, [Alimentazione? auto]) => [
  if (a.carburante && (auto == null || auto.carburante != null))
    ['⛽', ...a.carburantiSpeciali.where((n) => auto == null || n == auto.carburante!.nome)].join(' '),
  if (a.servizi.contains(Servizio.ricarica) && (auto == null || auto.corrente)) '⚡',
  if (a.servizi.contains(Servizio.bar)) '☕',
  if (a.servizi.contains(Servizio.ristorante)) '🍴',
  if (a.servizi.contains(Servizio.market)) '🛒',
  if (a.servizi.contains(Servizio.bagni)) '🚻',
].join(' ');

/// L'energia che l'auto trova nell'area, in breve, per la riga del viaggio
/// dell'auto: «⚡» all'elettrica, «⛽» alla termica («⛽ GPL», «⛽ Metano» se
/// va a GPL o a metano), alla plug-in la pompa se c'è, se no la presa.
String simboloEnergia(AreaServizio a, Alimentazione auto) {
  final c = auto.carburante;
  final pompa = c != null && a.servizi.any(Alimentazione.termica(c).servizi.contains);
  if (!pompa) return '⚡';
  return c == Carburante.gpl || c == Carburante.metano ? '⛽ ${c.nome}' : '⛽';
}

/// Il nome dell'area per la riga del viaggio: il suo, se l'ha, senza
/// «Area di servizio» davanti (lo dice il simbolo); se no, cos'è.
String nomeBreveArea(AreaServizio a) => a.nome.trim().isEmpty ? a.titolo : a.nome.trim();

/// La riga intera: «Area di servizio Colle Est · 12 km · ⛽ ⚡ ☕».
String rigaArea(AreaServizio a, double metri, [Alimentazione? auto]) =>
    [a.titolo, distanzaBreve(metri), simboliServizi(a, auto)].where((s) => s.isNotEmpty).join(' · ');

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
