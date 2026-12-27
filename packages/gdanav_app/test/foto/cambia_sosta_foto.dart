/// Le fotografie di **«Cambia sosta»**: la scheda del viaggio con il tasto
/// sulla sosta, l'elenco delle colonnine fra cui scegliere, e la guida con i
/// chilometri alla sosta prima del nome.
///
/// Non è una prova: è un attrezzo per **guardare**, come
/// `navigatore_foto.dart`. Si lancia a mano:
///
/// ```sh
/// cd packages/gdanav_app && flutter test --update-goldens test/foto/cambia_sosta_foto.dart
/// ```
///
/// Le fotografie finiscono in `collaudo/foto/soste/`, che la repository non
/// tiene. La mappa è il fondo grigio delle prove, le colonnine sono finte.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../aiuti.dart';

/// Roboto e le icone di Material, dalla cartella di Flutter.
Future<void> _caratteri() async {
  final radice = Platform.environment['FLUTTER_ROOT'];
  if (radice == null || radice.isEmpty) return;
  final cartella = '$radice/bin/cache/artifacts/material_fonts';
  Future<ByteData> leggi(String nome) => File('$cartella/$nome').readAsBytes().then((b) => b.buffer.asByteData());
  for (final famiglia in ['Roboto', 'packages/gdanav_app/Roboto']) {
    final f = FontLoader(famiglia);
    for (final peso in ['Regular', 'Medium', 'Bold', 'Black']) {
      if (File('$cartella/Roboto-$peso.ttf').existsSync()) f.addFont(leggi('Roboto-$peso.ttf'));
    }
    await f.load();
  }
  if (File('$cartella/MaterialIcons-Regular.otf').existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(leggi('MaterialIcons-Regular.otf'))).load();
  }
}

const _dove = '../../../../collaudo/foto/soste';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_caratteri);

  testWidgets('la scheda con «Cambia sosta», le colonnine fra cui scegliere, la guida', (tester) async {
    preparaPiattaforma(portachiavi: impostazioniComplete);
    final a = await ambiente(tester);
    tester.view
      ..physicalSize = const Size(390 * 3, 844 * 3)
      ..devicePixelRatio = 3;
    await tester.pumpWidget(a.app());
    a.auto.manuale.imposta(80);
    await tester.pump();
    await tester.runAsync(() => a.viaggio.vaiA(const Luogo(nome: 'Nord', posizione: Punto(46.5, 12))));
    await tester.pumpAndSettle();

    await scorriScheda(tester);
    await tester.ensureVisible(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/1-scheda.png'));

    await tester.tap(find.byKey(const Key('cambia-sosta-1')));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/2-scegli.png'));

    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avvia'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_dove/3-guida.png'));
    await tester.runAsync(a.guida.ferma);
  });
}
