import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/stato/archivio.dart';
import 'package:gdanav_app/stato/gestore_luoghi.dart';
import 'package:gdanav_core/gdanav_core.dart';

/* Posti inventati: nessuno di questi esiste. */
const _mulino = Luogo(nome: 'Mulino Vecchio', descrizione: 'Via delle Prove 1', posizione: Punto(42.10, 12.10));
const _officina = Luogo(nome: 'Officina Finta', descrizione: 'Largo dei Collaudi 2', posizione: Punto(42.20, 12.20));
const _faro = Luogo(nome: 'Faro di Carta', descrizione: 'Molo Inventato', posizione: Punto(42.30, 12.30));
const _rifugio = Luogo(nome: 'Rifugio Esempio', descrizione: 'Sentiero 9', posizione: Punto(42.40, 12.40));

String _comuni() => jsonEncode({
  'preferiti': [
    const Preferito(TipoPreferito.casa, _mulino).toJson(),
    const Preferito(TipoPreferito.lavoro, _officina).toJson(),
  ],
  'recenti': [luogoJson(_faro)],
});

Future<GestoreLuoghi> _acceso() async {
  final g = GestoreLuoghi(Archivio());
  await g.carica();
  return g;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const portachiavi = FlutterSecureStorage();

  group('i luoghi e le ultime ricerche sono di uno spazio', () {
    test('gdanav da sola: uno spazio solo, quello di sempre', () async {
      FlutterSecureStorage.setMockInitialValues({'luoghi': _comuni()});
      final g = await _acceso();
      expect(g.spazio, '');
      expect(g.casa?.luogo.nome, 'Mulino Vecchio');
      await g.usato(_rifugio);
      final scritto = jsonDecode((await portachiavi.read(key: 'luoghi'))!) as Map;
      expect([for (final r in scritto['recenti'] as List) (r as Map)['nome']], ['Rifugio Esempio', 'Faro di Carta']);
      expect(await portachiavi.read(key: 'luoghi_spazio'), isNull);
      expect(await portachiavi.read(key: 'luoghi_ereditati'), isNull);
    });

    test('il primo spazio si prende i luoghi di prima, gli altri partono vuoti', () async {
      FlutterSecureStorage.setMockInitialValues({'luoghi': _comuni()});
      final g = await _acceso();
      var avvisi = 0;
      g.addListener(() => avvisi++);

      await g.cambiaSpazio('casa_a|');
      expect(g.spazio, 'casa_a|');
      expect(g.casa?.luogo.nome, 'Mulino Vecchio');
      expect(g.lavoro?.luogo.nome, 'Officina Finta');
      expect(g.recenti.single.nome, 'Faro di Carta');
      expect(avvisi, 1);
      // I comuni non restano in giro: da qui sono di chi li ha presi.
      expect(await portachiavi.read(key: 'luoghi'), isNull);
      expect(await portachiavi.read(key: 'luoghi_ereditati'), 'casa_a|');

      await g.cambiaSpazio('casa_a|ospiti');
      expect(g.spazio, 'casa_a|ospiti');
      expect(g.preferiti, isEmpty);
      expect(g.recenti, isEmpty);
      expect(avvisi, 2);

      await g.cambiaSpazio('casa_a|');
      expect(g.casa?.luogo.nome, 'Mulino Vecchio');
      expect(g.recenti.single.nome, 'Faro di Carta');
    });

    test('quello che si salva in uno spazio non si vede nell\'altro', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final g = await _acceso();
      await g.cambiaSpazio('casa_a|');
      await g.salva(const Preferito(TipoPreferito.casa, _mulino));
      await g.usato(_faro);

      await g.cambiaSpazio('casa_a|ospiti');
      expect(g.casa, isNull);
      expect(g.recenti, isEmpty);
      await g.salva(const Preferito(TipoPreferito.casa, _rifugio));
      await g.usato(_officina);

      await g.cambiaSpazio('casa_b|');
      expect(g.preferiti, isEmpty);
      expect(g.recenti, isEmpty);

      await g.cambiaSpazio('casa_a|');
      expect(g.casa?.luogo.nome, 'Mulino Vecchio');
      expect(g.recenti.single.nome, 'Faro di Carta');
      await g.cambiaSpazio('casa_a|ospiti');
      expect(g.casa?.luogo.nome, 'Rifugio Esempio');
      expect(g.recenti.single.nome, 'Officina Finta');
    });

    test('all\'avvio si riparte dallo spazio dell\'ultima volta', () async {
      FlutterSecureStorage.setMockInitialValues({'luoghi': _comuni()});
      final prima = await _acceso();
      await prima.cambiaSpazio('casa_a|');
      await prima.cambiaSpazio('casa_a|ospiti');
      await prima.usato(_rifugio);

      final dopo = await _acceso();
      expect(dopo.spazio, 'casa_a|ospiti');
      expect(dopo.preferiti, isEmpty);
      expect(dopo.recenti.single.nome, 'Rifugio Esempio');
      // Ridire lo stesso spazio non rilegge e non avvisa nessuno.
      var avvisi = 0;
      dopo.addListener(() => avvisi++);
      await dopo.cambiaSpazio('casa_a|ospiti');
      expect(avvisi, 0);
    });

    test('i luoghi di prima si ereditano una volta sola', () async {
      FlutterSecureStorage.setMockInitialValues({'luoghi': _comuni()});
      final g = await _acceso();
      await g.cambiaSpazio('casa_a|');
      // Qualcosa torna sotto la chiave comune (un gdanav di prima, un
      // ripristino): al secondo spazio non arriva comunque.
      await portachiavi.write(key: 'luoghi', value: _comuni());
      await g.cambiaSpazio('casa_b|');
      expect(g.preferiti, isEmpty);
      expect(g.recenti, isEmpty);
      expect(await portachiavi.read(key: 'luoghi_ereditati'), 'casa_a|');
    });

    test('una scrittura partita prima del cambio resta nello spazio di prima', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final g = await _acceso();
      await g.cambiaSpazio('casa_a|');
      // Senza aspettare: salva e cambia nello stesso giro.
      final scritta = g.usato(_faro);
      final cambio = g.cambiaSpazio('casa_a|ospiti');
      final tardi = g.usato(_mulino);
      await Future.wait([scritta, cambio, tardi]);

      expect(g.spazio, 'casa_a|ospiti');
      expect(g.recenti, isEmpty);
      final diA = jsonDecode((await portachiavi.read(key: 'luoghi@casa_a|'))!) as Map;
      expect([for (final r in diA['recenti'] as List) (r as Map)['nome']], ['Mulino Vecchio', 'Faro di Carta']);
      expect(await portachiavi.read(key: 'luoghi@casa_a|ospiti'), isNull);
    });
  });
}
