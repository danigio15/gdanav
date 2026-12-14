import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/schermate/fonte_dati_auto.dart';
import 'package:gdanav_app/schermate/fonte_gdahome.dart';
import 'package:gdanav_app/sorgenti/sorgente_gdahome.dart';
import 'package:gdanav_app/stato/archivio.dart';
import 'package:gdanav_app/stato/gestore_auto.dart';
import 'package:gdanav_app/tema.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/// La fonte GdAHome: l'auto della plancia di GdAHome arriva da sola, coi suoi
/// dati, senza abbinamento.
void main() {
  setUp(preparaPiattaforma);

  test('la lettura di GdAHome diventa lo stato dell\'auto, e l\'auto della plancia la tua auto', () async {
    final g = SorgenteGdahome()
      ..descrivi(const AutoDiGdahome(nome: 'La Zoe', marca: 'Renault', modello: 'Zoe R135', kwh: 52))
      // Arrivata prima che GdANav si accendesse: non si perde.
      ..manda(StatoAuto(sorgente: TipoSorgente.homeAssistant, letto: DateTime.now(), batteria: 72, autonomiaKm: 250));
    final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
    await auto.avvia();
    await pumpEventQueue();
    expect(auto.veicolo.id, 'renault-zoe-r135');
    expect(auto.stato?.sorgente, TipoSorgente.gdahome);
    expect(auto.stato?.batteria, 72);
    expect(auto.disponibili, contains(TipoSorgente.gdahome));

    // In tempo reale: la lettura dopo sostituisce quella prima.
    g.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 71));
    await pumpEventQueue();
    expect(auto.stato?.batteria, 71);
    auto.dispose();
  });

  test('una scelta a mano resta finché l\'auto della plancia è la stessa', () async {
    final g = SorgenteGdahome()..descrivi(const AutoDiGdahome(marca: 'Renault', modello: 'Zoe R135'));
    final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
    await auto.avvia();
    await pumpEventQueue();
    expect(auto.veicolo.id, 'renault-zoe-r135');

    // Scelta a mano: la stessa auto della plancia non la cambia più.
    await auto.scegliVeicolo(veicoloPerId('renault-zoe-r110')!);
    g.descrivi(const AutoDiGdahome(nome: 'Rinominata', marca: 'Renault', modello: 'Zoe R135'));
    await pumpEventQueue();
    expect(auto.veicolo.id, 'renault-zoe-r110');
    auto.dispose();

    // Anche riaprendo l'app.
    final dopo = GestoreAuto(archivio: Archivio(), gdahome: g);
    await dopo.avvia();
    await pumpEventQueue();
    expect(dopo.veicolo.id, 'renault-zoe-r110');

    // Cambiata l'auto nella plancia, cambia subito anche qui.
    g.descrivi(const AutoDiGdahome(marca: 'Tesla', modello: 'Model 3 Long Range'));
    await pumpEventQueue();
    expect(dopo.veicolo.id, 'tesla-model-3-lr');
    dopo.dispose();
  });

  /* «Se seleziono una plancia dove non c'è l'auto, nel navigatore restano i
   * dati dell'auto»: il modello, la batteria, l'autonomia e «Ultimo dato da
   * GdAHome · 2 h fa». GdAHome toglieva la sua ultima lettura, ma nessuno lo
   * veniva a sapere: l'arbitro la teneva per quanto era vecchia, e l'auto
   * messa dalla plancia restava l'auto scelta. */
  group('la plancia senza auto', () {
    // Due auto del catalogo, prese per come la plancia le scriverebbe (marca,
    // modello, capacità) e non per nome: quella della plancia e quella scelta
    // a mano.
    bool siRitrova(ProfiloVeicolo v) => veicoloPerNome(v.marca, v.modello, kwh: v.capacitaUtileKwh)?.id == v.id;
    final dellaPlancia = catalogoVeicoli.firstWhere(siRitrova);
    final aMano = catalogoVeicoli.lastWhere((v) => siRitrova(v) && v.marca != dellaPlancia.marca);
    AutoDiGdahome scritta(ProfiloVeicolo v) =>
        AutoDiGdahome(marca: v.marca, modello: v.modello, kwh: v.capacitaUtileKwh);
    String chiave(ProfiloVeicolo v) => '${v.marca}|${v.modello}|${v.capacitaUtileKwh}';
    StatoAuto lettura(double batteria, {Duration fa = Duration.zero}) => StatoAuto(
      sorgente: TipoSorgente.gdahome,
      letto: DateTime.now().subtract(fa),
      batteria: batteria,
      autonomiaKm: 250,
    );

    test('la fonte dimentica l\'auto, la lettura e i dati del consumo, e lo dice', () {
      final g = SorgenteGdahome()
        ..descrivi(scritta(dellaPlancia))
        ..datiDelConsumo = {'energia_kwh': 30.0}
        ..manda(lettura(72));
      expect(g.ultima?.energiaKwh, 30);
      var avvisi = 0;
      g.addListener(() => avvisi++);

      g.dimentica();
      expect(g.auto, isNull);
      expect(g.ultima, isNull);
      expect(g.autoDetta, isTrue);
      expect(avvisi, 1);
      // Già dimenticata: niente da dire di nuovo, nemmeno a `descrivi(null)`.
      g
        ..dimentica()
        ..descrivi(null);
      expect(avvisi, 1);

      // Un'auto che arriva dopo non eredita l'energia di quella di prima.
      g
        ..descrivi(scritta(aMano))
        ..manda(lettura(50));
      expect(g.ultima?.batteria, 50);
      expect(g.ultima?.energiaKwh, isNull);
    });

    test('via la lettura, anche vecchia, e l\'auto che aveva messo GdAHome', () async {
      final g = SorgenteGdahome()
        ..collegamento(true)
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(72, fa: const Duration(hours: 2)));
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      await pumpEventQueue();
      expect(auto.veicolo.id, dellaPlancia.id);
      expect(auto.veicoloScelto, isTrue);
      expect(auto.stato?.batteria, 72);

      // Si sceglie una plancia senza auto.
      g.dimentica();
      await pumpEventQueue();
      expect(auto.stato, isNull);
      expect(auto.autonomiaKm(), isNull);
      expect(auto.veicolo.id, ProfiloVeicolo.esempio.id);
      expect(auto.veicoloScelto, isFalse);
      expect(auto.elettricaConfigurata, isFalse);
      expect(auto.percheSenzaDati, contains('non c\'è un\'auto elettrica'));
      auto.dispose();

      // Anche riaprendo l'app, prima che GdAHome dica qualcosa.
      final poi = SorgenteGdahome();
      final dopo = GestoreAuto(archivio: Archivio(), gdahome: poi);
      await dopo.avvia();
      await pumpEventQueue();
      expect(dopo.veicolo.id, ProfiloVeicolo.esempio.id);
      expect(dopo.veicoloScelto, isFalse);
      expect(dopo.stato, isNull);

      // Si torna alla plancia con l'auto: torna lei, coi suoi dati.
      poi
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(70));
      await pumpEventQueue();
      expect(dopo.veicolo.id, dellaPlancia.id);
      expect(dopo.veicoloScelto, isTrue);
      expect(dopo.stato?.batteria, 70);
      dopo.dispose();
    });

    test('anche da una GdAHome di prima, che toglie la lettura e dice solo «nessuna auto»', () async {
      final g = SorgenteGdahome()
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(72));
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      await pumpEventQueue();
      expect(auto.stato?.batteria, 72);

      g
        ..ultima = null
        ..descrivi(null);
      await pumpEventQueue();
      expect(auto.stato, isNull);
      expect(auto.veicolo.id, ProfiloVeicolo.esempio.id);
      expect(auto.veicoloScelto, isFalse);
      auto.dispose();
    });

    test('resta la batteria scritta a mano', () async {
      final g = SorgenteGdahome()
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(72));
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      auto.manuale.imposta(55);
      await pumpEventQueue();
      expect(auto.stato?.sorgente, TipoSorgente.gdahome);

      g.dimentica();
      await pumpEventQueue();
      expect(auto.stato?.sorgente, TipoSorgente.manuale);
      expect(auto.stato?.batteria, 55);
      auto.dispose();
    });

    test('un\'auto scelta a mano non si toglie', () async {
      final g = SorgenteGdahome()
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(72));
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      await pumpEventQueue();
      expect(auto.veicolo.id, dellaPlancia.id);
      await auto.scegliVeicolo(aMano);

      g.dimentica();
      await pumpEventQueue();
      expect(auto.stato, isNull);
      expect(auto.veicolo.id, aMano.id);
      expect(auto.veicoloScelto, isTrue);

      // E se l'auto della plancia torna, è la stessa di prima: la scelta a
      // mano resta, come quando non se n'era mai andata.
      g
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(71));
      await pumpEventQueue();
      expect(auto.veicolo.id, aMano.id);
      expect(auto.stato?.batteria, 71);
      auto.dispose();

      // Anche riaprendo l'app su una plancia senza auto.
      final poi = SorgenteGdahome();
      final dopo = GestoreAuto(archivio: Archivio(), gdahome: poi);
      await dopo.avvia();
      poi.descrivi(null);
      await pumpEventQueue();
      expect(dopo.veicolo.id, aMano.id);
      expect(dopo.veicoloScelto, isTrue);
      dopo.dispose();
    });

    test('l\'auto scelta a mano che GdAHome aveva sostituito torna', () async {
      final g = SorgenteGdahome();
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      await auto.scegliVeicolo(aMano);

      // Nella plancia arriva un'auto: da adesso è lei.
      g
        ..descrivi(scritta(dellaPlancia))
        ..manda(lettura(72));
      await pumpEventQueue();
      expect(auto.veicolo.id, dellaPlancia.id);

      // E quando sparisce torna quella di prima, non il profilo d'esempio.
      g.dimentica();
      await pumpEventQueue();
      expect(auto.stato, isNull);
      expect(auto.veicolo.id, aMano.id);
      expect(auto.veicoloScelto, isTrue);
      auto.dispose();

      final dopo = GestoreAuto(archivio: Archivio(), gdahome: SorgenteGdahome());
      await dopo.avvia();
      await pumpEventQueue();
      expect(dopo.veicolo.id, aMano.id);
      expect(dopo.veicoloScelto, isTrue);
      dopo.dispose();
    });

    test('all\'avvio l\'auto salvata resta finché GdAHome non dice che non c\'è più', () async {
      // Un'installazione di prima: l'auto messa dalla plancia è salvata, ma
      // senza scritto chi l'ha messa.
      preparaPiattaforma(portachiavi: {'veicolo': dellaPlancia.id, 'auto_gdahome': chiave(dellaPlancia)});
      final g = SorgenteGdahome();
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      // La casa non ha ancora risposto, anche se il filo c'è: non si sa
      // niente, e non si tocca niente.
      g.collegamento(true);
      await pumpEventQueue();
      expect(auto.veicolo.id, dellaPlancia.id);
      expect(auto.veicoloScelto, isTrue);

      // La plancia di adesso non ha un'auto.
      g.descrivi(null);
      await pumpEventQueue();
      expect(auto.veicolo.id, ProfiloVeicolo.esempio.id);
      expect(auto.veicoloScelto, isFalse);
      expect(await Archivio().veicoloScelto(), isFalse);
      expect(await Archivio().autoGdahome(), isNull);
      auto.dispose();
    });

    test('in un\'installazione di prima un\'auto diversa da quella della plancia è scelta a mano', () async {
      preparaPiattaforma(portachiavi: {'veicolo': aMano.id, 'auto_gdahome': chiave(dellaPlancia)});
      final g = SorgenteGdahome();
      final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
      await auto.avvia();
      g.descrivi(null);
      await pumpEventQueue();
      expect(auto.veicolo.id, aMano.id);
      expect(auto.veicoloScelto, isTrue);
      auto.dispose();
    });
  });

  testWidgets('nell\'app GdANav da sola la voce dice come si accende', (tester) async {
    final auto = GestoreAuto(archivio: Archivio());
    expect(riassuntoGdahome(auto), 'Automatica dentro l\'app GdAHome');
    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(body: FonteGdahome(gestore: auto)),
      ),
    );
    expect(find.textContaining('nessun codice, nessun QR'), findsOneWidget);
  });

  testWidgets('dentro GdAHome si vede l\'auto e cosa arriva', (tester) async {
    final g = SorgenteGdahome()
      ..descrivi(const AutoDiGdahome(nome: 'La Zoe', marca: 'Renault', modello: 'Zoe R135', kwh: 52))
      ..collegamento(true)
      ..manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 64));
    final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
    expect(riassuntoGdahome(auto), 'Collegata · La Zoe');
    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(body: FonteGdahome(gestore: auto)),
      ),
    );
    expect(find.text('La Zoe'), findsOneWidget);
    expect(find.text('Renault Zoe R135 · 52 kWh'), findsOneWidget);
    expect(find.text('Casa collegata'), findsOneWidget);
    expect(find.text('64%'), findsOneWidget);
  });

  test('senza dati la scheda dice perché', () async {
    // Dentro GdAHome: casa scollegata, niente auto, auto senza batteria.
    final g = SorgenteGdahome();
    final auto = GestoreAuto(archivio: Archivio(), gdahome: g);
    await auto.avvia();
    expect(auto.percheSenzaDati, 'GdAHome non è collegata alla casa');
    g.collegamento(true);
    expect(auto.percheSenzaDati, contains('non c\'è un\'auto elettrica'));
    g.descrivi(const AutoDiGdahome(marca: 'Leapmotor', modello: 'B10'));
    expect(auto.percheSenzaDati, contains('manca il sensore della batteria'));
    g.manda(StatoAuto(sorgente: TipoSorgente.gdahome, letto: DateTime.now(), batteria: 64));
    expect(auto.percheSenzaDati, isNull);
    await pumpEventQueue();
    auto.dispose();

    // L'app da sola, abbinata a Home Assistant ma senza Premium.
    final sola = GestoreAuto(archivio: Archivio())
      ..abbinamento = Abbinamento.nuovo(relay: Uri.parse('https://esempio.it'))
      ..homeAssistantConsentito = false;
    expect(sola.percheSenzaDati, contains('Premium'));
  });

  test('Home Assistant: la scheda dice dove si ferma il filo', () {
    final r = ClienteRelay(Abbinamento.nuovo(relay: Uri.parse('https://esempio.it')));
    final h = SorgenteHomeAssistant(r);
    expect(GestoreAuto.percheHomeAssistant(h), contains('Non raggiungo il relay'));
    r.collegato = true;
    r.casa = false;
    expect(GestoreAuto.percheHomeAssistant(h), contains('integrazione GdANav'));
    r.casa = true;
    r.scartate = 3;
    expect(GestoreAuto.percheHomeAssistant(h), contains('non si aprono'));
    r.aperte = 1;
    h.senzaBatteria = true;
    expect(GestoreAuto.percheHomeAssistant(h), contains('non dice la batteria'));
    h.senzaBatteria = false;
    expect(GestoreAuto.percheHomeAssistant(h), contains('non ha ancora mandato'));
  });

  /* «Elimina dalle impostazioni di GdANav, se presente in GdAHome, la
   * possibilità di integrare con Home Assistant con QR code.» Dentro GdAHome
   * la casa c'è già: Home Assistant a parte non si offre, ne' nel menu ne'
   * fra le fonti. In GdANav da sola resta. */
  testWidgets('dentro GdAHome niente abbinamento a Home Assistant col QR', (tester) async {
    final daSola = GestoreAuto(archivio: Archivio())..premium = true;
    final dentro = GestoreAuto(archivio: Archivio(), gdahome: SorgenteGdahome())..premium = true;
    expect(conHomeAssistant(daSola), isTrue);
    expect(conHomeAssistant(dentro), isFalse);
    for (final (gestore, vista) in [(daSola, true), (dentro, false)]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: temaGdanav(Brightness.light),
          home: Scaffold(body: FonteDatiAuto(gestore: gestore)),
        ),
      );
      expect(find.byKey(const Key('fonte-homeAssistant')), vista ? findsOneWidget : findsNothing);
      expect(find.byKey(const Key('fonte-gdahome')), vista ? findsNothing : findsOneWidget);
    }
  });
}
