package it.gdanav.gdanav_app.auto

/*
 * Le prove di [SosteInAuto]: come lo schermo «Cambia sosta» legge le soste
 * del telefono, quale apre e cosa scrive sulle righe. Un `main` che si ferma
 * al primo conto sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc SosteInAuto.kt SosteInAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.SosteInAutoProvaKt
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

private fun scelta(id: String, programmata: Boolean = false, arrivo: Int? = 20) = mapOf(
    "id" to id,
    "nome" to "Area $id",
    "riga" to "Al km 118 · 150 kW",
    "arrivo" to arrivo,
    "programmata" to programmata,
)

fun main() {
    // --- le soste del telefono -------------------------------------------
    val una = SosteInAuto.leggi(
        listOf(
            mapOf(
                "id" to "b",
                "numero" to 1,
                "nome" to "Area b",
                "scelte" to listOf(scelta("a", arrivo = 31), scelta("b", programmata = true), scelta("c", arrivo = 12)),
            ),
        ),
    )
    uguale("una sosta: quante", una.size, 1)
    uguale("una sosta: il numero", una[0].numero, 1)
    uguale("una sosta: le colonnine, in ordine", una[0].scelte.map { it.id }, listOf("a", "b", "c"))
    vero("una sosta: quella del piano è segnata", una[0].scelte[1].programmata)
    uguale("una sosta: la batteria", una[0].scelte[0].arrivo, 31)
    uguale("una sosta: la riga", una[0].scelte[0].riga, "Al km 118 · 150 kW")

    // Niente da leggere, o roba che non è un elenco: nessuna sosta.
    uguale("niente", SosteInAuto.leggi(null), emptyList())
    uguale("non un elenco", SosteInAuto.leggi("soste"), emptyList())
    // Una sosta con la sola colonnina del piano non ha niente da scegliere.
    uguale(
        "senza alternative non si elenca",
        SosteInAuto.leggi(listOf(mapOf("id" to "b", "scelte" to listOf(scelta("b", programmata = true))))),
        emptyList(),
    )
    // Senza numero non si sa quale cambiare: si salta; una colonnina senza
    // numero pure.
    uguale("sosta senza numero", SosteInAuto.leggi(listOf(mapOf("scelte" to listOf(scelta("a"))))), emptyList())
    uguale(
        "colonnina senza numero",
        SosteInAuto.leggi(
            listOf(mapOf("id" to "b", "scelte" to listOf(mapOf("nome" to "x"), scelta("a")))),
        )[0].scelte.map { it.id },
        listOf("a"),
    )

    // --- quale sosta si apre ---------------------------------------------
    val due = una + una[0].copy(id = "z", numero = 2, nome = "Area z")
    uguale("una sola: si apre subito", SosteInAuto.aperta(una, null), una[0])
    uguale("due: prima si sceglie quale", SosteInAuto.aperta(due, null), null)
    uguale("due: la seconda", SosteInAuto.aperta(due, 1)?.id, "z")
    uguale("quella chiesta non c'è più", SosteInAuto.aperta(una, 3), null)

    // --- le righe ----------------------------------------------------------
    uguale("titolo, una sosta", SosteInAuto.titolo(una[0], 1), "Dove ti fermi?")
    uguale("titolo, più soste", SosteInAuto.titolo(due[1], 2), "Sosta 2: dove ti fermi?")
    uguale("la sosta fra più soste", SosteInAuto.titoloSosta(due[1]), "Sosta 2 · Area z")
    uguale("quante attorno", SosteInAuto.sottoSosta(una[0]), "2 altre colonnine lì attorno")
    uguale(
        "una attorno",
        SosteInAuto.sottoSosta(una[0].copy(scelte = una[0].scelte.take(2))),
        "1 altra colonnina lì attorno",
    )
    uguale("l'arrivo", SosteInAuto.arrivo(una[0].scelte[0]), "arrivi col 31%")
    uguale("l'arrivo di quella del piano", SosteInAuto.arrivo(una[0].scelte[1]), "arrivi col 20% · in programma")
    uguale("senza batteria", SosteInAuto.arrivo(una[0].scelte[0].copy(arrivo = null)), null)
    uguale("dopo il tocco", SosteInAuto.conferma(una[0].scelte[2]), "Sosta a Area c: ricalcolo…")

    println("SosteInAuto: $prove prove, tutte bene")
}
