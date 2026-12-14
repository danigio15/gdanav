import 'package:gdanav_core/gdanav_core.dart';

/* ─── Le strade fra cui scegliere, in guida ────────────────────────────────
 *
 * Dal campo, con la foto dei tasti dell'auto: «sul lato sinistro devi mettere
 * il tasto con ricalcola percorso e mostrare i vari percorsi veloci breve
 * energy saver». Prima di partire le strade si sceglievano; partiti, non più:
 * restava la proposta della guida, quando ne trovava una («Prendila»).
 *
 * Il tasto chiede le strade da dove si è alla meta e le elenca. Il viaggio
 * non cambia finché non se ne tocca una: quella che si sta già facendo è
 * segnata, e toccarla la rifà da qui. */

/// Perché non ci sono strade fra cui scegliere.
enum SenzaStrade {
  /// Con le tappe in mezzo non se ne propongono.
  tappe,

  /// Per questo viaggio il server ne ha una sola.
  una,

  /// Non si sono potute chiedere (il server non risponde).
  errore,

  /// La guida è finita, o non si sa dove si è.
  niente,
}

/// Le strade chieste in guida: [strade] (vuota se non ce ne sono, e allora
/// [perche]), [inUso] quella che si sta già facendo (-1: nessuna di queste),
/// [ricalcolato] se, non essendocene altre, quella di adesso è stata rifatta
/// da dove si è.
typedef StradeDaQui = ({List<PercorsoCalcolato> strade, int inUso, SenzaStrade? perche, bool ricalcolato});

/// Quale delle [strade] è quella di [adesso], o -1: quella che per quasi
/// tutta la sua lunghezza sta sopra la linea di adesso (come
/// `conStradaEco` decide che una strada non è un'altra). Le strade partono
/// da dove si è, quella di adesso da più indietro: per questo si guarda se
/// loro stanno su di lei, e non il contrario.
int stradaInUso(List<PercorsoCalcolato> strade, PercorsoCalcolato adesso, {double lontanoM = 60}) {
  if (adesso.punti.length < 2) return -1;
  final linea = Linea(adesso.punti);
  var migliore = -1;
  var menoFuori = double.infinity;
  for (final (i, s) in strade.indexed) {
    if (s.punti.length < 2) continue;
    final passo = (s.punti.length / 80).ceil().clamp(1, 1 << 20);
    var fuori = 0, tutti = 0;
    for (var j = 0; j < s.punti.length; j += passo) {
      tutti++;
      if (linea.proietta(s.punti[j]).lontanoM > lontanoM) fuori++;
    }
    final parte = fuori / tutti;
    if (parte <= 0.1 && parte < menoFuori) {
      menoFuori = parte;
      migliore = i;
    }
  }
  return migliore;
}

/// «Più breve»: quale delle [strade] ha meno chilometri, se vale la pena
/// dirlo. Non la più rapida né quella a risparmio, che hanno già il loro
/// nome; e solo se i chilometri che si leggono (arrotondati, come sulla riga)
/// sono meno di quelli della più rapida: «più breve» con gli stessi
/// chilometri scritti accanto non direbbe niente. `null` se nessuna.
///
/// Non è una strada chiesta apposta al server: è una di quelle che propone
/// già, chiamata col nome che ha davvero. Se la più corta è anche la più
/// rapida, una «più breve» a parte per quel viaggio non c'è.
int? stradaPiuBreve(List<PercorsoCalcolato> strade, List<EtichettaStrada> etichette) {
  if (strade.length < 2 || etichette.length != strade.length) return null;
  final rapida = etichette.indexOf(EtichettaStrada.piuRapida);
  if (rapida < 0) return null;
  var corta = 0;
  for (var i = 1; i < strade.length; i++) {
    if (strade[i].lunghezzaM < strade[corta].lunghezzaM) corta = i;
  }
  final e = etichette[corta];
  if (e == EtichettaStrada.piuRapida || e == EtichettaStrada.risparmia) return null;
  int km(PercorsoCalcolato p) => (p.lunghezzaM / 1000).round();
  return km(strade[corta]) < km(strade[rapida]) ? corta : null;
}
