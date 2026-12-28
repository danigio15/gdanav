import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../stato/gestore_guida.dart';
import '../tema.dart';

/// Le statistiche del viaggio, mentre lo si fa: la strada fatta dentro un
/// anello, la velocità massima e la media, la durata, la strada che resta —
/// e i costi fin qui, il pedaggio già pagato e l'energia.
///
/// Dal campo, davanti al navigatore di serie dell'auto («Statistiche di
/// guida»): «statistiche di viaggio così, aggiungendo i costi»,
/// «aggiungendo i km etc». Si apre toccando l'arrivo e i km che restano,
/// in basso nella guida.
Future<void> mostraStatisticheViaggio(BuildContext context, GestoreGuida guida) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (contesto) => SchedaStatisticheViaggio(guida: guida),
);

class SchedaStatisticheViaggio extends StatefulWidget {
  const SchedaStatisticheViaggio({super.key = const Key('statistiche-viaggio'), required this.guida});

  final GestoreGuida guida;

  @override
  State<SchedaStatisticheViaggio> createState() => _SchedaStatisticheViaggioState();
}

class _SchedaStatisticheViaggioState extends State<SchedaStatisticheViaggio> {
  // La durata è un cronometro: va avanti anche fermi al semaforo, quando la
  // guida non ha niente di nuovo da dire.
  late final Timer _secondi = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _secondi;
  }

  @override
  void dispose() {
    _secondi.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.guida,
    builder: (context, _) => switch (widget.guida.statistiche) {
      final s? => VistaStatisticheViaggio(statistiche: s, onChiudi: () => Navigator.of(context).maybePop()),
      // Il viaggio è finito mentre la scheda era aperta.
      null => const Padding(padding: EdgeInsets.fromLTRB(24, 8, 24, 32), child: Text('Nessun viaggio in corso.')),
    },
  );
}

/// Il disegno, coi numeri già fatti: da solo sta anche in una fotografia.
class VistaStatisticheViaggio extends StatelessWidget {
  const VistaStatisticheViaggio({super.key, required this.statistiche, this.onChiudi});

