package it.gdanav.gdanav_app.auto

import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/**
 * «Nel calcolo percorso mi deve far scegliere a me l'autogrill per la
 * sosta.» Il piano sceglie da sé dove ricaricare; da «Cambia sosta» sulle
 * strade ([SchermoStrade]) qui si vedono le colonnine lì attorno a cui si
 * arriva — dove sono, quanti kW, se sono libere, con quanta batteria ci si
 * arriva — e toccandone una ci si ferma lì: il telefono ricalcola, e le
 * strade tornano col piano nuovo.
 *
 * Con una sosta sola si aprono subito le sue colonnine; con più soste prima
 * si sceglie quale ([quale] è `null`), poi le sue. I conti stanno in
 * [SosteInAuto]; l'elenco è quello delle strade col numero [id], e se quelle
 * cambiano (un altro viaggio, partiti, il ricalcolo) lo schermo se ne va.
 */
class SchermoSoste(
    carContext: CarContext,
    private val id: String,
    private val quale: Int? = null,
) : Screen(carContext), DefaultLifecycleObserver {
    private var chiuso = false

    private val controlla: () -> Unit = {
        if (!chiuso && (PonteAuto.strade?.id != id || PonteAuto.guida != null)) {
            chiuso = true
            finish()
        }
    }

    init {
        lifecycle.addObserver(this)
    }

    override fun onCreate(owner: LifecycleOwner) {
        PonteAuto.ascolta(controlla)
    }

    override fun onDestroy(owner: LifecycleOwner) {
        chiuso = true
        PonteAuto.smetti(controlla)
    }

    private fun scegli(sosta: SosteInAuto.Sosta, scelta: SosteInAuto.Scelta) {
        if (chiuso) return
        if (!scelta.programmata) {
            PonteAuto.cambiaSosta(id, sosta.id, scelta.id)
            CarToast.makeText(carContext, SosteInAuto.conferma(scelta), CarToast.LENGTH_LONG).show()
        }
        chiuso = true
        finish()
    }

    override fun onGetTemplate(): Template {
        val soste = PonteAuto.strade?.takeIf { it.id == id }?.soste.orEmpty()
        val sosta = SosteInAuto.aperta(soste, quale)
        val lista = ItemList.Builder().setNoItemsMessage(SosteInAuto.NESSUNA)
        if (sosta == null) {
            for ((i, s) in soste.withIndex()) {
                lista.addItem(
                    Row.Builder()
                        .setTitle(SosteInAuto.titoloSosta(s))
                        .addText(SosteInAuto.sottoSosta(s))
                        .setBrowsable(true)
                        .setOnClickListener { screenManager.push(SchermoSoste(carContext, id, i)) }
                        .build(),
                )
            }
            return ListTemplate.Builder()
                .setTitle("Quale sosta cambi?")
                .setHeaderAction(Action.BACK)
                .setSingleList(lista.build())
                .build()
        }
        for (c in sosta.scelte) {
            val riga = Row.Builder().setTitle(c.nome).setOnClickListener { scegli(sosta, c) }
            if (c.riga.isNotEmpty()) riga.addText(c.riga)
            SosteInAuto.arrivo(c)?.let { riga.addText(it) }
            lista.addItem(riga.build())
        }
        return ListTemplate.Builder()
            .setTitle(SosteInAuto.titolo(sosta, soste.size))
            .setHeaderAction(Action.BACK)
            .setSingleList(lista.build())
            .build()
    }
}
