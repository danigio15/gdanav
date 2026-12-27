import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../colonnine/colonnina.dart';
import '../veicolo/profilo_veicolo.dart';
import 'modello_consumo.dart';

/// Una colonnina lungo il percorso, già filtrata per connettore e stato.
class ColonninaSulPercorso {
  const ColonninaSulPercorso({
    required this.id,
    required this.nome,
    required this.distanzaM,
    required this.potenzaKw,
    this.deviazioneM = 0,
    this.disponibilita = Disponibilita.sconosciuta,
    this.obbligata = false,
    this.alternata = false,
    this.dettaglio,
  });

  final String id;
  final String nome;

  /// Dove si esce dal percorso, contando dalla partenza.
  final double distanzaM;

  final double potenzaKw;

  /// Dall'uscita alla colonnina, solo andata.
  final double deviazioneM;

  /// Le prese adatte all'auto, libere o no adesso.
  final Disponibilita disponibilita;

  /// L'ha scelta l'utente: ci si ferma per forza.
  final bool obbligata;

  /// La potenza è di una presa in alternata (Tipo 2): l'auto la prende col
  /// suo caricatore di bordo, fino a [ProfiloVeicolo.potenzaAcKw], e non con
  /// la curva della continua.
  final bool alternata;

  /// La colonnina intera, per la mappa e la scheda.
  final Colonnina? dettaglio;
}

class Sosta {
  const Sosta(
      {required this.colonnina, required this.batteriaArrivo, required this.batteriaPartenza, required this.ricarica});

  final ColonninaSulPercorso colonnina;
  final double batteriaArrivo;
  final double batteriaPartenza;
  final Duration ricarica;
}

/// Un punto del grafico della batteria lungo il viaggio.
class PuntoBatteria {
  const PuntoBatteria(this.km, this.batteria);
  final double km;
  final double batteria;
}

class PianoViaggio {
  const PianoViaggio({
    required this.soste,
    required this.batteriaArrivo,
    required this.durata,
    this.profiloBatteria = const [],
    this.energiaKwh = 0,
  });

  final List<Sosta> soste;
  final double batteriaArrivo;

  /// Guida più ricariche più il tempo fisso di ogni sosta.
  final Duration durata;

  /// La batteria lungo la strada: scende guidando, sale alle soste.
  final List<PuntoBatteria> profiloBatteria;

  /// L'energia presa dalla batteria per tutto il viaggio.
  final double energiaKwh;

  Duration get ricarica => soste.fold(Duration.zero, (t, s) => t + s.ricarica);
}

/// Trova le soste che portano a destinazione nel minor tempo, senza mai
/// scendere sotto le soglie di sicurezza.
///
/// È un cammino minimo (Dijkstra) sugli stati «colonnina, batteria
/// all'arrivo», con la batteria a passi dell'1% arrotondati per difetto:
/// meglio arrivare con un punto in più che con uno in meno.
class PianificatoreSoste {
  PianificatoreSoste({
    required this.profilo,
    this.condizioni = const Condizioni(),
    this.minimoSosta = 10,
    this.minimoArrivo = 15,
    this.massimoRicarica = 90,
    this.passoRicarica = 5,
    this.tempoFissoSosta = const Duration(minutes: 4),
    this.velocitaDeviazioneKmh = 40,
    this.attesaSeOccupata = const Duration(minutes: 15),
  });

  final ProfiloVeicolo profilo;
  final Condizioni condizioni;

  /// Batteria minima con cui si arriva a una colonnina.
  final double minimoSosta;

  /// Batteria minima con cui si arriva a destinazione.
  final double minimoArrivo;

  /// Oltre questa soglia la ricarica rapida è così lenta che non conviene.
  final double massimoRicarica;

  final int passoRicarica;
  final Duration tempoFissoSosta;
  final double velocitaDeviazioneKmh;

  /// Quanto si conta di aspettare a una colonnina tutta occupata adesso.
  /// Zero per non tenerne conto.
  final Duration attesaSeOccupata;

