import 'package:gdanav_core/gdanav_core.dart';
import 'package:test/test.dart';

/// Il Tutor sul percorso: quando arriva, la media dentro, la fine.
void main() {
  // Una strada dritta verso nord, 20 km: un punto ogni chilometro circa.
  final punti = [for (var i = 0; i <= 20; i++) Punto(42 + i * 0.009, 12)];
  final linea = Linea(punti);
  // Il Tutor fra il km 5 e il km 10 (circa), sulla nostra carreggiata.
  final tutor = TrattoTutor(id: 't', inizio: punti[5], fine: punti[10], limiteKmh: 130);
  // Lo stesso tratto per chi va al contrario.
  final contrario = TrattoTutor(id: 'c', inizio: punti[12], fine: punti[8], limiteKmh: 130);
  final inizioM = linea.cumulate[5], fineM = linea.cumulate[10];

  test('si avvicina, si entra, la media dopo qualche secondo, la fine', () {
    final s = SeguiTutor();
    var ora = DateTime(2026, 10, 14, 10);
    expect(s.aggiorna(linea, inizioM - 3000, ora, [tutor, contrario]), isNull);
    final davanti = s.aggiorna(linea, inizioM - 800, ora, [tutor, contrario]);
    expect(davanti, isA<TutorDavanti>());
    expect((davanti! as TutorDavanti).metri, closeTo(800, 1));

    // Dentro, a 144 km/h (40 m/s): un passo al secondo.
    var m = inizioM + 10;
    var stato = s.aggiorna(linea, m, ora, [tutor]);
    expect(stato, isA<DentroTutor>());
    expect((stato! as DentroTutor).mediaKmh, isNull, reason: 'troppo presto');
    for (var i = 0; i < 30; i++) {
      ora = ora.add(const Duration(seconds: 1));
      m += 40;
      stato = s.aggiorna(linea, m, ora, [tutor]);
    }
    final dentro = stato! as DentroTutor;
    expect(dentro.mediaKmh, closeTo(144, 0.5));
    expect(dentro.sopra(), isTrue);
    expect(dentro.restantiM, closeTo(fineM - m, 1));

    // Fuori: com'è andata, una volta.
    ora = ora.add(const Duration(seconds: 100));
    final fine = s.aggiorna(linea, fineM + 50, ora, [tutor]);
    expect(fine, isA<FineTutor>());
    expect((fine! as FineTutor).mediaKmh, lessThan(144), reason: 'l\'ultimo pezzo, più lento, abbassa la media');
    expect(s.aggiorna(linea, fineM + 100, ora, [tutor]), isNull);
  });

  test('un ricalcolo nel mezzo non perde la strada fatta', () {
    final s = SeguiTutor();
    var ora = DateTime(2026, 10, 14, 10);
    s.aggiorna(linea, inizioM + 5, ora, [tutor]);
    for (var i = 0; i < 20; i++) {
      ora = ora.add(const Duration(seconds: 1));
      s.aggiorna(linea, inizioM + 5 + 30 * (i + 1), ora, [tutor]);
    }
    // Lo stesso percorso, ricalcolato da qui: i metri ripartono da zero.
    final nuova = Linea(punti.sublist(5));
    for (var i = 0; i < 10; i++) {
      ora = ora.add(const Duration(seconds: 1));
      final stato = s.aggiorna(nuova, 5 + 600 + 30 * (i + 1), ora, [tutor]);
      expect(stato, isA<DentroTutor>());
      if (i == 9) expect((stato! as DentroTutor).mediaKmh, closeTo(30 * 3.6 * 29 / 30, 4));
    }
  });

  test('un Tutor accanto alla strada, o dell\'altra carreggiata, non conta', () {
    final s = SeguiTutor();
    final lontano = TrattoTutor(
      id: 'l',
      inizio: Punto(punti[5].lat, 12.01),
      fine: Punto(punti[10].lat, 12.01),
      limiteKmh: 110,
    );
    expect(s.aggiorna(linea, linea.cumulate[9], DateTime(2026), [lontano, contrario]), isNull);
  });

  /* Dal campo, in autostrada: «i Tutor li chiama autovelox fissi e non tiene
   * la media». I portali segnati da soli: il tratto lo fa il percorso. */
  group('i portali da soli', () {
    // Un portale a pochi metri dalla linea, a destra (est, andando a nord).
    Punto aDestra(Punto p, double metri) => Punto(p.lat, p.lon + metri / (111195 * 0.743));
    final ingresso = PortaleTutor(id: 'a', punto: aDestra(punti[5], 8), limiteKmh: 130);
    final uscita = PortaleTutor(id: 'b', punto: aDestra(punti[10], 3));
    final dopo = PortaleTutor(id: 'c', punto: punti[15]);

    test('due portali in fila sul percorso fanno un tratto; uno solo no', () {
      final t = trattiDaiPortali(linea, [uscita, ingresso]).single;
      expect((t.inizio, t.fine, t.limiteKmh), (ingresso.punto, uscita.punto, 130));
      expect(trattiDaiPortali(linea, [ingresso]), isEmpty);
      // In fila: il portale di mezzo chiude il primo e apre il secondo.
      final tre = trattiDaiPortali(linea, [ingresso, uscita, dopo]);
      expect(tre.map((t) => (t.inizio, t.fine)), [(ingresso.punto, uscita.punto), (uscita.punto, dopo.punto)]);
    });

    test("quello che si sa d'uscita non apre, quello d'ingresso non chiude", () {
      final fine = PortaleTutor(id: 'b', punto: punti[10], ruolo: RuoloPortale.fine);
      expect(trattiDaiPortali(linea, [ingresso, fine, dopo]).single.fine, fine.punto);
      final nuovo = PortaleTutor(id: 'c', punto: punti[15], ruolo: RuoloPortale.inizio);
      final d = PortaleTutor(id: 'd', punto: punti[19]);
      expect(trattiDaiPortali(linea, [ingresso, uscita, nuovo, d]).map((t) => t.inizio), [ingresso.punto, nuovo.punto]);
    });

    test("l'altra carreggiata, un'altra strada, l'altra direzione, troppo vicini: niente", () {
      // A sinistra, a 25 metri: la carreggiata di chi va al contrario.
      final sinistra = [
        PortaleTutor(id: 's1', punto: aDestra(punti[5], -25)),
        PortaleTutor(id: 's2', punto: aDestra(punti[10], -25)),
      ];
      expect(trattiDaiPortali(linea, sinistra), isEmpty);
      final lontani = [
        PortaleTutor(id: 'l1', punto: aDestra(punti[5], 200)),
        PortaleTutor(id: 'l2', punto: aDestra(punti[10], 200)),
      ];
      expect(trattiDaiPortali(linea, lontani), isEmpty);
      final versoSud = [
        PortaleTutor(id: 'v1', punto: punti[5], direzioneGradi: 180),
        PortaleTutor(id: 'v2', punto: punti[10], direzioneGradi: 180),
      ];
      expect(trattiDaiPortali(linea, versoSud), isEmpty);
      // Lo stesso portale segnato due volte: un portale solo, niente tratto.
      final doppio = [ingresso, PortaleTutor(id: 'a2', punto: aDestra(punti[5], -5))];
      expect(trattiDaiPortali(linea, doppio), isEmpty);
    });

    test('si segue come un Tutor: annuncio, media, fine', () {
      final s = SeguiTutor();
      var ora = DateTime(2026, 10, 14, 10);
      final portali = [ingresso, uscita];
      expect(s.aggiorna(linea, inizioM - 700, ora, const [], portali: portali), isA<TutorDavanti>());
      var m = inizioM + 20;
      StatoTutor? stato;
      for (var i = 0; i <= 30; i++) {
        stato = s.aggiorna(linea, m, ora, const [], portali: portali);
        ora = ora.add(const Duration(seconds: 1));
        m += 35;
      }
      final dentro = stato! as DentroTutor;
      expect(dentro.tratto.limiteKmh, 130);
      expect(dentro.mediaKmh, closeTo(126, 1));
      // I portali intorno si rileggono (uno in più più avanti): la media resta.
      final conAltri = [...portali, PortaleTutor(id: 'z', punto: punti[19])];
      final ancora = s.aggiorna(linea, m, ora, const [], portali: conAltri) as DentroTutor;
      expect(ancora.mediaKmh, closeTo(126, 2));
      final fine = s.aggiorna(linea, fineM + 30, ora.add(const Duration(seconds: 90)), const [], portali: conAltri);
      expect(fine, isA<FineTutor>());
      expect((fine! as FineTutor).mediaKmh, isNotNull);
    });
  });
}
