package it.gdanav.gdanav_app.auto

import it.gdanav.gdanav_app.auto.PercorsiInGuida.Mossa

/*
 * Le prove di [PercorsiInGuida]: come lo schermo delle strade in guida legge
 * la risposta del telefono, cosa scrive sulle righe e cosa fa dopo un tocco.
 * Un `main` che si ferma al primo conto sbagliato, col solo compilatore
 * Kotlin:
 *
 *   kotlinc PercorsiInGuida.kt PercorsiInGuidaProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.PercorsiInGuidaProvaKt
 */

private var prove = 0

private fun vero(cosa: String, v: Boolean) {
    prove++
    check(v) { "NON VA: $cosa" }
}

private fun <T> uguale(cosa: String, avuto: T, atteso: T) {
    prove++
    check(avuto == atteso) { "NON VA: $cosa — avuto $avuto, atteso $atteso" }
}

fun main() {
    val leggi = PercorsiInGuida::leggi

    // --- l'elenco del telefono -------------------------------------------
    leggi(mapOf("id" to "percorsi-3", "in_uso" to 1, "voci" to listOf(1, 2, 3)), 3).let { e ->
        uguale("elenco: il numero", e.id, "percorsi-3")
        uguale("elenco: quante", e.quante, 3)
        uguale("elenco: quella in uso", e.inUso, 1)
        uguale("elenco: niente frase", e.messaggio, null)
        vero("elenco: si può toccare", e.conStrade)
    }
    // Nessuna delle strade è quella di adesso.
    uguale("nessuna in uso", leggi(mapOf("id" to "percorsi-1", "in_uso" to -1), 2).inUso, -1)
    uguale("in uso mancante: nessuna", leggi(mapOf("id" to "percorsi-1"), 2).inUso, -1)
    // Un indice fuori dall'elenco non segna la riga sbagliata.
    uguale("in uso oltre l'elenco: nessuna", leggi(mapOf("id" to "percorsi-1", "in_uso" to 5), 3).inUso, -1)
    uguale("in uso come numero con la virgola", leggi(mapOf("id" to "percorsi-1", "in_uso" to 2.0), 3).inUso, 2)
    // Mentre si guida le righe sono al più sei.
    uguale("al più sei righe", leggi(mapOf("id" to "percorsi-1", "in_uso" to 7), 9).quante, PercorsiInGuida.RIGHE)
    uguale("la settima in uso non c'è", leggi(mapOf("id" to "percorsi-1", "in_uso" to 7), 9).inUso, -1)

    // --- niente strade: la frase -----------------------------------------
    leggi(mapOf("voci" to emptyList<Any>(), "in_uso" to -1, "messaggio" to "Con le tappe in mezzo non ci sono altre strade."), 0).let { e ->
        vero("senza strade: niente da toccare", !e.conStrade)
        uguale("senza strade: la frase del telefono", e.messaggio, "Con le tappe in mezzo non ci sono altre strade.")
        uguale("senza strade: nessun numero", e.id, null)
    }
    uguale("senza frase: quella di riserva", leggi(mapOf("voci" to emptyList<Any>()), 0).messaggio, PercorsiInGuida.NESSUNA)
    uguale("frase vuota: quella di riserva", leggi(mapOf("messaggio" to "  "), 0).messaggio, PercorsiInGuida.NESSUNA)
    // Il telefono non risponde (il canale non c'è, o un errore).
    leggi(null, 0).let { e ->
        vero("senza telefono: niente da toccare", !e.conStrade)
        uguale("senza telefono: lo si dice", e.messaggio, PercorsiInGuida.SENZA_TELEFONO)
    }
    uguale("una risposta che non è un elenco", leggi("boh", 0).messaggio, PercorsiInGuida.SENZA_TELEFONO)
    // Un numero senza righe lette non è un elenco, e viceversa.
    vero("numero senza righe: niente da toccare", !leggi(mapOf("id" to "percorsi-1"), 0).conStrade)
    uguale("numero senza righe: la frase", leggi(mapOf("id" to "percorsi-1"), 0).messaggio, PercorsiInGuida.NESSUNA)
    vero("righe senza numero: niente da toccare", !leggi(mapOf("in_uso" to 0), 3).conStrade)
    uguale("righe senza numero: nessuna in uso", leggi(mapOf("in_uso" to 0), 3).inUso, -1)

    // --- le righe ----------------------------------------------------------
    uguale("la riga di quella in uso", PercorsiInGuida.nome("Più rapida", true), "Più rapida · in uso")
    uguale("la riga delle altre", PercorsiInGuida.nome("Più breve", false), "Più breve")

    // --- dopo un tocco -------------------------------------------------------
    uguale("presa: si torna alla mappa", PercorsiInGuida.dopo("presa"), Mossa.TORNA)
    uguale("scaduta: si richiede l'elenco", PercorsiInGuida.dopo("scaduta"), Mossa.RICHIEDI)
    uguale("non calcolata: si resta", PercorsiInGuida.dopo("no"), Mossa.RESTA)
    uguale("senza risposta: si resta", PercorsiInGuida.dopo(null), Mossa.RESTA)
    uguale("una risposta che non si conosce: si resta", PercorsiInGuida.dopo("altro"), Mossa.RESTA)
    uguale("la frase di una strada presa", PercorsiInGuida.frase(Mossa.TORNA, "Risparmia energia", false), "Strada cambiata: risparmia energia")
    uguale("la frase di quella in uso rifatta", PercorsiInGuida.frase(Mossa.TORNA, "Più rapida", true), "Percorso ricalcolato da qui")
    vero("la frase di una strada non presa dice che resta quella di prima", "resti" in PercorsiInGuida.frase(Mossa.RESTA, "Più breve", false))
    vero("la frase dell'elenco scaduto", "richiedo" in PercorsiInGuida.frase(Mossa.RICHIEDI, "Più breve", false))

    println("PercorsiInGuida: $prove conti, tutti giusti")
}
