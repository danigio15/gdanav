import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/sorgenti/sorgente_gdahome.dart';
import 'package:gdanav_app/stato/archivio.dart';
import 'package:gdanav_app/stato/gestore_auto.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// Dal campo: «non è possibile che o si ferma oppure improvvisamente corre da
/// sola la freccia anche quando la macchina è ferma». Una velocità letta
/// minuti fa (Home Assistant, GdAHome) tornava fresca a ogni giro
/// dell'orologio, e la guida la usava per portare avanti la freccia.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(preparaPiattaforma);

  test('una velocità vecchia non torna fresca a ogni giro', () async {
    final g = SorgenteGdahome();
    final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
    await auto.avvia();
    await pumpEventQueue();

    final vecchia = DateTime.now().subtract(const Duration(minutes: 5));
    g.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: vecchia, batteria: 60, velocitaKmh: 30));
    await pumpEventQueue();
    expect(auto.velocitaAuto(), isNull, reason: 'letta cinque minuti fa');
    expect(auto.velocitaLettaAlle, vecchia);

    // Il giro dell'orologio (qualunque ricalcolo) non la rinfresca.
    for (var i = 0; i < 3; i++) {
      await auto.cambiaModalita(const Automatica());
      expect(auto.velocitaAuto(), isNull, reason: 'giro $i');
      expect(auto.velocitaLettaAlle, vecchia);
    }

    // Una lettura nuova sì: e a macchina ferma dice zero.
    final adesso = DateTime.now();
    g.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: adesso, batteria: 60, velocitaKmh: 0));
    await pumpEventQueue();
    expect(auto.velocitaAuto(), 0);
    expect(auto.velocitaLettaAlle, adesso);
    auto.dispose();
  });
}
