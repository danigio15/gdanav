package it.gdanav.gdanav_app.auto

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarIcon
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Template
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import it.gdanav.gdanav_app.R

/**
 * Le strade fra cui scegliere mentre si guida: il tasto «percorsi» accanto
 * allo zoom (`ComandiRapidiAuto.Tasto.PERCORSI`).
 *
 * Dal campo, con la foto dei tasti: «sul lato sinistro devi mettere il tasto
 * con ricalcola percorso e mostrare i vari percorsi veloci breve energy
 * saver». Aperta, chiede al telefono le strade da dove si è (intanto
 * «carico») e le elenca con le stesse righe di prima di partire
 * ([rigaStrada]): la durata e il nome — più rapida, più breve, risparmia
 * energia… —, da dove passa, i km, la batteria all'arrivo, il consumo. Quella
 * che si sta già facendo dice «in uso».
 *
 * Toccandone una il telefono la prende senza fermare la guida e senza
 * togliere la linea, come «Prendila», e si torna alla mappa; toccare quella
 * in uso la rifà da dove si è. «Indietro» non cambia niente. Se non ci sono
 * altre strade (le tappe in mezzo, una sola dal server) lo dice la frase del
 * telefono, che intanto ha rifatto da qui quella di adesso. Finita la guida
 * (arrivati, «Fine» dal telefono) lo schermo se ne va da sé: a metà non resta
 * niente, perché l'elenco e il viaggio stanno sul telefono.
 *
 * Un solo schermo sopra la mappa: dei cinque passi che Android Auto concede
 * ne usa due. I conti stanno in [PercorsiInGuida].
 *
 * In testa, due tasti per il viaggio in corso: le aree di servizio che
 * restano ([SchermoAree]) e le statistiche ([SchermoStatistiche]). Sono gli
 * stessi schermi che si aprono toccando i cartelli verdi e il tasto accanto
 * al tachimetro: qui ci si arriva anche dove la mappa non si tocca (la
 * manopola, le auto più vecchie).
 */
class SchermoPercorsiInGuida(carContext: CarContext) : Screen(carContext), DefaultLifecycleObserver {
    /** L'elenco del telefono; `null` finché non risponde. */
    private var elenco: PercorsiInGuida.Elenco? = null
    private var voci: List<PonteAuto.VoceStrada> = emptyList()

    /** La richiesta in corso: le risposte a quelle di prima non valgono più. */
    private var giro = 0

    /** Una strada toccata, in attesa del telefono: niente secondi tocchi. */
    private var prendendo = false
    private var chiuso = false

    private val controlla: () -> Unit = {
        if (PonteAuto.guida == null && !chiuso) {
            chiuso = true
            finish()
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onCreate(owner: LifecycleOwner) {
        PonteAuto.ascolta(controlla)
        chiedi()
    }

    override fun onDestroy(owner: LifecycleOwner) {
        chiuso = true
        PonteAuto.smetti(controlla)
    }

    private fun chiedi() {
        val mio = ++giro
        elenco = null
        voci = emptyList()
        prendendo = false
        PonteAuto.percorsiInGuida { e, v ->
            if (chiuso || mio != giro) return@percorsiInGuida
            elenco = e
            voci = v
            invalidate()
        }
    }

    private fun prendi(i: Int) {
        val e = elenco ?: return
        val id = e.id ?: return
        if (prendendo || chiuso || i !in voci.indices) return
        prendendo = true
        val nome = voci[i].nome
        val inUso = i == e.inUso
        val mio = giro
        // «Carico» finché il telefono non ha la strada nuova.
        invalidate()
        PonteAuto.prendiPercorso(id, i) { esito ->
            if (chiuso || mio != giro) return@prendiPercorso
            val mossa = PercorsiInGuida.dopo(esito)
            CarToast.makeText(carContext, PercorsiInGuida.frase(mossa, nome, inUso), CarToast.LENGTH_LONG).show()
            when (mossa) {
                PercorsiInGuida.Mossa.TORNA -> {
                    chiuso = true
                    finish()
                }
                PercorsiInGuida.Mossa.RICHIEDI -> {
                    chiedi()
                    invalidate()
                }
                PercorsiInGuida.Mossa.RESTA -> {
                    prendendo = false
                    invalidate()
                }
            }
        }
    }

    /** I tasti in testa: le aree di servizio (se ne restano) e le statistiche. */
    private fun inTesta(): ActionStrip? {
        val c = PonteAuto.cruscotto
        val aree = c.aree.tutte.isNotEmpty()
        val statistiche = c.statistiche != null
        if (!aree && !statistiche) return null
        val striscia = ActionStrip.Builder()
        if (aree) {
            striscia.addAction(
                Action.Builder()
                    .setIcon(CarIcon.Builder(IconCompat.createWithResource(carContext, R.drawable.icona_distributore)).build())
                    .setOnClickListener { screenManager.push(SchermoAree(carContext)) }
                    .build(),
            )
        }
        if (statistiche) {
            striscia.addAction(
                Action.Builder()
                    .setTitle("Statistiche")
                    .setOnClickListener { screenManager.push(SchermoStatistiche(carContext)) }
                    .build(),
            )
        }
        return striscia.build()
    }

    override fun onGetTemplate(): Template {
        val modello = ListTemplate.Builder().setTitle("Percorsi").setHeaderAction(Action.BACK)
        inTesta()?.let { modello.setActionStrip(it) }
        val e = elenco
        if (e == null || prendendo) return modello.setLoading(true).build()
        val lista = ItemList.Builder().setNoItemsMessage(e.messaggio ?: PercorsiInGuida.NESSUNA)
        if (e.conStrade) {
            for ((i, v) in voci.withIndex()) {
                lista.addItem(rigaStrada(v, PercorsiInGuida.nome(v.nome, i == e.inUso)) { prendi(i) })
            }
        }
        return modello.setSingleList(lista.build()).build()
    }
}
