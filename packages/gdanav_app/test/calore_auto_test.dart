import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_app/schermate/diagnosi_auto.dart';
import 'package:gdanav_app/tema.dart';

/// «Il telefono si surriscalda.» Nella scheda «Android Auto» si legge quanto
/// scaldava il telefono e quanti fotogrammi faceva davvero la scena 3D
/// sull'auto nell'ultimo viaggio (`DiagnosiCalore.kt`, `RegistroCalore.kt`).
void main() {
  // Come lo scrive `RegistroCalore.comeMappa` (le stesse chiavi di `RegistroCaloreProva.kt`).
  final inizio = DateTime(2026, 10, 14, 18, 2).millisecondsSinceEpoch;
  Map<String, Object?> viaggio() => {
    'inizio': inizio,
    'quando': inizio + 47 * 60000,
    'campioni': 188,
    'stato_massimo': 2,
    'stato': 1,
    'margine_massimo': 0.91,
    'margine': 0.8,
    'batteria_prima': 30.0,
    'batteria_massima': 41.3,
    'batteria': 40.1,
    'cariche': 4,
    'secondi_al_livello': [1980, 720, 120, 0],
    'secondi_in_uso': 45,
    'secondi_nascosta': 0,
    'secondi_in_marcia': 2100,
    'fps_in_marcia': 18.3,
    'fps_voluti': 24.0,
    'fps_piu_lento': 9.5,
    'secondi_da_fermi': 720,
    'fps_da_fermi': 1.0,
    'ms_disegno': 6.2,
    'larghezza': 1600,
    'altezza': 900,
    'triangoli': 484000,
    'pezzi': [
      {'minuto': 0, 'stato': 0, 'margine': 0.52, 'batteria': 30.4, 'livello': 0, 'fps': 23.6},
      {'minuto': 5, 'stato': 2, 'margine': 0.91, 'batteria': 41.3, 'livello': 1, 'fps': 18.0},
      {'minuto': 10, 'stato': null, 'margine': null, 'batteria': null, 'livello': 2, 'fps': null},
    ],
  };
  String testo(List<(String, bool?, String)> voci, String titolo) => voci.singleWhere((v) => v.$1 == titolo).$3;
  bool? esito(List<(String, bool?, String)> voci, String titolo) => voci.singleWhere((v) => v.$1 == titolo).$2;

  test('senza un viaggio misurato si dice cosa fare', () {
    for (final niente in [null, '', 'non è json', '[]', '{}', 42]) {
      final voci = vociCalore(niente);
      expect(voci, hasLength(1), reason: '$niente');
      expect(voci.single.$1, 'Non ancora misurato');
      expect(voci.single.$2, isNull);
    }
  });

  test('il calore: lo stato di Android, il margine, la batteria', () {
    final voci = vociCalore(jsonEncode(viaggio()));
    final calore = testo(voci, 'Calore del telefono');
    expect(calore, contains('Dalle 18:02 del 14/10 alle 18:49 del 14/10.'));
    expect(calore, contains('Android: al massimo «caldo», all\'ultimo «tiepido».'));
    expect(calore, contains('fino a 0,91, all\'ultimo 0,80'));
    expect(calore, contains('la scena si alleggerisce da 0,85'));
    expect(calore, contains('Batteria: da 30,0 fino a 41,3 °C, all\'ultimo 40,1 °C; in carica (senza fili).'));
    // Dal «caldo» in su Android frena: è il segno rosso.
    expect(esito(voci, 'Calore del telefono'), isFalse);
    expect(esito(vociCalore(jsonEncode(viaggio()..['stato_massimo'] = 1)), 'Calore del telefono'), isTrue);
    for (final (n, nome) in [(0, 'normale'), (3, 'molto caldo'), (4, 'critico'), (6, 'emergenza')]) {
      expect(
        testo(vociCalore(jsonEncode(viaggio()..['stato_massimo'] = n)), 'Calore del telefono'),
        contains('«$nome»'),
      );
    }
  });

  test('un telefono che non dice il calore: si dice che non si sa', () {
    final vecchio = viaggio()
      ..['stato_massimo'] = null
      ..['stato'] = null
      ..['margine_massimo'] = null
      ..['margine'] = null
      ..['batteria_massima'] = null
      ..['batteria_prima'] = null
      ..['batteria'] = null
      ..['cariche'] = 0;
    final voci = vociCalore(jsonEncode(vecchio));
    final calore = testo(voci, 'Calore del telefono');
    expect(calore, contains('Android non dice lo stato termico'));
    expect(calore, isNot(contains('Margine')));
    expect(calore, isNot(contains('Batteria')));
    expect(esito(voci, 'Calore del telefono'), isNull);
    // La batteria non in carica, o in carica dal cavo.
    expect(
      testo(vociCalore(jsonEncode(viaggio()..['cariche'] = 0)), 'Calore del telefono'),
      contains('°C; non in carica.'),
    );
    expect(
      testo(vociCalore(jsonEncode(viaggio()..['cariche'] = 6)), 'Calore del telefono'),
      contains('in carica (senza fili, USB).'),
    );
  });

  test('per quanto la scena si è alleggerita', () {
    final voci = vociCalore(jsonEncode(viaggio()));
    final scena = testo(voci, 'Scena 3D alleggerita');
    expect(scena, contains('Piena per 33 min; alleggerita di uno per 12 min, di due per 2 min, al minimo per 0 s.'));
    expect(scena, contains('Col telefono in uso (vale almeno uno) per 45 s.'));
    expect(scena, isNot(contains('altra app')));
    expect(esito(voci, 'Scena 3D alleggerita'), isFalse);
    final mai = vociCalore(
      jsonEncode(
        viaggio()
          ..['secondi_al_livello'] = [2820, 0, 0, 0]
          ..['secondi_in_uso'] = 0
          ..['secondi_nascosta'] = 300,
      ),
    );
    expect(esito(mai, 'Scena 3D alleggerita'), isTrue);
    expect(testo(mai, 'Scena 3D alleggerita'), contains('Con un\'altra app sullo schermo dell\'auto per 5 min.'));
    expect(testo(mai, 'Scena 3D alleggerita'), isNot(contains('telefono in uso')));
  });

  test('i fotogrammi veri: in marcia, da fermi, e quanto pesa la scena', () {
    final voci = vociCalore(jsonEncode(viaggio()));
    final f = testo(voci, 'Fotogrammi della scena');
    expect(f, contains('In marcia 18,3 al secondo (ne voleva 24,0); il quarto di minuto più lento 9,5, su 35 min.'));
    expect(f, contains('Da fermi 1,0 al secondo, su 12 min.'));
    expect(f, contains('Disegno 6,2 ms; 1600×900 pixel; 484 mila triangoli.'));
    // Sotto quattro quinti di quelli che voleva non tiene il passo.
    expect(esito(voci, 'Fotogrammi della scena'), isFalse);
    expect(esito(vociCalore(jsonEncode(viaggio()..['fps_in_marcia'] = 19.5)), 'Fotogrammi della scena'), isTrue);
    // Ancora troppo poca strada.
    final poco = vociCalore(
      jsonEncode(
        viaggio()
          ..['fps_in_marcia'] = null
          ..['fps_voluti'] = null
          ..['fps_da_fermi'] = null,
      ),
    );
    expect(testo(poco, 'Fotogrammi della scena'), contains('In marcia: ancora troppo poco per dirlo.'));
    expect(testo(poco, 'Fotogrammi della scena'), isNot(contains('Da fermi')));
    expect(esito(poco, 'Fotogrammi della scena'), isNull);
  });

  test('lungo il viaggio: un rigo ogni cinque minuti, gli ultimi diciotto', () {
    final voci = vociCalore(jsonEncode(viaggio()));
    expect(testo(voci, 'Lungo il viaggio').split('\n'), [
      '+0 min · normale · margine 0,52 · 30,4 °C · livello 0 · 23,6 al secondo',
      '+5 min · caldo · margine 0,91 · 41,3 °C · livello 1 · 18,0 al secondo',
      '+10 min · livello 2',
    ]);
    final lungo = vociCalore(
      jsonEncode(
        viaggio()
          ..['pezzi'] = [
            for (var i = 0; i < 30; i++) {'minuto': i * 5, 'livello': 0},
          ],
      ),
    );
    final righe = testo(lungo, 'Lungo il viaggio').split('\n');
    expect(righe, hasLength(18));
    expect(righe.first, startsWith('+60 min'));
    expect(righe.last, startsWith('+145 min'));
    // Senza pezzi il rigo non c'è.
    expect(vociCalore(jsonEncode(viaggio()..['pezzi'] = [])).map((v) => v.$1), isNot(contains('Lungo il viaggio')));
  });

  testWidgets('nella scheda, sotto il traffico', (tester) async {
    Future<void> apri(Object? calore) => tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: Scaffold(
          body: DiagnosiAuto(
            dati: {
              'servizio': true,
              'navigazione': true,
              'descrittore': true,
              'androidAuto': '15.2.1',
              'installatore': null,
              'android': '15',
              'telefono': 'marca MODELLO-1',
              'traffico': {
                'inizio': inizio,
                'strato': true,
                'arrivati': 64,
                'errori': 0,
                'massimo': 9,
                'calore': calore,
              },
            },
          ),
        ),
      ),
    );
    await apri(jsonEncode(viaggio()));
    expect(find.text('Il calore in guida'), findsOneWidget);
    expect(find.text('Calore del telefono'), findsOneWidget);
    expect(find.text('Scena 3D alleggerita'), findsOneWidget);
    expect(find.text('Fotogrammi della scena'), findsOneWidget);
    expect(find.text('Lungo il viaggio'), findsOneWidget);
    await apri(null);
    expect(find.text('Il calore in guida'), findsOneWidget);
    expect(find.text('Non ancora misurato'), findsOneWidget);
    expect(find.text('Calore del telefono'), findsNothing);
  });

  testWidgets('senza ancora un viaggio sull\'auto la scheda si apre lo stesso', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: temaGdanav(Brightness.light),
        home: const Scaffold(
          body: DiagnosiAuto(
            dati: {
              'servizio': true,
              'navigazione': true,
              'descrittore': true,
              'android': '15',
              'telefono': 'marca MODELLO-1',
            },
          ),
        ),
      ),
    );
    expect(find.text('Il calore in guida'), findsOneWidget);
    expect(find.text('Non ancora misurato'), findsOneWidget);
  });
}
