package it.gdanav.gdanav_app.auto

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ItemList
import androidx.car.app.model.MessageTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.SearchTemplate
import androidx.car.app.model.Template
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/**
 * Finita una ricarica in viaggio: «Hai ricaricato 32 kWh a … Quanto hai
 * speso?», con «Scrivi l'importo» e «Dopo». Dal campo: «non fa inserire il
 * costo della ricarica per calcolare il costo del viaggio» — la domanda era
 * solo sul telefono.
 *
 * Si apre da fermi (`SchermoNavigazione.chiediLaSpesa`) e ripartendo si
 * chiude da sé, come quando si risponde sul telefono.
 */
class SchermoSpesa(carContext: CarContext, private val ricarica: SpesaInAuto.Ricarica) :
    Screen(carContext), DefaultLifecycleObserver {
    // Ripartiti, torna la mappa: la domanda resta sul telefono, e all'arrivo.
    private val controlla: () -> Unit = {
        if (SpesaInAuto.daChiudere(ricarica, PonteAuto.ricarica, PonteAuto.daFermi())) finish()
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
        val scrivi = Action.Builder()
            .setTitle("Scrivi l'importo")
            .setOnClickListener {
                screenManager.pushForResult(SchermoImporto(carContext, ricarica)) { fatto ->
                    if (fatto == true) finish()
                }
            }
        if (carContext.carAppApiLevel >= 4) scrivi.setFlags(Action.FLAG_PRIMARY)
        val dopo = Action.Builder()
            .setTitle("Dopo")
            .setOnClickListener {
                PonteAuto.ricaricaDopo()
                finish()
            }
        return MessageTemplate.Builder(SpesaInAuto.domanda(ricarica))
            .setTitle("Ricarica")
            .setHeaderAction(Action.BACK)
            .addAction(scrivi.build())
            .addAction(dopo.build())
            .build()
    }
}

/**
 * L'importo, scritto o dettato sulla tastiera dell'auto (da fermi). Con la
 * tariffa della colonnina c'è anche la riga «Va bene la stima», da toccare.
 */
class SchermoImporto(carContext: CarContext, private val ricarica: SpesaInAuto.Ricarica) :
    Screen(carContext), DefaultLifecycleObserver {
    private val controlla: () -> Unit = {
        if (SpesaInAuto.daChiudere(ricarica, PonteAuto.ricarica, PonteAuto.daFermi())) finish()
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) {
        PonteAuto.ascolta(controlla)
    }

    override fun onStop(owner: LifecycleOwner) {
        PonteAuto.smetti(controlla)
    }

    private val richiamo = object : SearchTemplate.SearchCallback {
        override fun onSearchSubmitted(testo: String) {
            val euro = SpesaInAuto.euro(testo)
            if (euro == null) {
                avvisa("Scrivi solo l'importo, per esempio 18,50")
                return
            }
            segna(euro)
        }
    }

    private fun segna(euro: Double) {
        PonteAuto.pagaRicarica(ricarica.i, euro)
        avvisa("Ricarica: ${SpesaInAuto.importo(euro)}")
        setResult(true)
        finish()
    }

    private fun avvisa(testo: String) {
        try {
            CarToast.makeText(carContext, testo, CarToast.LENGTH_LONG).show()
        } catch (_: Exception) {
        }
    }

    override fun onGetTemplate(): Template {
        // Sempre lo stesso modello: ridisegnato, l'auto svuota il campo
        // (vedi SchermoCerca).
        val elenco = ItemList.Builder().setNoItemsMessage("Scrivi quanto hai speso e conferma")
        ricarica.stima?.let { stima ->
            elenco.addItem(
                Row.Builder()
                    .setTitle("Va bene la stima: ${SpesaInAuto.importo(stima)}")
                    .addText("Dalla tariffa della colonnina")
                    .setOnClickListener { segna(stima) }
                    .build(),
            )
        }
        return SearchTemplate.Builder(richiamo)
            .setHeaderAction(Action.BACK)
            .setSearchHint("Quanto hai speso? Es. 18,50")
            .setShowKeyboardByDefault(true)
            .setItemList(elenco.build())
            .build()
    }
}
