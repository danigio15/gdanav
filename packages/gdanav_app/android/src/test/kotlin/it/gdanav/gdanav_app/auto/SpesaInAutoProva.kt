package it.gdanav.gdanav_app.auto

import it.gdanav.gdanav_app.auto.SpesaInAuto.Ricarica

/*
 * Le prove di [SpesaInAuto]: «Quanto hai speso?» sull'auto. Un `main` che si
 * ferma al primo conto sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc SpesaInAuto.kt SpesaInAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.SpesaInAutoProvaKt
 */

private var prove = 0

private fun uguale(cosa: String, atteso: Any?, avuto: Any?) {
    prove++
    check(atteso == avuto) { "NON VA: $cosa\n  atteso: $atteso\n  avuto:  $avuto" }
}

fun main() {
    // Dal telefono.
    val r = SpesaInAuto.leggi(mapOf("i" to 0, "dove" to "Area 60", "kwh" to 32.4, "stima" to 18.0))
    uguale("letta", Ricarica(0, "Area 60", 32.4, 18.0), r)
    uguale("senza stima", null, SpesaInAuto.leggi(mapOf("i" to 1, "dove" to "Area 60", "kwh" to 20))?.stima)
    uguale("niente da chiedere", null, SpesaInAuto.leggi(emptyMap<String, Any?>()))
    uguale("niente da chiedere, null", null, SpesaInAuto.leggi(null))
    uguale("zero kWh non è una ricarica", null, SpesaInAuto.leggi(mapOf("i" to 0, "kwh" to 0)))

    // Cosa si legge sullo schermo.
    uguale(
        "la domanda, con la tariffa",
        "Hai ricaricato 32 kWh a Area 60. Quanto hai speso? Dalla tariffa: circa 18,00 €.",
        SpesaInAuto.domanda(r!!),
    )
    uguale(
        "per strada, senza tariffa",
        "Hai ricaricato 20 kWh. Quanto hai speso?",
        SpesaInAuto.domanda(Ricarica(1, "Ricarica per strada", 19.6, null)),
    )
    uguale("l'importo", "18,50 €", SpesaInAuto.importo(18.5))

    // L'importo scritto o dettato.
    uguale("con la virgola", 18.5, SpesaInAuto.euro("18,50"))
    uguale("col punto", 18.5, SpesaInAuto.euro("18.5"))
    uguale("intero", 18.0, SpesaInAuto.euro("18"))
    uguale("con l'euro", 18.0, SpesaInAuto.euro("18 €"))
    uguale("dettato", 22.4, SpesaInAuto.euro("22,40 euro"))
    uguale("gratis", 0.0, SpesaInAuto.euro("0"))
    uguale("parole", null, SpesaInAuto.euro("diciotto"))
    uguale("vuoto", null, SpesaInAuto.euro("  "))
    uguale("due virgole", null, SpesaInAuto.euro("18,5,0"))
    uguale("negativo", null, SpesaInAuto.euro("-18"))
    uguale("troppo", null, SpesaInAuto.euro("1850"))

    // Quando si apre sopra la mappa.
    val mai = emptySet<String>()
    val chiesta = setOf(SpesaInAuto.chiave(r))
    uguale("da fermi, sopra la mappa", true, SpesaInAuto.daAprire(r, mai, daFermi = true, sopraLaMappa = true))
    uguale("in marcia no", false, SpesaInAuto.daAprire(r, mai, daFermi = false, sopraLaMappa = true))
    uguale("sopra un altro schermo no", false, SpesaInAuto.daAprire(r, mai, daFermi = true, sopraLaMappa = false))
    uguale("una volta sola in viaggio", false, SpesaInAuto.daAprire(r, chiesta, daFermi = true, sopraLaMappa = true))
    uguale(
        "e una all'arrivo, se manca ancora",
        true,
        SpesaInAuto.daAprire(r, chiesta, daFermi = true, sopraLaMappa = true, allArrivo = true),
    )
    uguale(
        "all'arrivo una sola",
        false,
        SpesaInAuto.daAprire(
            r,
            chiesta + SpesaInAuto.chiave(r, allArrivo = true),
            daFermi = true,
            sopraLaMappa = true,
            allArrivo = true,
        ),
    )
    uguale("un'altra ricarica sì", true, SpesaInAuto.daAprire(r.copy(i = 1), chiesta, daFermi = true, sopraLaMappa = true))
    uguale("senza domanda no", false, SpesaInAuto.daAprire(null, mai, daFermi = true, sopraLaMappa = true))

    // Aperta: resta da fermi, se ne va ripartendo o a risposta data.
    uguale("da fermi resta", false, SpesaInAuto.daChiudere(r, r, daFermi = true))
    uguale("ripartiti si chiude", true, SpesaInAuto.daChiudere(r, r, daFermi = false))
    uguale("risposto sul telefono si chiude", true, SpesaInAuto.daChiudere(r, null, daFermi = true))
    uguale("un'altra domanda si chiude", true, SpesaInAuto.daChiudere(r, r.copy(i = 1), daFermi = true))

    println("SpesaInAuto: $prove prove, tutte giuste")
}
