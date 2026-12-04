import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/stato/avvisi_strada.dart';
import 'package:gdanav_core/gdanav_core.dart';

/// «In autostrada ho incontrato diversi tratti con lavori in corso ma non ho
/// mai avuto un avviso/indicazione in nessun caso.» I lavori che arrivano col
/// traffico del percorso diventano un avviso come le segnalazioni.
void main() {
  // Una strada dritta verso nord, un punto ogni ~1 km.
  final linea = Linea([for (var i = 0; i <= 20; i++) Punto(42 + i * 0.009, 12)]);
  final lavori = Coda(daM: 5000, aM: 6000, ritardo: Duration.zero, livello: 1, tipo: 'Lavori');
  final coda = Coda(daM: 3000, aM: 3500, ritardo: const Duration(minutes: 2), tipo: 'Coda');

  test('i lavori davanti, entro l\'avviso, con i metri che mancano all\'inizio', () {
    final davanti = AvvisiStrada.lavoriSulPercorso(linea, 4200, [coda, lavori], finoM: 1000).toList();
    expect(davanti, hasLength(1));
    final (s, metri) = davanti.single;
    expect(s.tipo, TipoSegnalazione.lavori);
    expect(s.avviso, 'Lavori in corso');
    // Non l'ha segnalata nessuno: non si chiede «c'è ancora?».
    expect(s.fissa, isTrue);
    expect(metri, closeTo(800, 0.1));
    // Il punto è sul percorso, dove cominciano.
    expect(linea.proietta(s.punto).lungoM, closeTo(5000, 5));
  });

  test('troppo lontani, già dentro o passati: niente', () {
    expect(AvvisiStrada.lavoriSulPercorso(linea, 2000, [lavori], finoM: 1000), isEmpty);
    expect(AvvisiStrada.lavoriSulPercorso(linea, 5200, [lavori], finoM: 1000), isEmpty);
    expect(AvvisiStrada.lavoriSulPercorso(linea, 7000, [lavori], finoM: 1000), isEmpty);
  });

  test('lo stesso tratto ha sempre lo stesso nome: si dice una volta sola', () {
    final a = AvvisiStrada.lavoriSulPercorso(linea, 4200, [lavori], finoM: 1000).single.$1;
    final b = AvvisiStrada.lavoriSulPercorso(linea, 4600, [lavori], finoM: 1000).single.$1;
    expect(a.id, b.id);
  });
}
