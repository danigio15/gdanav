package it.gdanav.gdanav_app.auto

/*
 * Le prove di [SchedaManovraAuto]: quanto mettere nella scheda della manovra
 * di Android Auto sugli schermi bassi. Un `main` che si ferma al primo conto
 * sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc SchedaManovraAuto.kt SchedaManovraAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.SchedaManovraAutoProvaKt
 */

private var prove = 0

private fun <T> uguale(cosa: String, avuto: T, atteso: T) {
    prove++
    check(avuto == atteso) { "NON VA: $cosa — avuto $avuto, atteso $atteso" }
}

fun main() {
    val s = SchedaManovraAuto
    // Quali schermi sono bassi.
    uguale("800×480 a densità 1: basso", s.basso(480, 1f), true)
    uguale("1920×720 a densità 1,5: basso", s.basso(720, 1.5f), true)
    uguale("1280×720 a densità 1: alto", s.basso(720, 1f), false)
    uguale("1920×1080 a densità 1,5: alto", s.basso(1080, 1.5f), false)
    uguale("superficie non ancora detta: alto", s.basso(0, 1f), false)
    uguale("densità sconosciuta: alto", s.basso(480, 0f), false)

    // Le frasi: sullo schermo basso dalla seconda, quella su una riga.
    val frasi = listOf("Alla rotonda prendi la 2ª uscita in Via delle Prove", "Rotonda, 2ª uscita · Via delle Prove", "2ª uscita")
    uguale("alto: tutte", s.frasi(frasi, basso = false), frasi)
    uguale("basso: dalla corta", s.frasi(frasi, basso = true), frasi.drop(1))
    uguale("basso, una frase sola: resta", s.frasi(listOf("Dritto"), basso = true), listOf("Dritto"))
    uguale("basso, nessuna frase", s.frasi(emptyList(), basso = true), emptyList<String>())

    // Lo svincolo e il «Poi».
    uguale("alto: lo svincolo", s.conSvincolo(false), true)
    uguale("basso: niente svincolo", s.conSvincolo(true), false)
    uguale("alto: il Poi anche con le corsie", s.conPoi(basso = false, conCorsie = true), true)
    uguale("basso: il Poi senza corsie", s.conPoi(basso = true, conCorsie = false), true)
    uguale("basso: niente Poi con le corsie", s.conPoi(basso = true, conCorsie = true), false)

    println("SchedaManovraAuto: $prove conti, tutti giusti")
}
