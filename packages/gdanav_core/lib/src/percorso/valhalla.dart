import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../geo/geo.dart';
import '../guida/frasi_manovra.dart' show uscitaDallaFrase;
import '../motore/modello_consumo.dart';
import '../ztl/ztl.dart';
import 'pedaggi.dart';

/// Dove porta una corsia: le frecce dipinte sull'asfalto.
enum DirezioneCorsia {
  inversioneSinistra('uturn'),
  sinistraStretta('sharp left'),
  sinistra('left'),
  leggeraSinistra('slight left'),
  dritto('straight'),
  leggeraDestra('slight right'),
  destra('right'),
  destraStretta('sharp right'),
  inversioneDestra('uturn right');

  const DirezioneCorsia(this.osrm);

  /// Come la scrive Valhalla nel formato OSRM.
  final String osrm;

  static DirezioneCorsia? da(String s) => switch (s) {
        'uturn' => inversioneSinistra,
        'merge to left' => leggeraSinistra,
        'merge to right' => leggeraDestra,
        'none' || '' => dritto,
        _ => values.where((d) => d.osrm == s).firstOrNull,
      };
}

/// Una corsia prima di uno svincolo: le sue frecce e se è una di quelle
/// giuste per il percorso.
class Corsia {
  const Corsia(this.direzioni, {this.giusta = false, this.consigliata});

  final List<DirezioneCorsia> direzioni;
  final bool giusta;

  /// Fra le frecce della corsia, quella da seguire.
  final DirezioneCorsia? consigliata;

  Map<String, Object?> toJson() => {
        'direzioni': [for (final d in direzioni) d.name],
        'giusta': giusta,
        if (consigliata != null) 'consigliata': consigliata!.name,
      };
}

/// Un'istruzione di guida, come la dà Valhalla.
class Manovra {
  const Manovra({
    required this.istruzione,
    required this.lunghezzaM,
    required this.secondi,
    required this.inizio,
    this.tipo = 0,
    this.voce = '',
    this.strada = '',
    this.corsie = const [],
    this.uscita = '',
    this.verso = '',
    this.uscitaRotonda,
    this.angoloRotonda,
  });

  final String istruzione;

  /// Il tipo di Valhalla (10 destra, 15 sinistra, 26 rotonda…): decide
  /// l'icona.
  final int tipo;

  /// La frase da dire prima della manovra.
  final String voce;

  /// Il nome della strada in cui si entra, se c'è.
  final String strada;
  final double lunghezzaM;
  final double secondi;

  /// Indice in [PercorsoCalcolato.punti] da cui parte.
  final int inizio;

  /// Le corsie arrivando alla manovra, da sinistra a destra; vuota se
  /// OpenStreetMap non le conosce.
  final List<Corsia> corsie;

  /// Il numero d'uscita sul cartello («12»), se c'è.
  final String uscita;

  /// Verso dove, come sul cartello: «A12 · Arnhem, Rotterdam».
  final String verso;

  /// Nelle rotonde: quale uscita prendere.
  final int? uscitaRotonda;

  /// Nelle rotonde: di quanto si gira dentro, in gradi nel verso di marcia
  /// (si guida a destra, quindi in senso antiorario): 90 l'uscita a destra,
  /// 180 dritto, 270 a sinistra, 360 si torna indietro. Lo dice TomTom
  /// (`ROUNDABOUT_RIGHT`, `_CROSS`, `_LEFT`, `_BACK`); `null` se non si sa.
  /// Vedi [angoloDellaRotonda].
  final int? angoloRotonda;

  /// Le corsie servono solo se non vanno bene tutte.
  bool get corsieUtili => corsie.length > 1 && corsie.any((c) => c.giusta) && corsie.any((c) => !c.giusta);

  /// La stessa manovra da un altro punto del percorso ([inizio]), con la
  /// strada fino alla prossima rimisurata: quando la geometria cambia sotto
  /// (vedi `correggiContromano`).
  Manovra spostata(int inizio, {double? lunghezzaM, double? secondi}) => Manovra(
        istruzione: istruzione,
        lunghezzaM: lunghezzaM ?? this.lunghezzaM,
        secondi: secondi ?? this.secondi,
        inizio: inizio,
        tipo: tipo,
        voce: voce,
        strada: strada,
        corsie: corsie,
        uscita: uscita,
        verso: verso,
        uscitaRotonda: uscitaRotonda,
        angoloRotonda: angoloRotonda,
      );

  Manovra conCorsie(List<Corsia> c) => Manovra(
        istruzione: istruzione,
        lunghezzaM: lunghezzaM,
        secondi: secondi,
        inizio: inizio,
        tipo: tipo,
        voce: voce,
        strada: strada,
        corsie: c,
        uscita: uscita,
        verso: verso,
        uscitaRotonda: uscitaRotonda,
        angoloRotonda: angoloRotonda,
      );
}

/// Di quanto si gira nella rotonda della manovra [m], in gradi nel verso di
/// marcia (antiorario): quello che dice il motore ([Manovra.angoloRotonda])
/// o, se non lo dice, una stima dall'uscita — la prima a destra, la seconda
/// dritto, la terza a sinistra, dalla quarta quasi indietro (come le icone di
/// CarPlay). `null` se non è una rotonda o non si sa niente.
///
/// «Alla rotonda la freccia è errata»: l'icona era quella di Material
/// (`roundabout_right`), che gira in senso orario come in Inghilterra e
/// prima di uscire a destra fa tutto il giro; qui si gira in senso
/// antiorario e la prima uscita a destra è subito.
int? angoloDellaRotonda(Manovra m) {
  if (m.tipo != 26 && m.tipo != 27) return null;
  final a = m.angoloRotonda;
  if (a != null && a > 0 && a <= 360) return a;
  final n = m.uscitaRotonda ?? uscitaDallaFrase(m.istruzione);
  if (n == null || n <= 0) return null;
  return switch (n) {
    1 => 90,
    2 => 180,
    3 => 270,
    _ => 330,
  };
}

