import 'package:flutter/material.dart';
import 'package:gdanav_core/gdanav_core.dart';

import 'vetro.dart';

/// La prossima area di servizio (o di sosta), in guida su una strada a
/// carreggiate separate: una riga sola, piccola, sotto gli avvisi. Il
/// cartello blu come quelli in autostrada (la pompa per quelle di servizio,
/// la P per quelle di sosta), il nome, quanto manca e i simboli di quello che
/// c'è.
class RigaProssimaArea extends StatelessWidget {
  const RigaProssimaArea({super.key, required this.area, required this.metri});

  final AreaServizio area;
  final double metri;

  /// Il blu dei cartelli dei servizi.
  static const blu = Color(0xFF1E5AA8);

  /// I simboli di quello che c'è, nell'ordine in cui si cercano.
  static List<(IconData, String)> simboli(AreaServizio a) => [
    if (a.carburante) (Icons.local_gas_station_rounded, 'carburante'),
    if (a.servizi.contains(Servizio.ricarica)) (Icons.ev_station_rounded, 'ricarica'),
    if (a.servizi.contains(Servizio.bar)) (Icons.local_cafe_rounded, 'bar'),
    if (a.servizi.contains(Servizio.ristorante)) (Icons.restaurant_rounded, 'ristorante'),
    if (a.servizi.contains(Servizio.market)) (Icons.shopping_basket_rounded, 'market'),
    if (a.servizi.contains(Servizio.bagni)) (Icons.wc_rounded, 'bagni'),
  ];

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context), t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    final simboli = RigaProssimaArea.simboli(area);
    final speciali = area.carburantiSpeciali;
    return Padding(
      key: const Key('prossima-area'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Semantics(
        label:
            '${area.titolo}, tra ${distanzaBreve(metri)}'
            '${simboli.isEmpty ? '' : ': ${[for (final (_, n) in simboli) n, ...speciali].join(', ')}'}',
        excludeSemantics: true,
        child: Vetro(
          raggio: 16,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(color: blu, borderRadius: BorderRadius.circular(7)),
                  child: Icon(
                    area.sosta ? Icons.local_parking_rounded : Icons.local_gas_station_rounded,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    // Che è un'area di servizio lo dice già il cartello blu:
                    // sul telefono stretto resta posto per il nome.
                    area.nome.trim().isEmpty ? area.titolo : area.nome.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(' · ', style: t.bodyMedium?.copyWith(color: muto)),
                Text(distanzaBreve(metri), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                if (simboli.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  for (final (icona, nome) in simboli) ...[
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: Icon(icona, size: 17, color: muto),
                    ),
                    // GPL e metano accanto alla pompa, col loro nome.
                    if (nome == 'carburante')
                      for (final s in speciali)
                        Padding(
                          padding: const EdgeInsets.only(left: 2, right: 2),
                          child: Text(
                            s,
                            style: t.labelSmall?.copyWith(color: muto, fontWeight: FontWeight.w700),
                          ),
                        ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