  /// `null` se non c'è modo di arrivare.
  PianoViaggio? pianifica({
    required List<Tratto> percorso,
    required double batteriaPartenza,
    required List<ColonninaSulPercorso> colonnine,
  }) {
    final prog = _Progressivo(percorso, profilo, condizioni);
    final ordinate = candidate(colonnine.where((c) => c.distanzaM >= 0 && c.distanzaM <= prog.lunghezza).toList());
    final n = ordinate.length;
    final cap = profilo.capacitaUtileKwh;
    // Da ogni punto non si può andare oltre la prossima sosta obbligata.
    final limite = List<int>.filled(n + 1, n);
    for (var i = n - 1; i >= 0; i--) {
      limite[i] = ordinate[i].obbligata ? i : limite[i + 1];
    }
    // Energia e tempo alle colonnine e all'arrivo, calcolati una volta sola.
    final posM = [for (final c in ordinate) c.distanzaM, prog.lunghezza];
    final eKwh = [for (final m in posM) prog.energiaKwh(0, m)];
    final eSec = [for (final m in posM) prog.secondi(0, m)];
    final devKwh = [for (final c in ordinate) _deviazioneKwh(c.deviazioneM), 0.0];
    final devSec = [for (final c in ordinate) _deviazioneSecondi(c.deviazioneM), 0.0];
    final ricariche = <(int, int, int, bool), double>{};
    double ricarica(int da, int a, ColonninaSulPercorso c) => ricariche
        .putIfAbsent((da, a, c.potenzaKw.round(), c.alternata), () => _secondiRicarica(da.toDouble(), a.toDouble(), c));

    // Nodi: 0..n-1 le colonnine, n la destinazione. La partenza è a parte.
    final costo = <(int, int), double>{};
    final da = <(int, int), (int, int, int)?>{}; // nodo -> (nodo precedente, partenza%)
    final coda = PriorityQueue<(double, int, int)>((a, b) => a.$1.compareTo(b.$1));
    // Per ogni colonnina, la batteria migliore con cui ci si è già arrivati:
    // arrivarci dopo con meno batteria non serve a niente.
    final migliore = List<int>.filled(n + 1, -1);

    void rilassa(int verso, int arrivo, double secondi, (int, int, int)? precedente) {
      final chiave = (verso, arrivo);
      if (arrivo <= migliore[verso]) return;
      if (secondi < (costo[chiave] ?? double.infinity)) {
        costo[chiave] = secondi;
        da[chiave] = precedente;
        coda.add((secondi, verso, arrivo));
      }
    }

    void guida(
        {required int? daIndice,
        required double batteria,
        required double secondi,
        required int indiceDa,
        required (int, int, int)? precedente}) {
      final e0 = daIndice == null ? 0.0 : eKwh[daIndice] - devKwh[daIndice];
      final s0 = daIndice == null ? 0.0 : eSec[daIndice] - devSec[daIndice];
      for (var j = indiceDa; j <= limite[indiceDa]; j++) {
        final destinazione = j == n;
        final kWh = eKwh[j] - e0 + devKwh[j];
        final arrivo = batteria - kWh / cap * 100;
        // L'energia cresce con la distanza: ben sotto zero qui, più in là
        // non si arriva comunque (il margine è per le discese lunghe).
        if (arrivo < -30) break;
        if (arrivo < (destinazione ? minimoArrivo : minimoSosta)) continue;
        rilassa(j, arrivo.floor(), secondi + eSec[j] - s0 + devSec[j], precedente);
      }
    }

    guida(daIndice: null, batteria: batteriaPartenza, secondi: 0, indiceDa: 0, precedente: null);

    while (coda.isNotEmpty) {
      final (secondi, i, arrivo) = coda.removeFirst();
      if (secondi > (costo[(i, arrivo)] ?? double.infinity)) continue;
      if (i == n) return _ricostruisci(ordinate, da, (i, arrivo), secondi, prog, batteriaPartenza);
      // Già passati di qui prima e con più batteria: questo ramo è peggiore.
      if (arrivo <= migliore[i]) continue;
      migliore[i] = arrivo;

      final c = ordinate[i];
      // A una colonnina tutta guasta non si ricarica.
      if (c.disponibilita.guasta) continue;
      final primo = ((arrivo ~/ passoRicarica) + 1) * passoRicarica;
      // A una sosta scelta dall'utente ci si ferma comunque, anche se la
      // batteria è già sopra il massimo abituale.
      final ultimo = c.obbligata ? math.max(massimoRicarica.toInt(), math.min(primo, 100)) : massimoRicarica;
      final attesa = c.disponibilita.piena ? attesaSeOccupata.inSeconds : 0;
      for (var partenza = primo; partenza <= ultimo; partenza += passoRicarica) {
        guida(
          daIndice: i,
          batteria: partenza.toDouble(),
          secondi: secondi + ricarica(arrivo, partenza, c) + attesa + tempoFissoSosta.inSeconds,
          indiceDa: i + 1,
          precedente: (i, arrivo, partenza),
        );
      }
    }
    return null;
  }