/// Una coda sul percorso, dal traffico in tempo reale: da dove a dove
/// (metri dall'inizio del percorso), quanto fa perdere e quanto è grave.
class Coda {
  const Coda({
    required this.daM,
    required this.aM,
    required this.ritardo,
    this.livello = 2,
    this.velocitaKmh,
    this.tipo,
    this.vistaDallAuto = false,
  });

  final double daM;
  final double aM;
  final Duration ritardo;

  /// 1 rallentamento, 2 coda, 3 coda ferma, 4 strada chiusa.
  final int livello;

  /// Quanto si va, dentro la coda.
  final double? velocitaKmh;

  /// «Lavori», «Incidente», «Strada chiusa»…, se si sa.
  final String? tipo;

  /// Non l'ha detta chi dà il traffico: l'auto è ferma su una strada veloce
  /// e davanti non c'era niente ([CodaVistaDallAuto]). Non fa perdere tempo
  /// (quanto, non si sa), colora il nastro finché si resta fermi.
  final bool vistaDallAuto;

  double get lunghezzaM => aM - daM;
}

/// Un percorso pronto per il motore: la geometria per la mappa e le
/// colonnine, i tratti per i consumi, le manovre per la guida.
class PercorsoCalcolato {
  const PercorsoCalcolato({
    required this.punti,
    required this.tratti,
    required this.manovre,
    this.limiti = const [],
    this.conPedaggi = false,
    this.conAutostrade = false,
    this.conTraghetti = false,
    this.code = const [],
    this.ritardoTraffico = Duration.zero,
    this.trafficoDaM = 0,
    this.trafficoVero = false,
    this.senzaTraffico,
    this.ritardoDichiarato,
    this.ztl,
    this.consumoTomTom,
    this.pedaggi = const [],
    this.prezzoPedaggio,
    this.pagamentiPedaggio,
    this.suStrada = const [],
  });

  final List<Punto> punti;
  final List<Tratto> tratti;
  final List<Manovra> manovre;

  /// Il limite di velocità (km/h) di ogni segmento di [punti], `null` dove
  /// OpenStreetMap non lo sa. Vuota se il server non l'ha dato.
  final List<int?> limiti;

  /// Se passa da pedaggi, autostrade, traghetti: per scegliere fra i
  /// percorsi.
  final bool conPedaggi;
  final bool conAutostrade;
  final bool conTraghetti;

  /// Le code di adesso lungo la strada (traffico in tempo reale), e quanto
  /// fanno perdere in tutto: già dentro i tempi dei [tratti].
  final List<Coda> code;
  final Duration ritardoTraffico;

  /// Da dove (metri sui [punti]) valgono [code] e [ritardoTraffico]: zero per
  /// un percorso appena calcolato. Il traffico riletto in viaggio
  /// (`conTrafficoDavanti`) vale da dove lo si è riletto in avanti: quello
  /// che c'era dietro non c'è più, e il ritardo è quello della strada che
  /// restava allora.
  final double trafficoDaM;

  /// I tempi tengono conto del traffico di adesso (non solo delle velocità
  /// delle strade).
  final bool trafficoVero;

  /// Lo stesso percorso prima del traffico: per rimetterci sopra il traffico
  /// aggiornato (le code sparite non devono restare).
  final PercorsoCalcolato? senzaTraffico;

  /// Quanto ha detto di perdere in tutto chi ha dato il traffico (TomTom,
  /// dal sommario), code e rallentamento sparso: per rimetterlo uguale
  /// quando il traffico si riporta su un percorso rifatto. `null` se ha
  /// dato solo le code.
  final Duration? ritardoDichiarato;

  /// Cosa fa con le ZTL: quali evita, da quali passa, di quale chiedere il
  /// permesso. `null` dove le ZTL non si guardano (Valhalla, le prove).
  final ZtlDelViaggio? ztl;

  /// Il consumo stimato da TomTom col modello dell'auto, salite e discese
  /// comprese: kWh per l'elettrica, litri per la termica. `null` se non
  /// gliel'abbiamo chiesto (o non l'ha detto).
  final double? consumoTomTom;

  /// Dove si paga il pedaggio: i tratti a pagamento, in metri sulla
  /// geometria dei [punti]. Vuota se non se ne paga, o se il motore non dice
  /// dove ([conPedaggi] resta vero).
  final List<TrattoPedaggio> pedaggi;

  /// Il pedaggio vero in euro, se il motore dei percorsi lo sa (HERE,
  /// TollGuru); `null`: lo stima [TariffaPedaggio.stima].
  final double? prezzoPedaggio;

  /// I pedaggi veri, casello per casello, dove si pagano (HERE): con
  /// questi [TariffaPedaggio.stima] non stima, somma quelli ancora da
  /// pagare. `null`: non si sanno, si stima.
  final List<PagamentoPedaggio>? pagamentiPedaggio;

  /// I pezzi della geometria rifatti sulle strade di OpenStreetMap che la
  /// mappa disegna (`correggiContromano`), `(da, a, raccordo)` in metri sui
  /// [punti]: nei primi e negli ultimi [raccordo] metri il pezzo si stacca
  /// dalla linea del fornitore per arrivare sulla strada, in mezzo è già
  /// sulla strada. La scena 3D appoggia la linea del fornitore sulle strade
  /// spostandola di qualche metro; questi pezzi sono già al loro posto e non
  /// si spostano («il tratto verde è al centro, non strettamente a destra»).
  final List<(double, double, double)> suStrada;

  /// Coi pedaggi veri: anche sotto il traffico, che si rifà da
  /// [senzaTraffico] e non deve perderli.
  PercorsoCalcolato conPagamenti(List<PagamentoPedaggio>? pagamenti) =>
      _copia(pagamentiPedaggio: pagamenti, senzaTraffico: senzaTraffico?.conPagamenti(pagamenti));

