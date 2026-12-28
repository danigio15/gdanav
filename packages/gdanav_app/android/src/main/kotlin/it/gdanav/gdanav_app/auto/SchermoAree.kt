package it.gdanav.gdanav_app.auto

import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.constraints.ConstraintManager
import androidx.car.app.model.Action
import androidx.car.app.model.CarColor
import androidx.car.app.model.CarIcon
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import it.gdanav.gdanav_app.R

/**
 * Tutte le aree di servizio che restano sul percorso, dalla più vicina:
 * il nome e quanto manca, e sotto quello che c'è. Si apre toccando i
 * cartelli verdi sopra la mappa ([PannelloAuto]) o dal tasto in «Percorsi».
 *
 * Dal campo: «se clicchi ti fa vedere tutti quelli lungo il tragitto».
 *
 * Resta vivo: andando avanti i km scendono e le aree passate se ne vanno.
 * Finita la guida lo schermo se ne va da sé. Le righe non si toccano: è un
 * elenco da leggere. I conti stanno in [AreeInAuto].
 */
class SchermoAree(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    private var mostrate: AreeInAuto.Aree = PonteAuto.cruscotto.aree

    private val controlla: () -> Unit = {
        val ora = PonteAuto.cruscotto.aree
        when {
            PonteAuto.guida == null -> finish()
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
        val aree = mostrate
        // Quante righe mostra quest'auto mentre si guida.
        val limite = try {
            carContext.getCarService(ConstraintManager::class.java)
                .getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_LIST)
        } catch (e: Exception) {
            6
        }.coerceAtLeast(1)
        val lista = ItemList.Builder().setNoItemsMessage(AreeInAuto.NESSUNA)
        // L'icona dice dove quest'auto trova la sua energia: la presa o la pompa.
        val presa = icona(R.drawable.icona_colonnina)
        val pompa = icona(R.drawable.icona_distributore)
        for (c in aree.tutte.take(limite)) {
            val riga = Row.Builder().setTitle(AreeInAuto.riga(c))
            AreeInAuto.servizi(c).takeIf { it.isNotEmpty() }?.let { riga.addText(it) }
            riga.setImage(
                if (PonteAuto.cruscotto.elettrica && "ricarica" in c.servizi) presa else pompa,
                Row.IMAGE_TYPE_ICON,
            )
            lista.addItem(riga.build())
        }
        return ListTemplate.Builder()
            .setTitle(AreeInAuto.titolo(aree.rimaste))
            .setHeaderAction(Action.BACK)
            .setSingleList(lista.build())
            .build()
    }

    private fun icona(id: Int): CarIcon =
        CarIcon.Builder(IconCompat.createWithResource(carContext, id)).setTint(CarColor.GREEN).build()
}
