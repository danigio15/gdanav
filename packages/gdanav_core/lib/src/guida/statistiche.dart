import '../percorso/pedaggi.dart' show euroItaliani;
import 'riepilogo.dart';

/// Le statistiche del viaggio mentre lo si fa: quanta strada, da quanto, a
/// che velocità, e quanto è costato fin qui.
///
/// Dal campo, davanti al navigatore di serie dell'auto («Statistiche di
/// guida»: la distanza in un anello, la velocità massima, la media, la
/// durata): «statistiche di viaggio così, aggiungendo i costi», «aggiungendo
/// i km etc».
///
/// I numeri del viaggio e dei costi sono quelli del riepilogo dell'arrivo
/// ([RiepilogoViaggio]), fatto a metà strada: lo stesso conto, così quello
/// che si legge in viaggio è quello che si ritroverà all'arrivo. Qui si
/// aggiungono le velocità e la strada che resta.
class StatisticheViaggio {
  const StatisticheViaggio({required this.finQui, required this.restantiM, this.massimaKmh, this.inMoto});

  /// Il viaggio fatto fin qui: durata, strada, consumo e costi.
  final RiepilogoViaggio finQui;

  /// La strada che resta fino all'arrivo.
  final double restantiM;

  /// La più alta vista in questo viaggio; `null` se non si è mai saputa.
  final double? massimaKmh;

  /// Il tempo passato in movimento: la media si fa su questo, non sulle
  /// soste. `null` se non si è contato.
  final Duration? inMoto;

  double get metri => finQui.metri;
  Duration get durata => finQui.durata;

  /// Quanta parte del viaggio è fatta, da 0 a 1: l'anello.
  double get quota {
    final tutto = metri + restantiM;
    if (tutto <= 0) return 0;
    return (metri / tutto).clamp(0.0, 1.0);
  }

  /// La media su strada: i metri sul tempo in movimento (o su tutto il
  /// tempo, se quello in movimento non si sa). Sotto il mezzo minuto non
  /// dice ancora niente. Mai più della massima: una media più alta della
  /// velocità più alta vuol dire che un pezzo di tempo non si è contato (il
  /// GPS taceva), e si mostrerebbe un numero impossibile.
  double? get mediaKmh {
    final moto = inMoto;
    final tempo = moto != null && moto.inSeconds > 0 ? moto : durata;
    if (tempo.inSeconds < 30 || metri <= 0) return null;
    final media = metri / tempo.inSeconds * 3.6;
    final massima = massimaKmh;
    return massima != null && massima > 0 && media > massima ? massima : media;
  }

  /// La distanza in due pezzi, il numero e l'unità: («16», «m»),
  /// («12,4», «km»), («98», «km»).
  (String, String) get distanza => _inDue(metri);

  /// Quella che resta, allo stesso modo.
  (String, String) get restante => _inDue(restantiM);

  static (String, String) _inDue(double metri) {
    if (metri < 1000) return ('${metri < 100 ? metri.round() : (metri / 10).round() * 10}', 'm');
    final km = metri / 1000;
    return (km < 20 ? km.toStringAsFixed(1).replaceAll('.', ',') : '${km.round()}', 'km');
  }

  /// «00:00:09», «01:12:40»: come un cronometro.
  String get durataOrologio {
    final s = durata.inSeconds < 0 ? 0 : durata.inSeconds;
    String due(int n) => n.toString().padLeft(2, '0');
    return '${due(s ~/ 3600)}:${due(s % 3600 ~/ 60)}:${due(s % 60)}';
  }

  /// La velocità da scrivere: il numero intero, «0» finché non si sa.
  static String kmh(double? v) => v == null || v.isNaN || v < 0 ? '0' : '${v.round()}';

  /// Il costo fin qui, in tutto; `null` se non si sa niente.
  double? get euroTotale {
    final energia = finQui.euroEnergia, casello = finQui.euroPedaggio;
    if (energia == null && casello == null) return null;
    return (energia ?? 0) + (casello ?? 0);
  }

  /// Le righe dei costi (cosa, quanto), col totale in fondo: il pedaggio
  /// pagato fin qui, l'energia (o il carburante) consumata, e le ricariche
  /// fatte per strada, una per una. Vuote se non si sa niente.
  List<(String, String)> get costi {
    final r = finQui;
    final energia = r.euroEnergia, casello = r.euroPedaggio;
    final conto = r.energia;
    // Una sosta senza tariffa e senza spesa scritta non ha un prezzo suo, ma
    // nel conto c'è (al prezzo delle opzioni): le tocca quello che resta
    // delle soste, in proporzione ai kWh. Se no il totale non tornerebbe.
    final senzaPrezzo = r.soste.where((s) => s.euro == null);
    final kwhSenzaPrezzo = senzaPrezzo.fold<double>(0, (t, s) => t + s.kwh);
    final resto = conto == null ? 0.0 : conto.euroSoste - r.soste.fold<double>(0, (t, s) => t + (s.euro ?? 0));
    return [
      if (casello != null) ('Pedaggio', r.pedaggio!.prezzo),
      // Elettrica col conto vero: la batteria con cui si è partiti, poi le
      // soste una per una. Se no, i kWh (o i litri) al prezzo delle opzioni.
      if (r.elettrica && conto != null) ...[
        if (conto.kwhDaCasa > 0) ('Energia alla partenza', '~${euroItaliani(conto.euroCasa)}'),
        for (final s in r.soste)
          if (s.euro case final e?)
            ('Ricarica · ${s.dove}', '${s.stimata ? '~' : ''}${euroItaliani(e)}')
          else if (resto > 0.005 && kwhSenzaPrezzo > 0)
            ('Ricarica · ${s.dove}', '~${euroItaliani(resto * s.kwh / kwhSenzaPrezzo)}'),
      ] else if (energia != null)
        (r.elettrica ? 'Energia' : 'Carburante', '~${euroItaliani(energia)}'),
      if (euroTotale case final t?) ('Totale', '~${euroItaliani(t)}'),
    ];
  }
}
