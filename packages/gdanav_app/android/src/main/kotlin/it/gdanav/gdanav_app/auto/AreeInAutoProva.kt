package it.gdanav.gdanav_app.auto

/**
 * Le prove di [AreeInAuto] e [StatisticheInAuto], senza Android:
 * `kotlinc AreeInAuto.kt StatisticheInAuto.kt AreeInAutoProva.kt -include-runtime -d prova.jar`
 * e `java -cp prova.jar it.gdanav.gdanav_app.auto.AreeInAutoProvaKt`.
 */
private var prove = 0

private fun vero(cosa: String, v: Boolean) {
    prove++
    if (!v) throw AssertionError(cosa)
}

private fun uguale(cosa: String, avuto: Any?, atteso: Any?) = vero("$cosa: avuto «$avuto», atteso «$atteso»", avuto == atteso)

fun main() {
    val elenco = listOf(
        mapOf(
            "nome" to "Colle Est",
            "distanza" to "12 km",
            "servizi" to listOf("ricarica", "parcheggio", "carburante", "ristorante", "bar", "bagni", "market"),
            "carburanti" to "GPL",
        ),
        mapOf("nome" to "Valle Est", "distanza" to "600 m", "servizi" to listOf("parcheggio", "bar", "piscina")),
        mapOf("nome" to "", "distanza" to "40 km"),
        mapOf("nome" to "Senza distanza"),
        "una cosa che non è un'area",
    )
    val aree = AreeInAuto.leggi(elenco, 9, 2)
    uguale("le aree lette", aree.tutte.map { it.nome }, listOf("Colle Est", "Valle Est"))
    uguale("quante restano", aree.rimaste, 9)
    uguale("quante in vista", aree.inVista, 2)
    uguale("i servizi sconosciuti si saltano", aree.tutte[1].servizi, listOf("parcheggio", "bar"))
    uguale("GPL", aree.tutte[0].carburanti, "GPL")

    // Un'app di prima non manda niente; numeri senza senso non rompono.
    uguale("niente", AreeInAuto.leggi(null, null, null), AreeInAuto.Aree())
    uguale("in vista mai più di quante ce ne sono", AreeInAuto.leggi(elenco, 1, 7).inVista, 2)
    uguale("rimaste mai meno di quelle lette", AreeInAuto.leggi(elenco, 1, 0).rimaste, 2)
    uguale("in vista mai sotto zero", AreeInAuto.leggi(elenco, 2, -3).inVista, 0)

    // Quanti cartelli sopra la mappa.
    uguale("due se c'è posto", AreeInAuto.daMostrare(aree, posto = 3, conSosta = false), 2)
    uguale("uno con la sosta", AreeInAuto.daMostrare(aree, posto = 3, conSosta = true), 1)
    uguale("uno se ce ne sta uno", AreeInAuto.daMostrare(aree, posto = 1, conSosta = false), 1)
    uguale("nessuno senza posto", AreeInAuto.daMostrare(aree, posto = -1, conSosta = false), 0)
    uguale("nessuno finché è lontana", AreeInAuto.daMostrare(aree.copy(inVista = 0), posto = 3, conSosta = false), 0)

    uguale("i km in due", AreeInAuto.inDue("12 km"), "12" to "km")
    uguale("i metri in due", AreeInAuto.inDue("600 m"), "600" to "m")
    uguale("senza unità", AreeInAuto.inDue("qui"), "qui" to "")

    uguale("il titolo, una", AreeInAuto.titolo(1), "1 area di servizio rimasta")
    uguale("il titolo, tante", AreeInAuto.titolo(9), "9 aree di servizio rimaste")
    uguale("la riga", AreeInAuto.riga(aree.tutte[0]), "Colle Est · 12 km")
    uguale(
        "i servizi a parole",
        AreeInAuto.servizi(aree.tutte[0]),
        "Ricarica · Carburante (GPL) · Ristorante · Bar · Bagni · Market",
    )
    uguale("solo il bar", AreeInAuto.servizi(aree.tutte[1]), "Bar")
    uguale("l'immagine", AreeInAuto.immagine("bagni"), "cartello-bagni")

    // Le statistiche.
    val dati = mapOf(
        "distanza" to "42 km",
        "resta" to "98 km",
        "durata" to "36 min",
        "massima" to "131 km/h",
        "media" to "96 km/h",
        "consumo" to "7,4 kWh",
        "costi" to listOf(listOf("Pedaggio", "4,10 €"), listOf("Energia", "~2,20 €"), listOf("Totale", "~6,30 €"), listOf("rotta")),
    )
    val s = StatisticheInAuto.leggi(dati)!!
    uguale("i costi letti", s.costi.size, 3)
    uguale(
        "le righe",
        StatisticheInAuto.righe(s, 4),
        listOf(
            "42 km percorsi" to "Ne restano 98 km",
            "In viaggio da 36 min" to "Media 96 km/h · massima 131 km/h",
            "Consumo" to "7,4 kWh",
            "Costi fin qui: ~6,30 €" to "Pedaggio 4,10 € · Energia ~2,20 €",
        ),
    )
    // Tre righe sole: i costi restano, se ne va il consumo.
    uguale(
        "con tre righe",
        StatisticheInAuto.righe(s, 3).map { it.first },
        listOf("42 km percorsi", "In viaggio da 36 min", "Costi fin qui: ~6,30 €"),
    )
    uguale(
        "senza prezzi",
        StatisticheInAuto.righe(s.copy(costi = emptyList()), 4).last(),
        "Costi fin qui" to StatisticheInAuto.SENZA_PREZZI,
    )
    uguale("senza distanza non c'è niente", StatisticheInAuto.leggi(mapOf("durata" to "3 min")), null)
    uguale("un'app di prima", StatisticheInAuto.leggi(null), null)
    val poco = StatisticheInAuto.leggi(mapOf("distanza" to "300 m"))!!
    uguale("appena partiti", StatisticheInAuto.righe(poco, 4).map { it.first }, listOf("300 m percorsi", "Costi fin qui"))

    println("AreeInAuto e StatisticheInAuto: $prove prove passate")
}
