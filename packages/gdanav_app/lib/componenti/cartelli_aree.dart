import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../stato/prossima_area.dart'
    show ProssimaArea, ServizioCartello, nomeBreveArea, serviziAParole, serviziCartello;

/// Il cartello verde di un'area di servizio, come quelli dell'autostrada:
/// sopra quello che c'è (la ricarica, il parcheggio, il distributore, il
/// ristorante, il bar, i bagni, il market), sotto il nome, a destra i km.
///
/// Dal campo, davanti al navigatore di serie dell'auto: «riusciamo a farlo
/// così, le informazioni autogrill». Prima era una riga di testo dentro le
/// info del viaggio, e solo per la prossima.
class CartelloArea extends StatelessWidget {
  const CartelloArea({super.key, required this.area, required this.metri, this.grande = false});

  final AreaServizio area;
  final double metri;

  /// Nell'elenco: più alto, e le icone più grandi.
  final bool grande;

  /// Il verde dei cartelli dell'autostrada.
  static const verde = Color(0xFF0B6E3A);

  /// Quello che c'è, in icone, nell'ordine dei cartelli veri. Il parcheggio
  /// c'è sempre: è un'area di servizio. GPL e metano si dicono col nome:
  /// la benzina c'è quasi sempre, loro no.
  static List<(IconData, String?)> simboli(AreaServizio a) => [
    for (final s in serviziCartello(a))
      (
        icone[s]!,
        s == ServizioCartello.carburante && a.carburantiSpeciali.isNotEmpty ? a.carburantiSpeciali.join(' ') : null,
      ),
  ];

  /// L'icona di ogni servizio: le stesse sul telefono e sullo schermo
  /// dell'auto ([iconeCartelli]).
  static const icone = {
    ServizioCartello.ricarica: Icons.ev_station_rounded,
    ServizioCartello.parcheggio: Icons.local_parking_rounded,
    ServizioCartello.carburante: Icons.local_gas_station_rounded,
    ServizioCartello.ristorante: Icons.restaurant_rounded,
    ServizioCartello.bar: Icons.local_cafe_rounded,
    ServizioCartello.bagni: Icons.wc_rounded,
    ServizioCartello.market: Icons.shopping_basket_rounded,
  };

  /// I km in due pezzi, il numero grande e l'unità piccola: («28», «km»),
  /// («1,4», «km»), («600», «m»).
  static (String, String) distanza(double metri) {
    final testo = distanzaBreve(metri), spazio = testo.lastIndexOf(' ');
    return spazio < 0 ? (testo, '') : (testo.substring(0, spazio), testo.substring(spazio + 1));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final (numero, unita) = distanza(metri);
    final icona = grande ? 24.0 : 20.0;
    return Semantics(
      label: '${area.titolo}, tra ${distanzaBreve(metri)}: ${serviziAParole(area)}',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(color: verde, borderRadius: BorderRadius.circular(12)),
        padding: const EdgeInsets.all(2),
        child: Container(
          // Il filetto bianco dei cartelli.
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.75), width: 1.2),
          ),
          padding: EdgeInsets.fromLTRB(12, grande ? 9 : 6, 12, grande ? 9 : 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Un'area con tutto, e GPL e metano, su un telefono
                    // stretto: le icone si stringono, non escono.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (simbolo, scritta) in simboli(area)) ...[
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(simbolo, size: icona, color: Colors.white),
                            ),
                            if (scritta != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  scritta,
                                  style: t.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: grande ? 4 : 2),
                    Text(
                      nomeBreveArea(area),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (grande ? t.titleSmall : t.bodyMedium)?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: numero,
                      style: (grande ? t.headlineSmall : t.titleLarge)?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (unita.isNotEmpty)
                      TextSpan(
                        text: ' $unita',
                        style: t.bodySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// I cartelli delle prossime aree di servizio, uno sopra l'altro, dentro le
/// info del viaggio. Toccandoli si apre l'elenco di tutte quelle che restano
/// sul percorso ([mostraAreeSulPercorso]).
class CartelliAree extends StatelessWidget {
  const CartelliAree({super.key = const Key('cartelli-aree'), required this.area, this.quanti = 2});

  final ProssimaArea area;

  /// Quanti tenerne in vista: due, uno dove lo schermo è basso.
  final int quanti;

  @override
  Widget build(BuildContext context) {
    final cartelli = area.cartelli(quanti);
    if (cartelli.isEmpty) return const SizedBox.shrink();
    return Semantics(
      button: true,
      hint: 'Tutte le aree di servizio sul percorso',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => mostraAreeSulPercorso(context, area),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, a) in cartelli.indexed) ...[
              if (i > 0) const SizedBox(height: 4),
              CartelloArea(key: ValueKey('cartello-${a.area.id}'), area: a.area, metri: area.mancano(a)),
            ],
          ],
        ),
      ),
    );
  }
}

/// «13 aree di servizio rimaste sul percorso», «1 area di servizio rimasta
/// sul percorso».
String areeRimaste(int quante) =>
    quante == 1 ? '1 area di servizio rimasta sul percorso' : '$quante aree di servizio rimaste sul percorso';

/// L'elenco di tutte le aree di servizio che restano sul percorso, coi km
/// che mancano a ognuna: si apre toccando i cartelli, e si chiude con
/// «Nascondi». Resta vivo: andando avanti i km scendono e le aree passate
/// se ne vanno.
Future<void> mostraAreeSulPercorso(BuildContext context, ProssimaArea area) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (contesto) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.62,
    maxChildSize: 0.92,
    builder: (contesto, scorrimento) => ListenableBuilder(
      listenable: area,
      builder: (contesto, _) {
        final t = Theme.of(contesto).textTheme;
        final tutte = area.davanti;
        return Column(
          key: const Key('aree-sul-percorso'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tutte.isEmpty ? 'Nessuna area di servizio rimasta sul percorso' : areeRimaste(tutte.length),
                      style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    key: const Key('nascondi-aree'),
                    onPressed: () => Navigator.of(contesto).pop(),
                    child: const Text('Nascondi'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: scorrimento,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: tutte.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, i) => CartelloArea(
                  key: ValueKey('area-${tutte[i].area.id}'),
                  area: tutte[i].area,
                  metri: area.mancano(tutte[i]),
                  grande: true,
                ),
              ),
            ),
          ],
        );
      },
    ),
  ),
);

/// Il nome dell'icona delle statistiche del viaggio, fra quelle mandate
/// all'auto.
const immagineStatistiche = 'cartello-statistiche';

/// Le icone bianche dei cartelli per lo schermo dell'auto, disegnate qui
/// come sul telefono: «cartello-ricarica», «cartello-parcheggio»… e quella
/// delle statistiche. PNG a [scala]× di [lato] punti, senza fondo: il verde
/// del cartello lo mette l'auto.
Future<Map<String, Uint8List>> iconeCartelli({double lato = 24, double scala = 3}) async {
  Future<Uint8List> glifo(IconData icona) async {
    final registro = ui.PictureRecorder();
    final c = Canvas(registro)..scale(scala);
    final testo = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icona.codePoint),
        style: TextStyle(fontFamily: icona.fontFamily, package: icona.fontPackage, fontSize: lato, color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    testo.paint(c, Offset((lato - testo.width) / 2, (lato - testo.height) / 2));
    final img = await registro.endRecording().toImage((lato * scala).round(), (lato * scala).round());
    return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  return {
    for (final MapEntry(:key, :value) in CartelloArea.icone.entries) 'cartello-${key.name}': await glifo(value),
    immagineStatistiche: await glifo(Icons.query_stats_rounded),
  };
}