  /// Le colonnine fra cui scegliere le soste: di quelle a meno di un
  /// chilometro l'una dall'altra lungo la strada (spesso la stessa area di
  /// servizio, o lo stesso posto contato due volte) si tiene la migliore.
  /// Le soste scelte dall'utente restano sempre.
  static List<ColonninaSulPercorso> candidate(List<ColonninaSulPercorso> tutte, {double raggioM = 1000}) {
    final ordinate = [...tutte]..sort((a, b) => a.distanzaM.compareTo(b.distanzaM));
    final tenute = <ColonninaSulPercorso>[];
    for (final c in ordinate) {
      final ultima = tenute.isEmpty ? null : tenute.last;
      if (c.obbligata || ultima == null || ultima.obbligata || c.distanzaM - ultima.distanzaM > raggioM) {
        tenute.add(c);
      } else if (_meglio(c, ultima)) {
        tenute[tenute.length - 1] = c;
      }
    }
    return tenute;
  }

  static bool _meglio(ColonninaSulPercorso a, ColonninaSulPercorso b) {
    // Fra due vicine vince quella che si sa libera; poi quella di cui non si
    // sa niente; poi la piena; la guasta per ultima.
    int punti(ColonninaSulPercorso c) {
      final d = c.disponibilita;
      if (d.guasta) return 0;
      if (d.piena) return 1;
      return d.nota && d.libere > 0 ? 3 : 2;
    }

    if (punti(a) != punti(b)) return punti(a) > punti(b);
    if (a.potenzaKw != b.potenzaKw) return a.potenzaKw > b.potenzaKw;
    return a.deviazioneM < b.deviazioneM;
  }

  PianoViaggio _ricostruisci(
    List<ColonninaSulPercorso> ordinate,
    Map<(int, int), (int, int, int)?> da,
    (int, int) fine,
    double secondi,
    _Progressivo prog,
    double batteriaPartenza,
  ) {
    final soste = <Sosta>[];
    var passo = da[fine];
    while (passo != null) {
      final (i, arrivo, partenza) = passo;
      final c = ordinate[i];
      soste.add(Sosta(
        colonnina: c,
        batteriaArrivo: arrivo.toDouble(),
        batteriaPartenza: partenza.toDouble(),
        ricarica: Duration(seconds: _secondiRicarica(arrivo.toDouble(), partenza.toDouble(), c).round()),
      ));
      passo = da[(i, arrivo)];
    }
    final ordinateSoste = soste.reversed.toList();
    // Il cammino lavora a punti interi arrotondati per difetto, e va bene per
    // scegliere le soste. All'arrivo però si dice il numero vero: il punto
    // tolto in più si vedeva («57%» dove il conto dava 57,9) e, sommato al
    // resto, faceva sembrare il calcolo più pessimista di ABRP.
    final ultima = ordinateSoste.lastOrNull;
    final daM = ultima?.colonnina.distanzaM ?? 0;
    final kWh =
        prog.energiaKwh(daM, prog.lunghezza) + (ultima == null ? 0 : _deviazioneKwh(ultima.colonnina.deviazioneM));
    final esatto = (ultima?.batteriaPartenza ?? batteriaPartenza) - kWh / profilo.capacitaUtileKwh * 100;
    final arrivo = esatto >= fine.$2 && esatto < fine.$2 + 1 ? esatto : fine.$2.toDouble();
    return PianoViaggio(
      soste: ordinateSoste,
      batteriaArrivo: arrivo,
      durata: Duration(seconds: secondi.round()),
      profiloBatteria: _profilo(ordinateSoste, prog, batteriaPartenza, arrivo),
      energiaKwh: prog.energiaKwh(0, prog.lunghezza),
    );
  }

