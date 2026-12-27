import 'package:gdanav_core/gdanav_core.dart';
import 'package:test/test.dart';

/// «Nel calcolo percorso mi deve far scegliere a me l'autogrill per la
/// sosta.» Il piano sceglie una colonnina; chi guida vuole vedere le altre
/// lì attorno a cui arriva, e prenderne una.
void main() {
  const p = ProfiloVeicolo.esempio;
  final pianificatore = PianificatoreSoste(profilo: p);
  // 450 km: con 60 kWh non si fanno senza fermarsi.
  final lungo = List.generate(450, (_) => const Tratto(lunghezzaM: 1000, velocitaKmh: 120));
  ColonninaSulPercorso colonnina(int km, {Disponibilita d = Disponibilita.sconosciuta}) => ColonninaSulPercorso(
      id: 'km$km', nome: 'Area al km $km', distanzaM: km * 1000.0, potenzaKw: 150, disponibilita: d);
  final colonnine = [for (var km = 20; km < 450; km += 20) colonnina(km)];
  final piano = pianificatore.pianifica(percorso: lungo, batteriaPartenza: 90, colonnine: colonnine)!;

  test('la sosta del piano c\'è, segnata, e le altre stanno in ordine di strada', () {
    final prima = piano.soste.first;
    final scelte = alternativeAllaSosta(piano: piano, sosta: prima, colonnine: colonnine);
    expect(scelte.length, inInclusiveRange(2, 6));
    expect(scelte.where((a) => a.programmata).map((a) => a.colonnina.id), [prima.colonnina.id]);
    final km = scelte.map((a) => a.colonnina.distanzaM).toList();
    expect(km, orderedEquals([...km]..sort()));
    // Quella del piano dice la batteria del piano.
    expect(scelte.firstWhere((a) => a.programmata).batteriaArrivo, prima.batteriaArrivo);
  });

  test('prima della sosta si arriva con più batteria, dopo con meno, mai sotto la soglia', () {
    final prima = piano.soste.first;
    final scelte = alternativeAllaSosta(piano: piano, sosta: prima, colonnine: colonnine, quante: 40);
    for (final a in scelte) {
      expect(a.batteriaArrivo, greaterThanOrEqualTo(10));
      if (a.colonnina.distanzaM < prima.colonnina.distanzaM) {
        expect(a.batteriaArrivo, greaterThan(prima.batteriaArrivo));
      } else if (a.colonnina.distanzaM > prima.colonnina.distanzaM) {
        expect(a.batteriaArrivo, lessThan(prima.batteriaArrivo));
      }
    }
    // Una colonnina a cui non si arriva non è fra le scelte: l'ultima, a
    // 440 km, con 60 kWh e una sosta saltata.
    expect(scelte.map((a) => a.colonnina.id), isNot(contains('km440')));
  });

  test('la batteria detta è quella vera: scelta quella, il ricalcolo ci arriva uguale', () {
    final prima = piano.soste.first;
    final scelte = alternativeAllaSosta(piano: piano, sosta: prima, colonnine: colonnine, quante: 40);
    final altra = scelte.firstWhere((a) => !a.programmata);
    final rifatto = pianificatore.pianifica(
      percorso: lungo,
      batteriaPartenza: 90,
      colonnine: [
        for (final c in colonnine)
          ColonninaSulPercorso(
            id: c.id,
            nome: c.nome,
            distanzaM: c.distanzaM,
            potenzaKw: c.potenzaKw,
            obbligata: c.id == altra.colonnina.id,
          ),
      ],
    )!;
    final sosta = rifatto.soste.firstWhere((s) => s.colonnina.id == altra.colonnina.id);
    // Il piano lavora a punti interi arrotondati per difetto.
    expect(sosta.batteriaArrivo, closeTo(altra.batteriaArrivo, 1.01));
  });

  test('le guaste non si propongono, e fra più soste non si esce dal proprio tratto', () {
    final prima = piano.soste.first;
    final vicina = colonnine.firstWhere((c) => c.distanzaM < prima.colonnina.distanzaM, orElse: () => colonnine.first);
    final conGuasta = [
      for (final c in colonnine)
        if (c.id == vicina.id) colonnina(c.distanzaM ~/ 1000, d: const Disponibilita(guaste: 2, totali: 2)) else c,
    ];
    final scelte = alternativeAllaSosta(piano: piano, sosta: prima, colonnine: conGuasta, quante: 40);
    expect(scelte.map((a) => a.colonnina.id), isNot(contains(vicina.id)));
    if (piano.soste.length > 1) {
      final seconda = piano.soste[1];
      final sue = alternativeAllaSosta(piano: piano, sosta: seconda, colonnine: colonnine, quante: 40);
      for (final a in sue) {
        expect(a.colonnina.distanzaM, greaterThan(prima.colonnina.distanzaM));
      }
    }
  });

  test('una sosta che non è del piano non ha scelte', () {
    final estranea = Sosta(
      colonnina: colonnina(7),
      batteriaArrivo: 50,
      batteriaPartenza: 80,
      ricarica: const Duration(minutes: 10),
    );
    expect(alternativeAllaSosta(piano: piano, sosta: estranea, colonnine: colonnine), isEmpty);
  });
}
