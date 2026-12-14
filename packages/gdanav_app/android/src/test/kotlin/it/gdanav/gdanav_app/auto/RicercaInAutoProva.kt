package it.gdanav.gdanav_app.auto

/*
 * Le prove di [RicercaInAuto]: quando la schermata della ricerca sull'auto si
 * ridisegna, e quando no. Un `main` che si ferma al primo conto sbagliato,
 * col solo compilatore Kotlin:
 *
 *   kotlinc RicercaInAuto.kt RicercaInAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.RicercaInAutoProvaKt
 */

private var prove = 0

private fun <T> uguale(cosa: String, avuto: T, atteso: T) {
    prove++
    check(avuto == atteso) { "NON VA: $cosa — avuto $avuto, atteso $atteso" }
}

private typealias Pagina = RicercaInAuto.Pagina

fun main() {
    // «Non fa scrivere: parte la ricerca e toglie la scritta messa.» Quando
    // la ricerca parte la pagina non si tocca.
    var r = RicercaInAuto<String>()
    r.scrive("v"); r.scrive("vi"); r.scrive("via")
    var p = r.parte("via")
    uguale("alla terza lettera parte la richiesta", p.richiesta, 1)
    uguale("…e la pagina non si ridisegna", p.ridisegna, false)
    uguale("…restano le ultime ricerche", r.pagina, Pagina.RECENTI)
    uguale("i risultati arrivano: adesso si ridisegna", r.arrivati(1, listOf("Via Roma")), true)
    uguale("…coi risultati", r.pagina, Pagina.RISULTATI)
    uguale("…quelli", r.risultati, listOf("Via Roma"))
    uguale("il campo tiene quello che si è scritto", r.scritto, "via")

    // Si continua a scrivere mentre la risposta viaggia: quella vecchia si butta.
    r = RicercaInAuto()
    val prima = r.parte("via").richiesta!!
    r.scrive("via r")
    uguale("risposta per un testo che non c'è più: niente ridisegno", r.arrivati(prima, listOf("Via Roma")), false)
    uguale("…e in pagina non entra", r.pagina, Pagina.RECENTI)
    r.scrive("via ro")
    p = r.parte("via ro")
    uguale("alla pausa parte quella nuova", p.richiesta, prima + 1)
    uguale("…senza ridisegnare", p.ridisegna, false)
    uguale("la nuova arriva e si vede", r.arrivati(p.richiesta!!, listOf("Via Roma, Milano")), true)
    uguale("una risposta vecchia arrivata tardi non conta", r.arrivati(prima, listOf("x")), false)
    uguale("…restano quelli giusti", r.risultati, listOf("Via Roma, Milano"))

    // Due richieste accavallate: vale solo l'ultima.
    r = RicercaInAuto()
    val a = r.parte("corso").richiesta!!
    r.scrive("corso i")
    val b = r.parte("corso i").richiesta!!
    uguale("la prima, superata, non ridisegna", r.arrivati(a, listOf("Corso Como")), false)
    uguale("la seconda sì", r.arrivati(b, listOf("Corso Italia")), true)

    // Coi risultati in pagina, cercando ancora restano quelli di prima.
    r.scrive("corso it")
    p = r.parte("corso it")
    uguale("ricerca nuova coi risultati in pagina: niente ridisegno", p.ridisegna, false)
    uguale("…restano i risultati di prima", r.risultati, listOf("Corso Italia"))
    uguale("risultati uguali a quelli in pagina: niente ridisegno", r.arrivati(p.richiesta!!, listOf("Corso Italia")), false)

    // Lo stesso testo non si cerca due volte (Android Auto può ridire il
    // testo dopo un ridisegno: non deve diventare un giro senza fine).
    p = r.parte("corso it")
    uguale("stesso testo già in pagina: nessuna richiesta", p.richiesta, null)
    uguale("…e nessun ridisegno", p.ridisegna, false)
    p = r.parte(" corso it ")
    uguale("gli spazi attorno non contano", p.richiesta, null)
    r = RicercaInAuto()
    val una = r.parte("piazza").richiesta
    uguale("stesso testo già in viaggio: nessuna seconda richiesta", r.parte("piazza").richiesta, null)
    uguale("…e la prima vale ancora", r.arrivati(una!!, listOf("Piazza Duomo")), true)

    // Cancellando sotto le tre lettere si torna alle ultime ricerche.
    r.scrive("pi")
    p = r.parte("pi")
    uguale("poche lettere: nessuna richiesta", p.richiesta, null)
    uguale("…e si ridisegna, coi recenti", p.ridisegna, true)
    uguale("…pagina dei recenti", r.pagina, Pagina.RECENTI)
    uguale("…senza risultati", r.risultati, emptyList())
    uguale("ancora poche lettere: non si ridisegna di nuovo", r.parte("p").ridisegna, false)
    // Una risposta partita prima di cancellare non rientra.
    r = RicercaInAuto()
    val vecchia = r.parte("viale").richiesta!!
    r.scrive("vi")
    r.parte("vi")
    uguale("risposta partita prima di cancellare: buttata", r.arrivati(vecchia, listOf("Viale Monza")), false)
    uguale("…pagina dei recenti", r.pagina, Pagina.RECENTI)

    // Nessun posto: la pagina dei risultati, vuota (ci va «Nessun posto trovato»).
    r = RicercaInAuto()
    p = r.parte("zzzz")
    uguale("nessun posto: si ridisegna, per dirlo", r.arrivati(p.richiesta!!, emptyList()), true)
    uguale("…pagina dei risultati", r.pagina, Pagina.RISULTATI)
    uguale("…vuota", r.risultati, emptyList())

    // Dopo un «nessun posto», cambiando testo si cerca di nuovo.
    r.scrive("zzz")
    uguale("testo diverso: richiesta nuova", r.parte("zzz").richiesta != null, true)

    println("RicercaInAuto: $prove prove, tutte giuste")
}