  /// Il grafico: a ogni tratto fra due soste la batteria scende come dice il
  /// modello; alla sosta sale di colpo.
  List<PuntoBatteria> _profilo(List<Sosta> soste, _Progressivo prog, double partenza, double arrivo) {
    final cap = profilo.capacitaUtileKwh;
    final passo = math.max(500.0, prog.lunghezza / 150);
    final punti = <PuntoBatteria>[];
    var daM = 0.0, batteria = partenza;
    void tratto(double aM, double fine) {
      for (var m = daM; m < aM; m += passo) {
        punti.add(PuntoBatteria(m / 1000, batteria - prog.energiaKwh(daM, m) / cap * 100));
      }
      punti.add(PuntoBatteria(aM / 1000, fine));
    }

    for (final s in soste) {
      tratto(s.colonnina.distanzaM, s.batteriaArrivo);
      punti.add(PuntoBatteria(s.colonnina.distanzaM / 1000, s.batteriaPartenza));
      daM = s.colonnina.distanzaM;
      batteria = s.batteriaPartenza;
    }
    tratto(prog.lunghezza, arrivo);
    return punti;
  }

  /// Si integra la curva a passi di mezzo punto: la potenza è il minimo fra
  /// quella che l'auto accetta e quella che la colonnina dà. In alternata
  /// l'auto accetta quella del suo caricatore di bordo, a ogni percentuale;
  /// prima si contava la curva della continua, e una Tipo 2 da 22 kW
  /// sembrava dare 22 kW anche a un'auto che ne prende 11.
  double _secondiRicarica(double da, double a, ColonninaSulPercorso c) {
    const passo = 0.5;
    final kWhPerPasso = profilo.capacitaUtileKwh * passo / 100;
    final freddo = c.alternata ? 1.0 : riduzioneAFreddo(condizioni.temperaturaBatteriaC);
    var s = 0.0;
    for (var b = da; b < a; b += passo) {
      final auto = c.alternata ? profilo.potenzaAcKw : profilo.potenzaRicaricaKw(b + passo / 2) * freddo;
      final kw = math.min(auto, c.potenzaKw);
      s += kWhPerPasso / kw * 3600;
    }
    return s;
  }

  /// Quanto della curva in continua accetta una batteria a [gradi]: tutta
  /// sopra i 15 °C, poi il 3% in meno per grado, mai sotto il 40%. Fredda
  /// la batteria limita la corrente per non rovinarsi: a 0 °C si carica a
  /// poco più di metà potenza, e i numeri veri di molte auto stanno lì
  /// intorno. Il conto è prudente: in viaggio la batteria si scalda un po'
  /// guidando, e di più col precondizionamento; la temperatura è quella di
  /// quando si pianifica, e si ripianifica man mano. Senza temperatura, la
  /// curva intera.
  static double riduzioneAFreddo(double? gradi) {
    if (gradi == null || gradi >= 15) return 1;
    return (1 - (15 - gradi) * 0.03).clamp(0.4, 1.0).toDouble();
  }

  double _deviazioneKwh(double m) => m <= 0
      ? 0
      : energiaTrattoWh(Tratto(lunghezzaM: m, velocitaKmh: velocitaDeviazioneKmh), profilo, condizioni) / 1000;

  double _deviazioneSecondi(double m) => m <= 0 ? 0 : m / (velocitaDeviazioneKmh / 3.6);
}

/// Distanza, energia e tempo cumulati lungo il percorso, per chiedere
/// quanto costa andare da un punto qualsiasi a un altro.
class _Progressivo {
  _Progressivo(List<Tratto> tratti, ProfiloVeicolo p, Condizioni c) {
    _m.add(0);
    _kWh.add(0);
    _s.add(0);
    // La batteria che si scalda costa una volta, alla partenza: nel primo tratto.
    var extra = c.riscaldamentoBatteriaKwh;
    for (final t in tratti) {
      _m.add(_m.last + t.lunghezzaM);
      _kWh.add(_kWh.last + energiaTrattoWh(t, p, c) / 1000 + extra);
      _s.add(_s.last + t.secondi);
      extra = 0;
    }
  }

  final _m = <double>[];
  final _kWh = <double>[];
  final _s = <double>[];

  double get lunghezza => _m.last;

  double energiaKwh(double da, double a) => _a(_kWh, a) - _a(_kWh, da);
  double secondi(double da, double a) => _a(_s, a) - _a(_s, da);

  double _a(List<double> serie, double m) {
    if (m <= 0) return serie.first;
    if (m >= lunghezza) return serie.last;
    final i = lowerBound(_m, m);
    if (_m[i] == m) return serie[i];
    final t = (m - _m[i - 1]) / (_m[i] - _m[i - 1]);
    return serie[i - 1] + t * (serie[i] - serie[i - 1]);
  }
}

