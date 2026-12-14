package it.gdanav.gdanav_app.auto

/**
 * Le strade fra cui scegliere in guida: i conti di `SchermoPercorsiInGuida`,
 * senza niente di Android, così si provano da soli
 * (`android/src/test/kotlin/.../auto/PercorsiInGuidaProva.kt`).
 *
 * Dal campo, con la foto dei tasti: «sul lato sinistro devi mettere il tasto
 * con ricalcola percorso e mostrare i vari percorsi veloci breve energy
 * saver». Il tasto «percorsi» chiede al telefono le strade da dove si è; il
 * telefono risponde con l'elenco (o con una frase, se non ce ne sono), e una
 * strada toccata la prende senza fermare la guida. Qui: come si legge la
 * risposta, cosa c'è scritto sulle righe, e cosa fa lo schermo dopo un tocco.
 */
object PercorsiInGuida {
    /** Quante righe Android Auto concede a un elenco mentre si guida. */
    const val RIGHE = 6

    /**
     * Quello che il telefono ha risposto: l'[id] dell'elenco (i tocchi
     * valgono per quello), quante strade, quale è quella che si sta già
     * facendo ([inUso], -1 se nessuna), e la frase da mostrare quando non ce
     * ne sono.
     */
    data class Elenco(val id: String?, val quante: Int, val inUso: Int, val messaggio: String?) {
        /** C'è qualcosa da toccare. */
        val conStrade get() = id != null && quante > 0
    }

    /**
     * La risposta del telefono a «percorsi_in_guida». [righe]: quante strade
     * si sono lette davvero (al più [RIGHE]). Senza risposta, o senza
     * strade, resta la frase: quella del telefono, o [NESSUNA].
     */
    fun leggi(risposta: Any?, righe: Int): Elenco {
        val m = risposta as? Map<*, *>
        val id = m?.get("id") as? String
        val quante = if (id == null) 0 else righe.coerceIn(0, RIGHE)
        val inUso = (m?.get("in_uso") as? Number)?.toInt() ?: -1
        val frase = (m?.get("messaggio") as? String)?.takeIf { it.isNotBlank() }
        return Elenco(
            id = id.takeIf { quante > 0 },
            quante = quante,
            inUso = if (inUso in 0 until quante) inUso else -1,
            messaggio = if (quante > 0) null else frase ?: if (m == null) SENZA_TELEFONO else NESSUNA,
        )
    }

    const val NESSUNA = "Per questo viaggio non ci sono altre strade. Resti su quella di adesso."
    const val SENZA_TELEFONO = "Il telefono non risponde: resti sulla strada di adesso."

    /** Il nome sulla riga: quella che si sta facendo lo dice. */
    fun nome(nome: String, inUso: Boolean) = if (inUso) "$nome · in uso" else nome

    /** Cosa fa lo schermo dopo la risposta a un tocco. */
    enum class Mossa {
        /** Presa: si torna alla mappa. */
        TORNA,

        /** L'elenco non valeva più: lo si richiede. */
        RICHIEDI,

        /** Non si è potuta calcolare: l'elenco resta, la strada pure. */
        RESTA,
    }

    fun dopo(esito: String?): Mossa = when (esito) {
        "presa" -> Mossa.TORNA
        "scaduta" -> Mossa.RICHIEDI
        else -> Mossa.RESTA
    }

    /** La frase breve dopo un tocco sulla strada [nome]. */
    fun frase(mossa: Mossa, nome: String, inUso: Boolean): String = when (mossa) {
        Mossa.TORNA -> if (inUso) "Percorso ricalcolato da qui" else "Strada cambiata: ${nome.replaceFirstChar { it.lowercase() }}"
        Mossa.RICHIEDI -> "Le strade sono cambiate: le richiedo"
        Mossa.RESTA -> "Non riesco a cambiare strada adesso: resti su quella di prima"
    }
}
