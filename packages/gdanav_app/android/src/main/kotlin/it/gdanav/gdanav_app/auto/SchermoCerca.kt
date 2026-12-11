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
    private var risultati: List<PonteAuto.Luogo> = emptyList()
    private var cercando = false
    private var ultima = 0

    private val richiamo = object : SearchTemplate.SearchCallback {
        override fun onSearchTextChanged(testo: String) {
            // Il testo si ricorda subito: ogni schermata nuova lo rimette nel
            // campo (vedi [onGetTemplate]).
            scritto = testo
            // Una richiesta quando si smette di scrivere, non una per lettera.
            attesa.removeCallbacksAndMessages(null)
            attesa.postDelayed({ cerca(testo) }, 700)
        }

        override fun onSearchSubmitted(testo: String) {
            attesa.removeCallbacksAndMessages(null)
            cerca(testo)
        }
    }

    /** Quello che si e' scritto: corto, si mostrano le ultime ricerche. */
    private var scritto = ""

    private fun cerca(testo: String) {
        scritto = testo
        if (testo.trim().length < 3) {
            risultati = emptyList()
            invalidate()
            return
        }
        val questa = ++ultima
        cercando = true
        // Coi risultati di prima sullo schermo non si ridisegna niente: si
        // aspetta quelli nuovi.
        if (risultati.isEmpty()) invalidate()
        PonteAuto.cerca(testo) { trovati ->
            if (questa != ultima) return@cerca
            risultati = trovati
            cercando = false
            invalidate()
        }
    }

    override fun onGetTemplate(): Template {
        /* «Dopo tre lettere va in ricerca e non si riesce più a scrivere»:
         * alla terza lettera la ricerca ridisegnava la schermata, e la
         * schermata nuova nasceva col campo vuoto — quello che si stava
         * scrivendo spariva, e al suo posto girava la rotella. Adesso il
         * campo riparte sempre da quello che si è scritto, e mentre si cerca
         * restano i risultati di prima: la rotella solo la prima volta. */
        val modello = SearchTemplate.Builder(richiamo)
            .setInitialSearchText(scritto)
            .setHeaderAction(Action.BACK)
            .setSearchHint(
                when (imposta) {
                    "casa" -> "Indirizzo di Casa"
                    "lavoro" -> "Indirizzo del Lavoro"
                    else -> "Dove andiamo?"
                },
            )
            .setShowKeyboardByDefault(true)
        if (cercando && risultati.isEmpty()) return modello.setLoading(true).build()
        val elenco = ItemList.Builder().setNoItemsMessage(
            if (scritto.trim().length >= 3 && !cercando) "Nessun posto trovato" else "Scrivi almeno tre lettere",
        )
        /* Prima di scrivere: le ultime ricerche, come in Waze. «Su Android
         * Auto continuano a non uscire le ultime ricerche fatte»: l'elenco
         * restava vuoto fino alla terza lettera. */
        if (scritto.trim().length < 3) {
            for (l in PonteAuto.luoghi.filter { it.tipo == "recente" }.take(6)) {
                val riga = Row.Builder().setTitle(l.etichetta).setOnClickListener { scegli(l) }
                    .setImage(icona(R.drawable.icona_recenti), Row.IMAGE_TYPE_ICON)
                if (l.descrizione.isNotEmpty()) riga.addText(l.descrizione)
                elenco.addItem(riga.build())
            }
            return modello.setItemList(elenco.build()).build()
        }
        for (l in risultati.take(6)) {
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