/// Una colonnina fra cui scegliere al posto di una sosta del piano.
class AlternativaSosta {
  const AlternativaSosta({required this.colonnina, required this.batteriaArrivo, this.programmata = false});

  final ColonninaSulPercorso colonnina;

  /// Con quanta batteria ci si arriva, fermandosi lì e non alla sosta del
  /// piano.
  final double batteriaArrivo;

  /// È quella che il piano ha già scelto.
  final bool programmata;
}

/// Dove ci si può fermare al posto di [sosta]: «nel calcolo percorso mi deve
/// far scegliere a me l'autogrill per la sosta».
///
/// Sono le colonnine fra la sosta di prima (o la partenza) e quella dopo (o
/// l'arrivo) a cui si arriva con almeno [minimoSosta] di batteria, senza le
/// guaste; le [quante] più vicine alla sosta del piano, lei compresa, in
/// ordine di strada. La batteria all'arrivo si legge dal grafico del piano:
/// prima della sosta è quella del grafico; dopo, quella del grafico meno la
/// ricarica che lì non si è fatta.
///
/// Se poi da quella scelta si arrivi a destinazione senza un'altra sosta lo
/// dice il ricalcolo, che la prende come sosta obbligata.
List<AlternativaSosta> alternativeAllaSosta({
  required PianoViaggio piano,
  required Sosta sosta,
  required List<ColonninaSulPercorso> colonnine,
  double minimoSosta = 10,
  int quante = 6,
}) {
  final i = piano.soste.indexWhere((s) => s.colonnina.id == sosta.colonnina.id);
  if (i < 0 || quante <= 0) return const [];
  // Il grafico a pezzi: a ogni sosta la batteria sale di colpo, e lì
  // comincia un pezzo nuovo.
  final pezzi = <List<PuntoBatteria>>[[]];
  for (final p in piano.profiloBatteria) {
    final ultimo = pezzi.last.lastOrNull;
    if (ultimo != null && p.km == ultimo.km && p.batteria > ultimo.batteria) {
      pezzi.add([p]);
    } else {
      pezzi.last.add(p);
    }
  }
  if (pezzi.length != piano.soste.length + 1) return const [];
  double? batteriaA(List<PuntoBatteria> pezzo, double km) {
    if (pezzo.isEmpty || km < pezzo.first.km || km > pezzo.last.km) return null;
    for (var n = 1; n < pezzo.length; n++) {
      final a = pezzo[n - 1], b = pezzo[n];
      if (km > b.km) continue;
      if (b.km == a.km) return b.batteria;
      return a.batteria + (b.batteria - a.batteria) * (km - a.km) / (b.km - a.km);
    }
    return pezzo.last.batteria;
  }

  final quiM = sosta.colonnina.distanzaM;
  final daM = i == 0 ? 0.0 : piano.soste[i - 1].colonnina.distanzaM;
  final aM = i + 1 < piano.soste.length ? piano.soste[i + 1].colonnina.distanzaM : double.infinity;
  final ricaricata = sosta.batteriaPartenza - sosta.batteriaArrivo;
  // Le stesse che ha visto il piano: fra due nello stesso posto, la migliore.
  final viste = PianificatoreSoste.candidate(colonnine.where((c) => c.distanzaM >= 0).toList());
  final fuori = <AlternativaSosta>[
    AlternativaSosta(colonnina: sosta.colonnina, batteriaArrivo: sosta.batteriaArrivo, programmata: true),
  ];
  for (final c in viste) {
    if (c.id == sosta.colonnina.id || c.distanzaM <= daM || c.distanzaM >= aM) continue;
    if (c.disponibilita.guasta) continue;
    final km = c.distanzaM / 1000;
    final batteria = c.distanzaM <= quiM
        ? batteriaA(pezzi[i], km)
        : switch (batteriaA(pezzi[i + 1], km)) {
            final b? => b - ricaricata,
            null => null,
          };
    if (batteria == null || batteria < minimoSosta) continue;
    fuori.add(AlternativaSosta(colonnina: c, batteriaArrivo: batteria));
  }
  fuori.sort((a, b) => (a.colonnina.distanzaM - quiM).abs().compareTo((b.colonnina.distanzaM - quiM).abs()));
  return fuori.take(quante).toList()..sort((a, b) => a.colonnina.distanzaM.compareTo(b.colonnina.distanzaM));
}