  final StatisticheViaggio statistiche;
  final VoidCallback? onChiudi;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context), t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    final verde = ColoriGdanav.di(context).libera;
    final s = statistiche, r = s.finQui;
    final (numero, unita) = s.distanza;
    final (resta, restaUnita) = s.restante;
    final costi = s.costi;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Statistiche di viaggio', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
              if (onChiudi != null)
                IconButton(
                  key: const Key('chiudi-statistiche'),
                  tooltip: 'Chiudi',
                  onPressed: onChiudi,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // La strada fatta, dentro l'anello: si riempie andando verso la meta.
          Center(
            child: Semantics(
              label: 'Distanza percorsa: $numero $unita',
              excludeSemantics: true,
              child: SizedBox(
                key: const Key('anello-distanza'),
                width: 148,
                height: 132,
                child: CustomPaint(
                  painter: _Anello(quota: s.quota, colore: verde, fondo: tema.colorScheme.surfaceContainerHighest),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(unita, style: t.labelMedium?.copyWith(color: muto)),
                      Text(
                        numero,
                        style: t.displaySmall?.copyWith(color: verde, fontWeight: FontWeight.w600),
                      ),
                      Icon(Icons.directions_car_filled_rounded, color: verde, size: 26),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: Text('Distanza', style: t.labelLarge?.copyWith(color: muto)),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Numero(
                  chiave: const Key('velocita-massima'),
                  icona: Icons.rocket_launch_outlined,
                  nome: 'Velocità massima',
                  valore: StatisticheViaggio.kmh(s.massimaKmh),
                  unita: 'km/h',
                ),
              ),
              Expanded(
                child: _Numero(
                  chiave: const Key('durata'),
                  icona: Icons.timer_outlined,
                  nome: 'Durata',
                  valore: s.durataOrologio,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Numero(
                  chiave: const Key('velocita-media'),
                  icona: Icons.speed_rounded,
                  nome: 'Velocità media',
                  valore: StatisticheViaggio.kmh(s.mediaKmh),
                  unita: 'km/h',
                ),
              ),
              Expanded(
                child: _Numero(
                  chiave: const Key('strada-che-resta'),
                  icona: Icons.flag_outlined,
                  nome: 'Strada che resta',
                  valore: resta,
                  unita: restaUnita,
                ),
              ),
            ],
          ),
          if (r.consumoTesto case final consumo?) ...[
            const SizedBox(height: 14),
            _Numero(
              chiave: const Key('consumo'),
              icona: r.elettrica ? Icons.bolt_rounded : Icons.local_gas_station_outlined,
              nome: r.elettrica ? 'Energia' : 'Carburante',
              valore: consumo,
              piccolo: true,
            ),
          ],
          const Divider(height: 32),
          Row(
            children: [
              Icon(Icons.euro_rounded, size: 18, color: verde),
              const SizedBox(width: 6),
              Text('Costi fin qui', style: t.titleSmall?.copyWith(color: muto)),
            ],
          ),
          const SizedBox(height: 8),
          if (costi.isEmpty)
            Text(
              'Metti i prezzi nelle opzioni per vederli.',
              key: const Key('costi-senza-prezzi'),
              style: t.bodyMedium?.copyWith(color: muto),
            )
          else
            Column(
              key: const Key('costi'),
              children: [
                for (final (cosa, quanto) in costi)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            cosa,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: cosa == 'Totale'
                                ? t.titleMedium?.copyWith(fontWeight: FontWeight.w800)
                                : t.bodyLarge?.copyWith(color: muto),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          quanto,
                          style: cosa == 'Totale'
                              ? t.titleMedium?.copyWith(fontWeight: FontWeight.w800)
                              : t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Un numero col suo nome sopra: «Velocità massima», «112 km/h».
class _Numero extends StatelessWidget {
  const _Numero({
    required this.chiave,
    required this.icona,
    required this.nome,
    required this.valore,
    this.unita = '',
    this.piccolo = false,
  });

  final Key chiave;
  final IconData icona;
  final String nome, valore, unita;

  /// Una frase, non un numero («14,2 kWh · 14,5 kWh/100 km»).
  final bool piccolo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context), t = tema.textTheme;
    final muto = tema.colorScheme.onSurfaceVariant;
    return Column(
      key: chiave,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icona, size: 18, color: ColoriGdanav.di(context).libera),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                nome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium?.copyWith(color: muto),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: valore,
                style: (piccolo ? t.titleMedium : t.headlineSmall)?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (unita.isNotEmpty)
                TextSpan(
                  text: ' $unita',
                  style: t.bodyMedium?.copyWith(color: muto),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// L'anello aperto in basso, come un contachilometri: il fondo grigio, e
/// sopra la parte fatta.
class _Anello extends CustomPainter {
  const _Anello({required this.quota, required this.colore, required this.fondo});

  final double quota;
  final Color colore, fondo;

  /// Parte da in basso a sinistra e gira per tre quarti.
  static const _inizio = math.pi * 0.75, _giro = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const spessore = 9.0;
    final raggio = math.min(size.width, size.height * 1.12) / 2 - spessore / 2;
    final centro = Offset(size.width / 2, raggio + spessore / 2);
    final dove = Rect.fromCircle(center: centro, radius: raggio);
    final penna = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = spessore
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(dove, _inizio, _giro, false, penna..color = fondo);
    // Appena partiti un punto si vede lo stesso: l'anello non è mai vuoto.
    canvas.drawArc(dove, _inizio, _giro * math.max(0.02, quota.clamp(0.0, 1.0)), false, penna..color = colore);
  }

  @override
  bool shouldRepaint(_Anello vecchio) => vecchio.quota != quota || vecchio.colore != colore || vecchio.fondo != fondo;
}
