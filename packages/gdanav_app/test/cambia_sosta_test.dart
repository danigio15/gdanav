import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/auto/ponte_auto.dart';
import 'package:gdanav_app/stato/gestore_viaggio.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'aiuti.dart';

/* «Nel calcolo percorso mi deve far scegliere a me l'autogrill per la sosta»
 * e «a nessuna parte mi dice fra quanti km c'è la sosta programmata». Il
 * piano sceglie da sé dove ricaricare: sulla scheda del viaggio (e sulle
 * strade dell'auto) «Cambia sosta» elenca le colonnine lì attorno a cui si
 * arriva, e quella toccata diventa la sosta. In guida i km alla sosta
 * vengono prima del nome, che un nome lungo non li tagli via. */
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canale = MethodChannel('gdanav/schermo_auto');
  const nord = Luogo(nome: 'Nord', posizione: Punto(46.5, 12));

  Future<void> aspetta(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  List<Sosta> soste(Ambiente a) => (a.viaggio.stato as ViaggioPronto).viaggio.piano!.soste;

  testWidgets('«Cambia sosta» sulla scheda: le colonnine attorno, e quella toccata diventa la sosta', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester);
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(80);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(nord));
    await tester.pumpAndSettle();

    final prima = soste(a).first;
    final scelte = a.viaggio.alternative(prima);
    // Quella del piano c'è, segnata, e ce n'è almeno un'altra a cui si arriva.
    expect(scelte.where((x) => x.programmata).single.colonnina.id, prima.colonnina.id);
    final altra = scelte.firstWhere((x) => !x.programmata);
    expect(altra.batteriaArrivo, greaterThanOrEqualTo(10));

    await scorriScheda(tester);
    await tester.ensureVisible(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dove ti fermi?'), findsOneWidget);
    // Ogni colonnina dice dov'è e con quanta batteria ci si arriva.
    for (final x in scelte) {
      expect(find.byKey(Key('scelta-sosta-${x.colonnina.id}')), findsOneWidget);
    }
    expect(find.text('${altra.batteriaArrivo.round()}%'), findsWidgets);

    await tester.tap(find.byKey(Key('scelta-sosta-${altra.colonnina.id}')));
    await aspetta(tester);
    final nuove = soste(a);
    final scelta = nuove.firstWhere((s) => s.colonnina.id == altra.colonnina.id);
    expect(scelta.colonnina.obbligata, isTrue);
    expect(scelta.batteriaArrivo, closeTo(altra.batteriaArrivo, 1.01));
    // Quella di prima non è più una sosta voluta.
    expect(a.viaggio.obbligate, {altra.colonnina.id});
  });

  testWidgets('toccare quella già in programma non cambia niente', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester);
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(80);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(nord));
    await tester.pumpAndSettle();
    final prima = soste(a).map((s) => s.colonnina.id).toList();

    await scorriScheda(tester);
    await tester.ensureVisible(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('scelta-sosta-${prima.first}')));
    await aspetta(tester);
    expect(soste(a).map((s) => s.colonnina.id), prima);
    expect(a.viaggio.obbligate, isEmpty);
  });

  testWidgets('senza soste niente «Cambia sosta»', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester, km: 150);
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(90);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Vicino', posizione: Punto(43.3, 12))));
    await tester.pumpAndSettle();
    expect(soste(a), isEmpty);
    await scorriScheda(tester);
    expect(find.text('Cambia sosta'), findsNothing);
  });

  testWidgets('in guida i km alla sosta vengono prima del nome', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester);
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(80);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(nord));
    await tester.pumpAndSettle();
    final prima = soste(a).first;
    await tester.tap(find.text('Avvia'));
    await tester.pumpAndSettle();
    expect(a.guida.attiva, isTrue);
    final (sosta, metri) = a.guida.prossimaSosta!;
    expect(sosta.colonnina.id, prima.colonnina.id);
    final riga = tester.widget<Text>(find.byKey(const Key('sosta-tra')));
    expect(riga.data, startsWith('Sosta tra '));
    expect(riga.data, contains('${(metri / 1000).round()} km'));
    // I km non si tagliano: sono una scritta loro, a una riga, fuori dal nome.
    expect(riga.maxLines, isNull);
    expect(riga.overflow, isNull);
    expect(find.text(prima.colonnina.nome), findsWidgets);
    await tester.runAsync(a.guida.ferma);
  });

  testWidgets("sull'auto: le strade portano le soste fra cui scegliere, e la scelta ricalcola", (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final chiamate = <MethodCall>[];
    final messaggero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messaggero.setMockMethodCallHandler(canale, (c) async {
      chiamate.add(c);
      return null;
    });
    addTearDown(() => messaggero.setMockMethodCallHandler(canale, null));
    final a = await ambiente(tester);
    a.auto.manuale.imposta(80);
    final ponte = PonteAuto(viaggio: a.viaggio, guida: a.guida, posizione: a.posizione, canale: canale)..avvia();
    addTearDown(ponte.ferma);
    await tester.pump();

    Future<Object?> dallAuto(String metodo, Object? argomenti) async {
      Object? risposta;
      await tester.runAsync(
        () => messaggero.handlePlatformMessage(
          'gdanav/schermo_auto',
          const StandardMethodCodec().encodeMethodCall(MethodCall(metodo, argomenti)),
          (dati) => risposta = dati == null ? null : const StandardMethodCodec().decodeEnvelope(dati),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
      return risposta;
    }

    await tester.runAsync(() => a.viaggio.vaiA(nord));
    await tester.pump();
    Map<Object?, Object?> strade() =>
        chiamate.lastWhere((c) => c.method == 'strade' && (c.arguments as Map).isNotEmpty).arguments as Map;
    final id = strade()['id'];
    final prima = soste(a).first;
    final daScegliere = (strade()['soste'] as List).cast<Map<Object?, Object?>>();
    expect(daScegliere.first['id'], prima.colonnina.id);
    expect(daScegliere.first['numero'], 1);
    expect(daScegliere.first['nome'], prima.colonnina.nome);
    final scelte = (daScegliere.first['scelte'] as List).cast<Map<Object?, Object?>>();
    expect(scelte.where((x) => x['programmata'] == true).single['id'], prima.colonnina.id);
    final altra = scelte.firstWhere((x) => x['programmata'] != true);
    expect(altra['riga'], startsWith('Al km '));
    expect(altra['arrivo'], isA<int>());

    // Un numero vecchio, una colonnina che non è fra le scelte, la stessa:
    // niente.
    expect(await dallAuto('cambia_sosta', {'id': 'strade-0', 'da': prima.colonnina.id, 'a': altra['id']}), isFalse);
    expect(await dallAuto('cambia_sosta', {'id': id, 'da': prima.colonnina.id, 'a': 'non-esiste'}), isFalse);
    expect(await dallAuto('cambia_sosta', {'id': id, 'da': prima.colonnina.id, 'a': prima.colonnina.id}), isFalse);
    expect(soste(a).first.colonnina.id, prima.colonnina.id);

    expect(await dallAuto('cambia_sosta', {'id': id, 'da': prima.colonnina.id, 'a': altra['id']}), isTrue);
    await aspetta(tester);
    final scelta = soste(a).firstWhere((s) => s.colonnina.id == altra['id']);
    expect(scelta.colonnina.obbligata, isTrue);
    // Le strade tornano col piano nuovo, con un altro numero: l'auto le riapre.
    expect(strade()['id'], isNot(id));
    final nuove = (strade()['soste'] as List).cast<Map<Object?, Object?>>();
    expect(
      nuove
          .expand((s) => (s['scelte'] as List).cast<Map<Object?, Object?>>())
          .where((x) => x['programmata'] == true)
          .map((x) => x['id']),
      contains(altra['id']),
    );
  });
}