  /// Il percorso da cui partire per applicare il traffico.
  PercorsoCalcolato get base => senzaTraffico ?? this;

  /// Con quello che fa con le ZTL, anche sotto il traffico: un traffico
  /// rifatto non deve farlo dimenticare.
  PercorsoCalcolato conZtl(ZtlDelViaggio? ztl) => _copia(ztl: ztl, senzaTraffico: senzaTraffico?.conZtl(ztl));

  /// Il limite sul segmento [i], se si conosce.
  int? limiteSul(int i) => i >= 0 && i < limiti.length ? limiti[i] : null;

  PercorsoCalcolato _copia({
    List<Tratto>? tratti,
    List<Manovra>? manovre,
    List<int?>? limiti,
    List<Coda>? code,
    Duration? ritardoTraffico,
    double? trafficoDaM,
    bool? trafficoVero,
    PercorsoCalcolato? senzaTraffico,
    Duration? ritardoDichiarato,
    ZtlDelViaggio? ztl,
    List<PagamentoPedaggio>? pagamentiPedaggio,
  }) =>
      PercorsoCalcolato(
        punti: punti,
        tratti: tratti ?? this.tratti,
        manovre: manovre ?? this.manovre,
        limiti: limiti ?? this.limiti,
        conPedaggi: conPedaggi,
        conAutostrade: conAutostrade,
        conTraghetti: conTraghetti,
        code: code ?? this.code,
        ritardoTraffico: ritardoTraffico ?? this.ritardoTraffico,
        trafficoDaM: trafficoDaM ?? this.trafficoDaM,
        trafficoVero: trafficoVero ?? this.trafficoVero,
        senzaTraffico: senzaTraffico ?? this.senzaTraffico,
        ritardoDichiarato: ritardoDichiarato ?? this.ritardoDichiarato,
        ztl: ztl ?? this.ztl,
        consumoTomTom: consumoTomTom,
        pedaggi: pedaggi,
        prezzoPedaggio: prezzoPedaggio,
        pagamentiPedaggio: pagamentiPedaggio ?? this.pagamentiPedaggio,
        suStrada: suStrada,
      );

  PercorsoCalcolato conLimiti(List<int?> limiti) => _copia(limiti: limiti);

  /// Le stesse cose con altre [code], e il resto com'è: per la coda vista
  /// dall'auto, che non cambia i tempi.
  PercorsoCalcolato conCode(List<Coda> code) => _copia(code: code);

  /// La stessa strada con la parte da [daM] in avanti coi tempi, le code e
  /// il ritardo del traffico riletto (vedi `conTrafficoDavanti`).
  PercorsoCalcolato conTrafficoDa(
    double daM, {
    required List<Tratto> tratti,
    required List<Coda> code,
    required Duration ritardoTraffico,
  }) =>
      _copia(tratti: tratti, code: code, ritardoTraffico: ritardoTraffico, trafficoDaM: daM, trafficoVero: true);

  /// Lo stesso viaggio su una geometria ritoccata (un pezzo ridisegnato sulle
  /// strade vere, vedi `correggiContromano`): punti, manovre, limiti e tutto
  /// quello che si conta in metri sulla geometria. Tempi e consumi restano.
  PercorsoCalcolato conGeometria({
    required List<Punto> punti,
    required List<Manovra> manovre,
    required List<int?> limiti,
    required List<Coda> code,
    required List<TrattoPedaggio> pedaggi,
    required List<PagamentoPedaggio>? pagamentiPedaggio,
    required PercorsoCalcolato? senzaTraffico,
    List<(double, double, double)> suStrada = const [],
    double? trafficoDaM,
  }) =>
      PercorsoCalcolato(
        punti: punti,
        tratti: tratti,
        manovre: manovre,
        limiti: limiti,
        conPedaggi: conPedaggi,
        conAutostrade: conAutostrade,
        conTraghetti: conTraghetti,
        code: code,
        ritardoTraffico: ritardoTraffico,
        trafficoDaM: trafficoDaM ?? this.trafficoDaM,
        trafficoVero: trafficoVero,
        senzaTraffico: senzaTraffico,
        ritardoDichiarato: ritardoDichiarato,
        ztl: ztl,
        consumoTomTom: consumoTomTom,
        pedaggi: pedaggi,
        prezzoPedaggio: prezzoPedaggio,
        pagamentiPedaggio: pagamentiPedaggio,
        suStrada: suStrada,
      );

  /// Con le corsie di ogni manovra (dalla risposta OSRM dello stesso
  /// percorso): se le manovre non tornano una a una, niente corsie.
  PercorsoCalcolato conCorsie(List<List<Corsia>> corsie) {
    if (corsie.length != manovre.length) return this;
    return _copia(manovre: [for (var i = 0; i < manovre.length; i++) manovre[i].conCorsie(corsie[i])]);
  }

