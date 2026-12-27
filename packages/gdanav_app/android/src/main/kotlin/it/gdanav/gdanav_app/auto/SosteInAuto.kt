package it.gdanav.gdanav_app.auto

/**
 * I conti e le frasi di [SchermoSoste], senza Android: come si leggono le
 * soste che manda il telefono, quale si apre, cosa si scrive sulle righe.
 * Si provano da soli ([SosteInAutoProva]).
 */
object SosteInAuto {
    /** Una colonnina fra cui scegliere al posto di una sosta del piano. */
    data class Scelta(
        val id: String,
        val nome: String,
        /** «Al km 118 · 150 kW · 2 libere su 4», già scritta dal telefono. */
        val riga: String,
        /** Con quanta batteria ci si arriva, in %. */
        val arrivo: Int?,
        /** È quella che il piano ha già scelto. */
        val programmata: Boolean,
    )

    /**
     * Una sosta del piano con le colonnine lì attorno a cui si arriva: «nel
     * calcolo percorso mi deve far scegliere a me l'autogrill per la sosta».
     */
    data class Sosta(val id: String, val numero: Int, val nome: String, val scelte: List<Scelta>)

    const val NESSUNA = "Qui attorno non ci sono altre colonnine a cui arrivi."

    /**
     * Le soste come le manda il telefono (`soste` delle strade). Una sosta
     * senza numero o senza almeno un'alternativa non si elenca: non c'è
     * niente da scegliere.
     */
    fun leggi(soste: Any?): List<Sosta> = (soste as? List<*>).orEmpty().mapNotNull { s ->
        val x = s as? Map<*, *> ?: return@mapNotNull null
        val id = x["id"] as? String ?: return@mapNotNull null
        val scelte = (x["scelte"] as? List<*>).orEmpty().mapNotNull scelta@{ c ->
            val y = c as? Map<*, *> ?: return@scelta null
            val idScelta = y["id"] as? String ?: return@scelta null
            Scelta(
                id = idScelta,
                nome = y["nome"] as? String ?: "Colonnina",
                riga = y["riga"] as? String ?: "",
                arrivo = (y["arrivo"] as? Number)?.toInt(),
                programmata = y["programmata"] == true,
            )
        }
        if (scelte.none { !it.programmata }) {
            null
        } else {
            Sosta(id, (x["numero"] as? Number)?.toInt() ?: 1, x["nome"] as? String ?: "Sosta", scelte)
        }
    }

    /**
     * La sosta di cui mostrare le colonnine: quella chiesta ([quale]); senza
     * numero, l'unica che c'è. `null` se prima bisogna scegliere fra più
     * soste, o se quella chiesta non c'è più.
     */
    fun aperta(soste: List<Sosta>, quale: Int?): Sosta? = when {
        quale != null -> soste.getOrNull(quale)
        soste.size == 1 -> soste[0]
        else -> null
    }

    /** In testa all'elenco: con più soste dice quale. */
    fun titolo(sosta: Sosta, quante: Int): String =
        if (quante > 1) "Sosta ${sosta.numero}: dove ti fermi?" else "Dove ti fermi?"

    fun titoloSosta(sosta: Sosta): String = "Sosta ${sosta.numero} · ${sosta.nome}"

    /** Sotto il nome della sosta, fra più soste: quante colonnine ha attorno. */
    fun sottoSosta(sosta: Sosta): String {
        val altre = sosta.scelte.count { !it.programmata }
        return if (altre == 1) "1 altra colonnina lì attorno" else "$altre altre colonnine lì attorno"
    }

    /** La seconda riga di una colonnina: la batteria all'arrivo, e se è quella del piano. */
    fun arrivo(scelta: Scelta): String? {
        val pezzi = listOfNotNull(
            scelta.arrivo?.let { "arrivi col $it%" },
            if (scelta.programmata) "in programma" else null,
        )
        return pezzi.joinToString(" · ").ifEmpty { null }
    }

    /** La frase dopo il tocco, mentre il telefono ricalcola. */
    fun conferma(scelta: Scelta): String = "Sosta a ${scelta.nome}: ricalcolo…"
}
