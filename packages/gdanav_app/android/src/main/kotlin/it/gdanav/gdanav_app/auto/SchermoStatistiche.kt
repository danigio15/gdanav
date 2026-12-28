package it.gdanav.gdanav_app.auto

import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.constraints.ConstraintManager
import androidx.car.app.model.Action
import androidx.car.app.model.Pane
import androidx.car.app.model.PaneTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/**
 * Le statistiche del viaggio mentre lo si fa: i km percorsi e quelli che
 * restano, da quanto si viaggia con la velocità media e la massima, il
 * consumo, e i costi fin qui col loro dettaglio. Si apre dal tasto accanto
 * al tachimetro ([PannelloAuto]) o dal tasto in «Percorsi».
 *
 * Dal campo: «statistiche di viaggio così, aggiungendo i costi»,
 * «aggiungendo i km». Sono i numeri della scheda del telefono e del
 * riepilogo all'arrivo ([SchermoRiepilogoArrivo]), fatti a metà strada.
 *
 * Resta vivo mentre si guida; finita la guida se ne va da sé. Le righe
 * stanno in [StatisticheInAuto].
 */
class SchermoStatistiche(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    private var mostrate: StatisticheInAuto.Statistiche? = PonteAuto.cruscotto.statistiche

    private val controlla: () -> Unit = {
        val ora = PonteAuto.cruscotto.statistiche
        when {
            PonteAuto.guida == null || ora == null -> finish()
            ora != mostrate -> {
                mostrate = ora
                invalidate()
            }
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) {
        PonteAuto.ascolta(controlla)
        controlla()
    }

    override fun onStop(owner: LifecycleOwner) {
        PonteAuto.smetti(controlla)
    }

    override fun onGetTemplate(): Template {
        val s = mostrate ?: PonteAuto.cruscotto.statistiche
        // Quante righe mostra quest'auto: i costi sono l'ultima, e non si perdono.
        val limite = try {
            carContext.getCarService(ConstraintManager::class.java)
                .getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_PANE)
        } catch (e: Exception) {
            4
        }.coerceAtLeast(1)
        val pane = Pane.Builder()
        val righe = s?.let { StatisticheInAuto.righe(it, limite) }.orEmpty()
        // Una schermata senza righe Android Auto non la disegna.
        if (righe.isEmpty()) pane.addRow(Row.Builder().setTitle("Il viaggio è finito").build())
        for ((titolo, testo) in righe) {
            val riga = Row.Builder().setTitle(titolo)
            if (testo.isNotEmpty()) riga.addText(testo)
            pane.addRow(riga.build())
        }
        return PaneTemplate.Builder(pane.build())
            .setTitle(StatisticheInAuto.TITOLO)
            .setHeaderAction(Action.BACK)
            .build()
    }
}