  /// Col traffico di adesso: dentro ogni coda i tratti vanno piano quanto
  /// basta a perdere il suo ritardo (o alla velocità della coda, se è più
  /// lenta), così arrivo e consumi ne tengono conto. [code] con le distanze
  /// sui [punti] di questo percorso.
  ///
  /// [totale]: quanto dice di perdere in tutto chi dà il traffico (vedi
  /// [ritardoDalSommario]). La parte che non sta nelle code — il
  /// rallentamento sparso, i semafori dell'ora di punta — si spalma sul
  /// resto della strada, al massimo [quotaMassimaSparsa] del tempo senza
  /// traffico: un numero sballato non deve raddoppiare il viaggio.
  ///
  /// [ritardoTraffico] è quanto si perde davvero coi tempi nuovi: prima
  /// era la somma dei ritardi dichiarati, anche quando la velocità della
  /// coda ne faceva perdere meno (o di più), e l'arrivo non tornava col
  /// «+N min» scritto accanto.
  PercorsoCalcolato conTraffico(List<Coda> code, {Duration? totale}) {
    // Sempre dal percorso senza traffico: le code di prima non si sommano.
    if (senzaTraffico case final b?) return b.conTraffico(code, totale: totale);
    final nuovi = List<Tratto>.of(tratti);
    // Dove comincia ogni tratto, in metri.
    final inizio = <double>[];
    var m = 0.0;
    for (final t in tratti) {
      inizio.add(m);
      m += t.lunghezzaM;
    }
    // Le distanze delle code sono sulla geometria; i tratti sono scalati
    // sulle lunghezze di Valhalla: si riportano sulla stessa misura.
    final geometrica = Linea(punti).lunghezzaM;
    final k = geometrica > 0 ? m / geometrica : 1.0;
    final inCoda = List<bool>.filled(nuovi.length, false);
    var dichiaratoNelleCode = 0.0;
    for (final c in code) {
      dichiaratoNelleCode += c.ritardo.inMilliseconds / 1000;
      final da = c.daM * k, a = c.aM * k;
      final dentro = [
        for (var i = 0; i < nuovi.length; i++)
          if (inizio[i] + nuovi[i].lunghezzaM > da && inizio[i] < a) i,
      ];
      if (dentro.isEmpty) continue;
      for (final i in dentro) {
        inCoda[i] = true;
      }
      final secondi = dentro.fold(0.0, (s, i) => s + nuovi[i].secondi);
      final lunghezza = dentro.fold(0.0, (s, i) => s + nuovi[i].lunghezzaM);
      if (lunghezza <= 0) continue;
      // La velocità che fa perdere il ritardo dichiarato, e quella detta
      // della coda: vale la più lenta, perché sono due misure dello stesso
      // rallentamento e la più prudente è quella che non fa arrivare tardi
      // senza dirlo.
      final ritardo = c.ritardo.inMilliseconds / 1000;
      final perIlRitardo = ritardo > 0 ? lunghezza / (secondi + ritardo) * 3.6 : null;
      final kmh = switch ((c.velocitaKmh, perIlRitardo)) {
        (final double v?, final double r?) => math.min(v, r),
        (final double v?, null) => v,
        (null, final double r?) => r,
        _ => null,
      };
      if (kmh == null) continue;
      final v = kmh.clamp(3.0, 130.0);
      for (final i in dentro) {
        final t = nuovi[i];
        if (v < t.velocitaKmh) nuovi[i] = Tratto(lunghezzaM: t.lunghezzaM, velocitaKmh: v, dislivelloM: t.dislivelloM);
      }
    }
    // Il ritardo che non sta nelle code, sul resto della strada.
    final sparso = (totale?.inMilliseconds ?? 0) / 1000 - dichiaratoNelleCode;
    if (sparso > 0) {
      final fuori = [
        for (var i = 0; i < nuovi.length; i++)
          if (!inCoda[i]) i,
      ];
      final secondiFuori = fuori.fold(0.0, (s, i) => s + nuovi[i].secondi);
      final senza = tratti.fold(0.0, (s, t) => s + t.secondi);
      final aggiunti = math.min(sparso, senza * quotaMassimaSparsa);
      if (secondiFuori > 0 && aggiunti > 0) {
        final lento = secondiFuori / (secondiFuori + aggiunti);
        for (final i in fuori) {
          final t = nuovi[i];
          nuovi[i] = Tratto(lunghezzaM: t.lunghezzaM, velocitaKmh: t.velocitaKmh * lento, dislivelloM: t.dislivelloM);
        }
      }
    }
    final prima = tratti.fold(0.0, (s, t) => s + t.secondi);
    final dopo = nuovi.fold(0.0, (s, t) => s + t.secondi);
    return _copia(
      tratti: nuovi,
      code: code,
      ritardoTraffico: Duration(seconds: math.max(0.0, dopo - prima).round()),
      trafficoVero: true,
      senzaTraffico: this,
      ritardoDichiarato: totale,
    );
  }

  /// Quanto del tempo senza traffico si può aggiungere, al più, per il
  /// rallentamento fuori dalle code.
  static const quotaMassimaSparsa = 0.5;

  /// I metri fatti su ogni strada.
  Map<String, double> get _metriPerStrada {
    final metri = <String, double>{};
    for (final m in manovre) {
      final nome = m.strada.split(', ').first.trim();
      if (nome.isEmpty) continue;
      metri[nome] = (metri[nome] ?? 0) + m.lunghezzaM;
    }
    return metri;
  }

