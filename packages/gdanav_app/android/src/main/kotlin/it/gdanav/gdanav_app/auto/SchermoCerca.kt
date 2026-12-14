package it.gdanav.gdanav_app.auto

import android.os.Handler
import android.os.Looper
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.CarIcon
import androidx.car.app.model.ItemList
import androidx.car.app.model.Row
import androidx.car.app.model.SearchTemplate
import androidx.car.app.model.Template
import androidx.core.graphics.drawable.IconCompat
import it.gdanav.gdanav_app.R

/**
 * La ricerca sull'auto: si scrive (o si detta) e si sceglie. Con [imposta]
 * («casa» o «lavoro») il posto scelto si salva invece di partire.
 */
class SchermoCerca(carContext: CarContext, private val imposta: String? = null) : Screen(carContext) {
    private val attesa = Handler(Looper.getMainLooper())

    /** Cosa si è scritto, cosa c'è in pagina e quando ridisegnare: vedi [RicercaInAuto]. */
    private val ricerca = RicercaInAuto<PonteAuto.Luogo>()

    private val richiamo = object : SearchTemplate.SearchCallback {
        override fun onSearchTextChanged(testo: String) {
            // Il testo si ricorda e basta: scrivendo non si ridisegna niente.
            ricerca.scrive(testo)
            // Una richiesta quando si smette di scrivere, non una per lettera.
            attesa.removeCallbacksAndMessages(null)
            attesa.postDelayed({ cerca(testo) }, 700)
        }

        override fun onSearchSubmitted(testo: String) {
            attesa.removeCallbacksAndMessages(null)
            cerca(testo)
        }
    }

    private fun cerca(testo: String) {
        val passo = ricerca.parte(testo)
        if (passo.ridisegna) invalidate()
        val questa = passo.richiesta ?: return
        PonteAuto.cerca(testo) { trovati ->
            if (ricerca.arrivati(questa, trovati)) invalidate()
        }
    }

    override fun onGetTemplate(): Template {
        /* «Non fa scrivere: parte la ricerca e toglie la scritta messa.» Il
         * campo lo tiene Android Auto, e a ogni ridisegno lo rimette a posto
         * a modo suo: quando al posto dell'elenco arrivava la rotella lo
         * svuotava. Qui la schermata è sempre un elenco, mai la rotella, e si
         * ridisegna solo quando arrivano i risultati di quello che c'è nel
         * campo ([RicercaInAuto]); il campo riparte comunque da quello che si
         * è scritto. */
        val modello = SearchTemplate.Builder(richiamo)
            .setInitialSearchText(ricerca.scritto)
            .setHeaderAction(Action.BACK)
            .setSearchHint(
                when (imposta) {
                    "casa" -> "Indirizzo di Casa"
                    "lavoro" -> "Indirizzo del Lavoro"
                    else -> "Dove andiamo?"
                },
            )
            .setShowKeyboardByDefault(true)
        /* Prima di scrivere: le ultime ricerche, come in Waze. «Su Android
         * Auto continuano a non uscire le ultime ricerche fatte»: l'elenco
         * restava vuoto fino alla terza lettera. */
        if (ricerca.pagina == RicercaInAuto.Pagina.RECENTI) {
            val elenco = ItemList.Builder().setNoItemsMessage("Scrivi almeno tre lettere")
            for (l in PonteAuto.luoghi.filter { it.tipo == "recente" }.take(6)) {
                val riga = Row.Builder().setTitle(l.etichetta).setOnClickListener { scegli(l) }
                    .setImage(icona(R.drawable.icona_recenti), Row.IMAGE_TYPE_ICON)
                if (l.descrizione.isNotEmpty()) riga.addText(l.descrizione)
                elenco.addItem(riga.build())
            }
            return modello.setItemList(elenco.build()).build()
        }
        val elenco = ItemList.Builder().setNoItemsMessage("Nessun posto trovato")
        for (l in ricerca.risultati.take(6)) {
            val riga = Row.Builder().setTitle(l.nome).setOnClickListener { scegli(l) }
            if (l.descrizione.isNotEmpty()) riga.addText(l.descrizione)
            elenco.addItem(riga.build())
        }
        return modello.setItemList(elenco.build()).build()
    }

    private fun icona(id: Int): CarIcon = CarIcon.Builder(IconCompat.createWithResource(carContext, id)).build()

    private fun scegli(l: PonteAuto.Luogo) {
        val tipo = imposta
        if (tipo == null) {
            PonteAuto.vai(l)
            screenManager.popToRoot()
            return
        }
        PonteAuto.imposta(tipo, l) { fatto ->
            val nome = if (tipo == "casa") "Casa" else "Lavoro"
            CarToast.makeText(
                carContext,
                if (fatto) "$nome salvato: ${l.nome}" else "Non si è potuto salvare $nome",
                CarToast.LENGTH_LONG,
            ).show()
            screenManager.pop()
        }
    }
}
