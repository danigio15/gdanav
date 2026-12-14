import '../geo/geo.dart';

/* ─── Il GPS che si addormenta a passo d'uomo ───────────────────────────────
 *
 * Dal campo, in coda a una rotonda: «segna che sto ancora alla rotonda ma
 * sono fermo nella strada che dovevo girare, nel traffico». A passo d'uomo
 * il telefono si crede fermo: il GPS continua a dire lo stesso punto, quello
 * di quando ha rallentato, o tace e a chi glielo chiede ridà quello. L'auto
 * intanto fa dieci, venti, quaranta metri, e la freccia resta dov'era: per la
 * guida ogni lettura era buona, e diceva «sei ancora lì».
 *
 * L'auto però lo sa, quanta strada fa: il suo tachimetro conta le ruote, e a
 * passo d'uomo è giusto come a cento all'ora. [GpsAddormentato] tiene il
 * conto dei metri fatti secondo lui, e di ogni lettura del GPS dice se è la
 * stessa di prima mentre l'auto si è spostata di più di [stradaM]: quella
 * lettura non dice dove si è, dice dove si era. Chi guida la scarta e va
 * avanti lungo il percorso coi metri del tachimetro ([StimaSenzaGps]),
 * finché il GPS non si sveglia e dice un punto nuovo.
 *
 * Senza il tachimetro dell'auto non si sa niente, e non cambia niente. */

/// Vedi sopra.
class GpsAddormentato {
  GpsAddormentato({this.stessoPostoM = 0.5, this.stradaM = 5, this.silenzio = const Duration(seconds: 3)});

  /// Due letture più vicine di così sono la stessa: un GPS sveglio, anche a
  /// macchina ferma, balla di più.
  final double stessoPostoM;

  /// Con più strada di così fatta dall'auto, la stessa lettura è vecchia.
  /// Non meno: fermandosi a un semaforo l'ultima lettura è di un attimo
  /// prima, e l'auto fa ancora un metro o due.
  final double stradaM;

  /// Oltre questo silenzio del tachimetro, in mezzo non si conta niente.
  final Duration silenzio;

  Punto? _ancora;
  double _strada = 0, _stradaAllAncora = 0;
  double? _v;
  DateTime? _alle;
  var _nuova = false;

  /// Il tachimetro dell'auto dice [ms] (m/s) [alle]; `null` se tace.
  void tachimetro(double? ms, DateTime alle) {
    final v = _v, da = _alle;
    if (v != null && da != null && alle.isAfter(da)) {
      final d = alle.difference(da);
      if (d <= silenzio) _strada += v * d.inMicroseconds / 1e6;
    }
    _v = ms == null || !ms.isFinite ? null : (ms > 0 ? ms : 0);
    _alle = alle;
  }

  /// Una lettura vera del GPS a [p]: `true` se è quella di prima e intanto
  /// l'auto ha fatto strada.
  bool dorme(Punto p) {
    final a = _ancora;
    if (a == null || distanzaM(a, p) > stessoPostoM) {
      _ancora = p;
      _stradaAllAncora = _strada;
      _nuova = true;
      return false;
    }
    _nuova = false;
    return stradaDallAncora > stradaM;
  }

  /// Se l'ultima lettura passata a [dorme] era un punto nuovo.
  bool get puntoNuovo => _nuova;

  /// I metri fatti dall'auto da quando il GPS dice il punto che dice.
  double get stradaDallAncora => _strada - _stradaAllAncora;

  /// Si ricomincia (un percorso nuovo, la guida finita).
  void dimentica() {
    _ancora = null;
    _nuova = false;
    _stradaAllAncora = _strada;
  }
}
