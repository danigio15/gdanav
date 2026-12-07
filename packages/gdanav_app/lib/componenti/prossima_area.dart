import 'package:flutter/material.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../stato/prossima_area.dart' show simboliServizi, simboloEnergia;

/// La prossima area di servizio dentro le info del viaggio, sotto la riga
/// della batteria e dell'arrivo: «Colle Est · 12 km · ⛽ GPL ☕». Dal campo: «l'indicazione del prossimo autogrill devi metterla nelle
/// info viaggio». Il cartello blu con la pompa (o la presa, sull'elettrica,
/// e sulla plug-in quando l'area ha solo la presa), e dell'energia solo
/// quella dell'auto. Prima stava da sola, in un riquadro sotto gli avvisi.
class RigaAreaDelViaggio extends StatelessWidget {
  const RigaAreaDelViaggio({super.key, required this.area, required this.metri, required this.alimentazione});

  final AreaServizio area;
  final double metri;
  final Alimentazione alimentazione;

  /// Il blu dei cartelli dei servizi.
  static const blu = Color(0xFF1E5AA8);

  /// Quello che c'è, in icone, nell'ordine in cui si cerca: dell'energia
  /// solo quella dell'auto (la pompa col nome di GPL e metano, se l'auto va
  /// a quelli), poi bar, ristorante, market, bagni.
  static List<(IconData, String?)> simboli(AreaServizio a, Alimentazione auto) {
    final c = auto.carburante;
    final pompa = c != null && a.servizi.any(Alimentazione.termica(c).servizi.contains);
    return [
      if (pompa) (Icons.local_gas_station_rounded, c == Carburante.gpl || c == Carburante.metano ? c.nome : null),
      if (auto.corrente && a.servizi.contains(Servizio.ricarica)) (Icons.ev_station_rounded, null),
      if (a.servizi.contains(Servizio.bar)) (Icons.local_cafe_rounded, null),
      if (a.servizi.contains(Servizio.ristorante)) (Icons.restaurant_rounded, null),
      if (a.servizi.contains(Servizio.market)) (Icons.shopping_basket_rounded, null),
      if (a.servizi.contains(Servizio.bagni)) (Icons.wc_rounded, null),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context), t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    final nome = area.nome.trim().isEmpty ? area.titolo : area.nome.trim();
    return Semantics(
      key: const Key('prossima-area'),
      label: '${area.titolo} $nome, tra ${distanzaBreve(metri)}: ${simboliServizi(area, alimentazione)}',
      excludeSemantics: true,
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(color: blu, borderRadius: BorderRadius.circular(6)),
            child: Icon(
              simboloEnergia(area, alimentazione).startsWith('⛽')
                  ? Icons.local_gas_station_rounded
                  : Icons.ev_station_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              nome,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text(' · ', style: t.bodyMedium?.copyWith(color: muto)),
          Text(distanzaBreve(metri), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          for (final (icona, scritta) in simboli(area, alimentazione)) ...[
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: Icon(icona, size: 17, color: muto),
            ),
            if (scritta != null)
              Padding(
                padding: const EdgeInsets.only(left: 2, right: 2),
                child: Text(
                  scritta,
                  style: t.labelSmall?.copyWith(color: muto, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
