package it.gdanav.gdanav_app.auto

import it.gdanav.gdanav_app.auto.RigaDelViaggioAuto.Area
import it.gdanav.gdanav_app.auto.RigaDelViaggioAuto.LARGA
import it.gdanav.gdanav_app.auto.RigaDelViaggioAuto.NBSP
import it.gdanav.gdanav_app.auto.RigaDelViaggioAuto.STRETTA

/*
 * Le prove di [RigaDelViaggioAuto]: la riga della scheda dell'arrivo, con la
 * prossima area di servizio in fondo. Un `main` che si ferma al primo conto
 * sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc RigaDelViaggioAuto.kt RigaDelViaggioAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.RigaDelViaggioAutoProvaKt
 */

private var prove = 0

private fun uguale(cosa: String, atteso: Any?, avuto: Any?) {
    prove++
    check(atteso == avuto) { "NON VA: $cosa\n  atteso: $atteso\n  avuto:  $avuto" }
}

private fun righe(area: Area?, batteria: Double? = 41.0, strettezza: Int = LARGA) = RigaDelViaggioAuto.varianti(
    batteria = batteria,
    stimata = false,
    autonomiaKm = if (batteria == null) null else 155.0,
    arrivo = if (batteria == null) null else 38.0,
    meteoEmoji = "☀",
    temperatura = 21.0,
    pedaggioLungo = "~1,05 € pedaggio",
    pedaggioBreve = "~1,05 €",
    strettezza = strettezza,
    area = area,
).map { RigaDelViaggioAuto.testo(it).replace(NBSP, " ") }

fun main() {
    // «Se ho auto elettrica mi devi dire le colonnine»: la presa, col nome
    // nella riga lunga; nelle corte subito dopo la batteria, perché la coda
    // tagliata coi puntini porti via il meteo e il pedaggio, non l'area.
    val elettrica = righe(Area("⚡", "Colle Est", "12 km"))
    uguale("elettrica, larga", "🔋 41% · arrivo 38% · 155 km · ☀ 21° · ~1,05 € pedaggio · ⚡ Colle Est 12 km", elettrica[0])
    uguale("elettrica, stretta", "🔋 41% → 38% · 155 km · ⚡ 12 km · ☀ 21° · ~1,05 €", elettrica[1])
    uguale("elettrica, più stretta", "41%→38% · 155 km · ⚡ 12 km · 21° · ~1,05 €", elettrica[2])
    uguale("elettrica, la più corta", "41%→38% 155km ⚡12km 21° ~1,05€", elettrica[3])

    // A GPL: la pompa col GPL, e niente batteria.
    val gpl = righe(Area("⛽ GPL", "Colle Est", "12 km"), batteria = null)
    uguale("GPL, larga", "☀ 21° · ~1,05 € pedaggio · ⛽ GPL Colle Est 12 km", gpl[0])
    uguale("GPL, stretta", "⛽ GPL 12 km · ☀ 21° · ~1,05 €", gpl[1])
    uguale("GPL, la più corta", "⛽GPL12km 21° ~1,05€", gpl.last())

    // Dentro un pezzo non si va a capo: il simbolo, il nome e i km stanno insieme.
    val lunga = RigaDelViaggioAuto.testo(
        RigaDelViaggioAuto.varianti(null, false, null, null, null, null, null, null, area = Area("⛽", "Colle Est", "12 km"))[0],
    )
    uguale("niente a capo dentro l'area", "⛽${NBSP}Colle${NBSP}Est${NBSP}12${NBSP}km", lunga)

    // Senza area la riga è quella di prima.
    uguale("senza area", "🔋 41% → 38% · 155 km · ☀ 21° · ~1,05 €", righe(null, strettezza = STRETTA)[0])

    // Le varianti per il render.
    if (System.getenv("STAMPA") != null) (elettrica + listOf("") + gpl).forEach(::println)
    println("RigaDelViaggioAuto: $prove prove, tutte giuste")
}