  /// La strada fatta più a lungo («A1», «E45»): per chiamare il percorso.
  String get stradaPrincipale {
    final metri = _metriPerStrada;
    if (metri.isEmpty) return '';
    return (metri.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  /// Per distinguerlo dagli [altri] percorsi: la strada più lunga che gli
  /// altri non fanno (se tutti fanno la stessa autostrada, «via A27» non
  /// dice niente).
  String stradaDistintiva(Iterable<PercorsoCalcolato> altri) {
    final loro = {for (final a in altri) ...a._metriPerStrada.keys};
    final mie = _metriPerStrada.entries.where((e) => !loro.contains(e.key) && e.value >= 500).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return mie.isEmpty ? stradaPrincipale : mie.first.key;
  }

  /// Dalle `steps` del formato OSRM di Valhalla: per ogni manovra le corsie
  /// dell'incrocio in cui la si fa.
  static List<List<Corsia>> corsieDaOsrm(Map<String, Object?> json) {
    List<Map> mappe(Object? x) => ((x as List?) ?? const []).whereType<Map>().toList();
    final elenco = <List<Corsia>>[];
    final rotta = mappe(json['routes']).firstOrNull;
    for (final leg in mappe(rotta?['legs'])) {
      for (final passo in mappe(leg['steps'])) {
        final incrocio = mappe(passo['intersections']).firstOrNull;
        elenco.add([
          for (final c in mappe(incrocio?['lanes']))
            Corsia(
              [
                for (final d in ((c['indications'] as List?) ?? const []).whereType<String>())
                  if (DirezioneCorsia.da(d) case final x?) x,
              ],
              giusta: c['valid'] == true,
              consigliata: DirezioneCorsia.da('${c['valid_indication'] ?? ''}'),
            ),
        ]);
      }
    }
    return elenco;
  }

  double get lunghezzaM => tratti.fold(0, (s, t) => s + t.lunghezzaM);
  Duration get durata => Duration(seconds: tratti.fold(0.0, (s, t) => s + t.secondi).round());

  /// Quota che Valhalla usa quando non ha il modello del terreno.
  static const _senzaQuota = -400.0;

  /// Legge la risposta di `/route`. Ogni segmento del tracciato diventa un
  /// tratto: velocità dalla sua manovra (lunghezza / tempo), dislivello dal
  /// profilo altimetrico campionato ogni `elevation_interval` metri.
  static PercorsoCalcolato daValhalla(Map<String, Object?> json) {
    final trip = json['trip'] as Map<String, Object?>;
    final punti = <Punto>[];
    final tratti = <Tratto>[];
    final manovre = <Manovra>[];
    // Le manovre su strade a pagamento (`toll`), da quale a quale punto.
    final aPagamento = <({int da, int a, bool vignetta, String? paese})>[];

    for (final leg in (trip['legs'] as List).cast<Map<String, Object?>>()) {
      final base = punti.isEmpty ? 0 : punti.length - 1;
      final forma = decodificaPolyline(leg['shape'] as String);
      punti.addAll(punti.isEmpty ? forma : forma.skip(1));
      final linea = Linea(forma);
      final quota = _Profilo(
        ((leg['elevation'] as List?) ?? const []).map((e) => (e as num).toDouble()).toList(),
        (leg['elevation_interval'] as num?)?.toDouble() ?? 0,
      );

      for (final m in (leg['maneuvers'] as List).cast<Map<String, Object?>>()) {
        final da = m['begin_shape_index'] as int, a = m['end_shape_index'] as int;
        final lunghezza = (m['length'] as num).toDouble() * 1000;
        final secondi = (m['time'] as num).toDouble();
        manovre.add(Manovra(
          istruzione: m['instruction'] as String? ?? '',
          lunghezzaM: lunghezza,
          secondi: secondi,
          inizio: base + da,
          tipo: m['type'] as int? ?? 0,
          voce: m['verbal_pre_transition_instruction'] as String? ?? m['instruction'] as String? ?? '',
          strada: ((m['street_names'] as List?) ?? const []).cast<String>().join(', '),
          uscita: _testi(m['sign'], 'exit_number_elements'),
          verso: [
            _testi(m['sign'], 'exit_branch_elements'),
            _testi(m['sign'], 'exit_toward_elements'),
          ].where((t) => t.isNotEmpty).join(' · '),
          uscitaRotonda: m['roundabout_exit_count'] as int?,
        ));
        if (m['toll'] == true) aPagamento.add((da: base + da, a: base + a, vignetta: false, paese: null));
        if (a <= da || lunghezza <= 0 || secondi <= 0) continue;
        final kmh = lunghezza / secondi * 3.6;
        // Le distanze fra i punti non tornano mai al metro con quelle di
        // Valhalla: si scalano perché la manovra misuri quanto dice lui.
        final geometrica = linea.cumulate[a] - linea.cumulate[da];
        final scala = geometrica > 0 ? lunghezza / geometrica : 0.0;
        for (var i = da + 1; i <= a; i++) {
          final metri = (linea.cumulate[i] - linea.cumulate[i - 1]) * scala;
          if (metri <= 0) continue;
          tratti.add(Tratto(
            lunghezzaM: metri,
            velocitaKmh: kmh,
            dislivelloM: quota.a(linea.cumulate[i]) - quota.a(linea.cumulate[i - 1]),
          ));
        }
      }
    }
    final sommario = (trip['summary'] as Map?) ?? const {};
    return PercorsoCalcolato(
      punti: punti,
      tratti: tratti,
      manovre: manovre,
      conPedaggi: sommario['has_toll'] == true,
      conAutostrade: sommario['has_highway'] == true,
      conTraghetti: sommario['has_ferry'] == true,
      pedaggi: trattiDaIndici(punti, aPagamento),
    );
  }
}

/// I testi di un elemento del cartello di Valhalla (`sign`).
String _testi(Object? cartello, String chiave) {
  if (cartello is! Map) return '';
  return ((cartello[chiave] as List?) ?? const [])
      .whereType<Map>()
      .map((e) => '${e['text'] ?? ''}')
      .where((t) => t.isNotEmpty)
      .take(3)
      .join(', ');
}

class _Profilo {
  _Profilo(List<double> campioni, this.passoM)
      : _q = campioni.any((q) => q <= PercorsoCalcolato._senzaQuota) ? const [] : campioni;

  final List<double> _q;
  final double passoM;

  double a(double m) {
    if (_q.isEmpty || passoM <= 0) return 0;
    final x = m / passoM;
    final i = x.floor();
    if (i >= _q.length - 1) return _q.last;
    return _q[i] + (x - i) * (_q[i + 1] - _q[i]);
  }
}

/// Il motore dei percorsi non ha risposto, o ha risposto di no: vale per
/// Valhalla e per TomTom, che sopra devono essere la stessa cosa.
class ErrorePercorso implements Exception {
  const ErrorePercorso(this.messaggio, {this.stato});
  final String messaggio;
  final int? stato;

  /// Troppe richieste in questo secondo, non la quota finita: fra un attimo
  /// la stessa richiesta passa. TomTom lo dice col 429 («You have exceeded
  /// the permitted rate limit»), o col 403 «Developer Over Qps».
  bool get troppeInUnSecondo =>
      stato == 429 || (stato == 403 && RegExp('over qps|rate limit', caseSensitive: false).hasMatch(messaggio));

  @override
  String toString() => 'percorso: $messaggio';
}

/// Come guidare: più veloce, o più piano per consumare meno. Come la
/// «velocità di riferimento» di ABRP: Valhalla sceglie strade e tempi con
/// quel massimo, e il consumo si stima su quelle velocità.
enum ModoGuida {
  veloce('Più veloce', null),
  equilibrato('Equilibrato', 120),
  risparmio('Risparmio', 100);

  const ModoGuida(this.nome, this.velocitaMassima);

  final String nome;

  /// km/h; `null`: quelle della strada.
  final int? velocitaMassima;
}

/// Le scelte del percorso, come in ogni navigatore.
class OpzioniPercorso {
  const OpzioniPercorso({
    this.modo = ModoGuida.veloce,
    this.evitaPedaggi = false,
    this.evitaAutostrade = false,
    this.evitaTraghetti = false,
    this.evitaZtl = true,
    this.ricalcoloAutomatico = true,
    this.classePedaggio = ClassePedaggio.a,
    this.euroAlKm = TariffaPedaggio.euroAlKmPredefinito,
    this.euroAlKwh = euroAlKwhPredefinito,
    this.euroAlLitro = euroAlLitroPredefinito,
  });

  /// I prezzi di partenza per il costo del viaggio, nel riepilogo all'arrivo:
  /// l'energia fra casa e colonnine, e un litro di carburante.
  static const euroAlKwhPredefinito = 0.30;
  static const euroAlLitroPredefinito = 1.80;

  factory OpzioniPercorso.daJson(Map<String, Object?> j) => OpzioniPercorso(
        modo: ModoGuida.values.where((m) => m.name == j['modo']).firstOrNull ?? ModoGuida.veloce,
        evitaPedaggi: j['evita_pedaggi'] as bool? ?? false,
        evitaAutostrade: j['evita_autostrade'] as bool? ?? false,
        evitaTraghetti: j['evita_traghetti'] as bool? ?? false,
        evitaZtl: j['evita_ztl'] as bool? ?? true,
        ricalcoloAutomatico: j['ricalcolo_automatico'] as bool? ?? true,
        classePedaggio: ClassePedaggio.da(j['classe_pedaggio']),
        euroAlKm: switch (j['euro_al_km']) {
          final num n when n > 0 => n.toDouble(),
          _ => TariffaPedaggio.euroAlKmPredefinito,
        },
        euroAlKwh: switch (j['euro_al_kwh']) {
          final num n when n > 0 => n.toDouble(),
          _ => euroAlKwhPredefinito,
        },
        euroAlLitro: switch (j['euro_al_litro']) {
          final num n when n > 0 => n.toDouble(),
          _ => euroAlLitroPredefinito,
        },
      );

  final ModoGuida modo;
  final bool evitaPedaggi;
  final bool evitaAutostrade;
  final bool evitaTraghetti;

  /// Girare al largo le ZTL attive per cui non si ha il permesso (o non si è
  /// ancora risposto): «Evita ZTL», acceso di serie. Spento, il percorso ci
  /// passa e la guida avvisa prima del varco, come sempre.
  final bool evitaZtl;

  /// In guida, se il consumo vero si allontana dal previsto: ricalcolare da
  /// soli le soste, o chiederlo prima. Fuori percorso si ricalcola sempre.
  final bool ricalcoloAutomatico;

  /// La classe del veicolo al casello, e quanto costa al km la classe A:
  /// per stimare il pedaggio (vedi [TariffaPedaggio]). Non cambiano la
  /// strada.
  final ClassePedaggio classePedaggio;
  final double euroAlKm;

  /// Quanto costano un kWh e un litro, per il costo del viaggio all'arrivo
  /// (`RiepilogoViaggio`). Non cambiano la strada.
  final double euroAlKwh, euroAlLitro;

  TariffaPedaggio get tariffaPedaggio => TariffaPedaggio(classe: classePedaggio, euroAlKmClasseA: euroAlKm);

  /// Le stesse opzioni per scegliere la strada: cambia solo come si stima
  /// il pedaggio, e il percorso non va rifatto.
  bool stessaStrada(OpzioniPercorso o) =>
      o.modo == modo &&
      o.evitaPedaggi == evitaPedaggi &&
      o.evitaAutostrade == evitaAutostrade &&
      o.evitaTraghetti == evitaTraghetti &&
      o.evitaZtl == evitaZtl;

  OpzioniPercorso copia({
    ModoGuida? modo,
    bool? evitaPedaggi,
    bool? evitaAutostrade,
    bool? evitaTraghetti,
    bool? evitaZtl,
    bool? ricalcoloAutomatico,
    ClassePedaggio? classePedaggio,
    double? euroAlKm,
    double? euroAlKwh,
    double? euroAlLitro,
  }) =>
      OpzioniPercorso(
        modo: modo ?? this.modo,
        evitaPedaggi: evitaPedaggi ?? this.evitaPedaggi,
        evitaAutostrade: evitaAutostrade ?? this.evitaAutostrade,
        evitaTraghetti: evitaTraghetti ?? this.evitaTraghetti,
        evitaZtl: evitaZtl ?? this.evitaZtl,
        ricalcoloAutomatico: ricalcoloAutomatico ?? this.ricalcoloAutomatico,
        classePedaggio: classePedaggio ?? this.classePedaggio,
        euroAlKm: euroAlKm ?? this.euroAlKm,
        euroAlKwh: euroAlKwh ?? this.euroAlKwh,
        euroAlLitro: euroAlLitro ?? this.euroAlLitro,
      );

  Map<String, Object?> toJson() => {
        'modo': modo.name,
        'evita_pedaggi': evitaPedaggi,
        'evita_autostrade': evitaAutostrade,
        'evita_traghetti': evitaTraghetti,
        'evita_ztl': evitaZtl,
        'ricalcolo_automatico': ricalcoloAutomatico,
        'classe_pedaggio': classePedaggio.name,
        'euro_al_km': euroAlKm,
        'euro_al_kwh': euroAlKwh,
        'euro_al_litro': euroAlLitro,
      };

  /// I `costing_options.auto` di Valhalla: 0 vuol dire «solo se non c'è
  /// altro modo».
  Map<String, Object> get valhalla => {
        if (modo.velocitaMassima case final v?) 'top_speed': v,
        if (evitaPedaggi) 'use_tolls': 0.0,
        if (evitaAutostrade) 'use_highways': 0.0,
        if (evitaTraghetti) 'use_ferry': 0.0,
      };

  /// «Risparmio · senza pedaggi»: per dire in breve com'è calcolato.
  String get riassunto => [
        modo.nome,
        if (evitaPedaggi) 'senza pedaggi',
        if (evitaAutostrade) 'senza autostrade',
        if (evitaTraghetti) 'senza traghetti',
        if (!evitaZtl) 'anche nelle ZTL',
      ].join(' · ');
}

/// Il client di Valhalla, sul server gratuito (vedi `valhalla/`).
class ClienteValhalla {
  ClienteValhalla(this.indirizzo, {http.Client? client, this.chiave}) : _http = client ?? http.Client();

  final Uri indirizzo;

  /// Se il server la chiede (Caddy davanti a Valhalla).
  final String? chiave;
  final http.Client _http;

  Map<String, String> get _intestazioni =>
      {'content-type': 'application/json', if (chiave != null) 'x-gdanav-chiave': chiave!};

  Map<String, Object?> _corpo(
    List<Map<String, Object?>> luoghi,
    String lingua,
    OpzioniPercorso opzioni, {
    List<Rettangolo> evita = const [],
  }) {
    final costi = opzioni.valhalla;
    return {
      'locations': luoghi,
      'costing': 'auto',
      if (costi.isNotEmpty) 'costing_options': {'auto': costi},
      // Le ZTL da girare al largo (`PercorsiConZtl`), come le «aree da
      // evitare» di TomTom.
      if (evita.isNotEmpty) 'exclude_polygons': [for (final r in evita) r.perValhalla()],
      'units': 'kilometers',
      'language': lingua,
      'elevation_interval': 30,
    };
  }

  Future<Map<String, Object?>> _route(Map<String, Object?> corpo) async {
    final r = await _http.post(indirizzo.resolve('route'), headers: _intestazioni, body: jsonEncode(corpo)).timeout(
        const Duration(seconds: 60),
        onTimeout: () => throw const ErrorePercorso('il server dei percorsi non risponde'));
    final testo = utf8.decode(r.bodyBytes);
    if (r.statusCode != 200) {
      // Valhalla risponde in JSON; Caddy davanti (chiave sbagliata) no.
      String? messaggio;
      try {
        messaggio = (jsonDecode(testo) as Map<String, Object?>)['error'] as String?;
      } on FormatException {
        messaggio = testo.trim().isEmpty ? null : testo.trim();
      }
      throw ErrorePercorso(messaggio ?? 'errore ${r.statusCode}', stato: r.statusCode);
    }
    return jsonDecode(testo) as Map<String, Object?>;
  }

  /// Il percorso fra le [tappe] (partenza, tappe intermedie, arrivo), con
  /// corsie e limiti di velocità, lontano dai rettangoli di [evita] (le ZTL
  /// senza permesso).
  Future<PercorsoCalcolato> calcola(
    List<Punto> tappe, {
    String lingua = 'it-IT',
    OpzioniPercorso opzioni = const OpzioniPercorso(),
    List<Rettangolo> evita = const [],
  }) =>
      _calcola([
        for (final (i, p) in tappe.indexed) _luogo(p, partenza: i == 0),
      ], lingua, opzioni, evita: evita);

  /// Un luogo per Valhalla. La partenza, se si sa dove si sta andando, con la
  /// direzione: il percorso nuovo parte nel verso in cui si va (vedi
  /// [direzioneDiPartenza]).
  static Map<String, Object?> _luogo(Punto p, {bool partenza = false}) => {
        'lat': p.lat,
        'lon': p.lon,
        if (partenza)
          if (direzioneDiPartenza(p) case final verso?) ...{'heading': verso, 'heading_tolerance': 60},
      };

  Future<PercorsoCalcolato> _calcola(
    List<Map<String, Object?>> luoghi,
    String lingua,
    OpzioniPercorso opzioni, {
    List<Rettangolo> evita = const [],
  }) async {
    final corpo = _corpo(luoghi, lingua, opzioni, evita: evita);
    final json = await _route(corpo);
    return _arricchisci(PercorsoCalcolato.daValhalla(json), json, corpo);
  }

  /// Fino a [quante] percorsi diversi da [da] ad [a] (il migliore per primo),
  /// senza corsie né limiti: per scegliere. Quello scelto si ricalcola con
  /// [seguendo].
  Future<List<PercorsoCalcolato>> alternative(
    Punto da,
    Punto a, {
    int quante = 2,
    String lingua = 'it-IT',
    OpzioniPercorso opzioni = const OpzioniPercorso(),
    List<Rettangolo> evita = const [],
  }) async {
    final json = await _route({
      ..._corpo([
        _luogo(da, partenza: true),
        _luogo(a),
      ], lingua, opzioni, evita: evita),
      'alternates': quante,
    });
    return [
      PercorsoCalcolato.daValhalla(json),
      for (final alt in ((json['alternates'] as List?) ?? const []).whereType<Map>())
        if (alt['trip'] is Map) PercorsoCalcolato.daValhalla({'trip': alt['trip']}),
    ];
  }

  /// Rifà [scelto] (una delle [alternative]) con corsie e limiti: passa da
  /// qualche suo punto, ognuno con la direzione in cui lo si percorre, così
  /// Valhalla non cambia strada né carreggiata.
  Future<PercorsoCalcolato> seguendo(
    PercorsoCalcolato scelto, {
    String lingua = 'it-IT',
    OpzioniPercorso opzioni = const OpzioniPercorso(),
    int passaggi = 8,
  }) {
    final p = scelto.punti;
    final linea = Linea(p);
    final luoghi = <Map<String, Object?>>[
      {'lat': p.first.lat, 'lon': p.first.lon},
    ];
    for (var k = 1; k <= passaggi; k++) {
      final m = linea.lunghezzaM * k / (passaggi + 1);
      final i = linea.cumulate.indexWhere((c) => c >= m).clamp(1, p.length - 1);
      luoghi.add({
        'lat': p[i].lat,
        'lon': p[i].lon,
        'type': 'through',
        'heading': rottaGradi(p[i - 1], p[i]).round(),
        'heading_tolerance': 45,
      });
    }
    luoghi.add({'lat': p.last.lat, 'lon': p.last.lon});
    return _calcola(luoghi, lingua, opzioni);
  }

  Future<PercorsoCalcolato> _arricchisci(
    PercorsoCalcolato percorso,
    Map<String, Object?> json,
    Map<String, Object?> corpo,
  ) async {
    // Le corsie agli svincoli: le dà solo il formato OSRM dello stesso
    // percorso. Sono un di più: se non arrivano si guida lo stesso.
    try {
      final r = await _http
          .post(
            indirizzo.resolve('route'),
            headers: _intestazioni,
            body: jsonEncode({...corpo, 'format': 'osrm', 'elevation_interval': 0}),
          )
          .timeout(const Duration(seconds: 30));
      if (r.statusCode == 200) {
        percorso = percorso.conCorsie(
          PercorsoCalcolato.corsieDaOsrm(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>),
        );
      }
    } catch (_) {}
    // I limiti di velocità sono un di più: se il server non li dà, si guida
    // lo stesso.
    try {
      final limiti = <int?>[];
      for (final leg in ((json['trip'] as Map)['legs'] as List).cast<Map<String, Object?>>()) {
        final forma = leg['shape'] as String;
        final n = decodificaPolyline(forma).length;
        limiti.addAll(await _limitiTratto(forma, n));
      }
      if (limiti.length == percorso.punti.length - 1) return percorso.conLimiti(limiti);
      ultimoErroreLimiti = 'limiti: ${limiti.length} invece di ${percorso.punti.length - 1}';
    } catch (e) {
      ultimoErroreLimiti ??= '$e';
    }
    return percorso;
  }

  /// Chiede a `/trace_attributes` i limiti lungo il tracciato di una tappa:
  /// `edge_walk` segue esattamente le strade del percorso.
  Future<List<int?>> _limitiTratto(String forma, int punti) async {
    // `edge_walk` segue esattamente le strade; se non ci riesce (punti
    // doppi dove si passa per un punto di mezzo), `map_snap` le ritrova.
    Object? errore;
    for (final modo in const ['edge_walk', 'map_snap']) {
      final r = await _http.post(
        indirizzo.resolve('trace_attributes'),
        headers: _intestazioni,
        body: jsonEncode({
          'encoded_polyline': forma,
          'shape_match': modo,
          'costing': 'auto',
          'filters': {
            'attributes': ['edge.speed_limit', 'edge.begin_shape_index', 'edge.end_shape_index'],
            'action': 'include',
          },
        }),
      );
      if (r.statusCode == 200) {
        return limitiDaTraccia(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>, punti);
      }
      errore = 'limiti ($modo): ${r.statusCode} ${utf8.decode(r.bodyBytes)}';
    }
    ultimoErroreLimiti = '$errore';
    throw ErrorePercorso('$errore');
  }

  /// Il limite della strada dove si sta andando, senza percorso: le ultime
  /// posizioni ([tracciato], la più recente per ultima) si appoggiano alle
  /// strade (`map_snap`), e conta l'ultima strada. `null` se la strada non
  /// ha un limite noto, o se il server non risponde.
  Future<int?> limiteQui(List<Punto> tracciato) async {
    if (tracciato.length < 2) return null;
    final r = await _http
        .post(
          indirizzo.resolve('trace_attributes'),
          headers: _intestazioni,
          body: jsonEncode({
            'shape': [
              for (final p in tracciato) {'lat': p.lat, 'lon': p.lon},
            ],
            'shape_match': 'map_snap',
            'costing': 'auto',
            'filters': {
              'attributes': ['edge.speed_limit'],
              'action': 'include',
            },
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    return limiteInFondo(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>);
  }

  /// Il limite dell'ultima strada di `/trace_attributes`: quella dove si è.
  /// Quello di una strada di prima non vale: si è girati.
  static int? limiteInFondo(Map<String, Object?> json) {
    final strade = ((json['edges'] as List?) ?? const []).cast<Map<String, Object?>>();
    if (strade.isEmpty) return null;
    final v = strade.last['speed_limit'];
    if (v is! num || v <= 0 || v > 200) return null;
    return v.round();
  }

  /// Perché gli ultimi limiti non sono arrivati (per le prove).
  String? ultimoErroreLimiti;

  /// Da `edges` di `/trace_attributes` a un limite per segmento.
  static List<int?> limitiDaTraccia(Map<String, Object?> json, int punti) {
    final limiti = List<int?>.filled(punti - 1 < 0 ? 0 : punti - 1, null);
    for (final e in ((json['edges'] as List?) ?? const []).cast<Map<String, Object?>>()) {
      final v = e['speed_limit'];
      final da = e['begin_shape_index'], a = e['end_shape_index'];
      if (v is! num || v <= 0 || v > 200 || da is! int || a is! int) continue;
      for (var i = da; i < a && i < limiti.length; i++) {
        limiti[i] = v.round();
      }
    }
    return limiti;
  }

  void chiudi() => _http.close();
}
