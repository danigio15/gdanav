package it.gdanav.gdanav_app.auto

/*
 * Le prove di [ArrivoInAuto]: quando si apre sull'auto il riepilogo
 * dell'arrivo con «Fine». Un `main` che si ferma al primo conto sbagliato,
 * col solo compilatore Kotlin:
 *
 *   kotlinc ArrivoInAuto.kt ArrivoInAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.ArrivoInAutoProvaKt
 */

private var prove = 0

private fun vero(cosa: String, v: Boolean) {
    prove++
    check(v) { "sbagliato: $cosa" }
}

/** Un giro dello schermo: apre? e cosa resta segnato. */
private fun giro(arrivo: String?, segnato: String?, inGuida: Boolean): Pair<Boolean, String?> =
    ArrivoInAuto.daAprire(arrivo, segnato, inGuida) to ArrivoInAuto.mostrato(arrivo, segnato, inGuida)

fun main() {
    // «Non si toglie l'arrivo»: il riepilogo arriva con la guida ancora lì...
    var (apre, segnato) = giro("Sei arrivato", null, inGuida = true)
    vero("con la guida ancora lì non si apre", !apre)
    vero("e non si segna come aperto", segnato == null)
    // ...e un attimo dopo la guida finisce: adesso si apre, una volta.
    giro("Sei arrivato", segnato, inGuida = false).let { (a, s) -> apre = a; segnato = s }
    vero("a guida finita si apre", apre)
    vero("e si segna", segnato == "Sei arrivato")
    giro("Sei arrivato", segnato, inGuida = false).let { (a, s) -> apre = a; segnato = s }
    vero("non si riapre a ogni giro", !apre)
    // Il riepilogo che cambia (il prezzo di una ricarica) si rifà da sé: non se ne apre un altro.
    giro("Sei arrivato · 4,20 €", segnato, inGuida = false).let { (a, s) -> apre = a; segnato = s }
    vero("un riepilogo rifatto non apre un'altra schermata", !apre)
    // «Fine» (o una meta nuova): via il riepilogo, e il prossimo arrivo si apre di nuovo.
    giro(null, segnato, inGuida = false).let { (a, s) -> apre = a; segnato = s }
    vero("senza riepilogo niente da aprire", !apre && segnato == null)
    giro("Sei arrivato di nuovo", segnato, inGuida = false).let { (a, _) -> apre = a }
    vero("il prossimo arrivo si apre", apre)
    println("ArrivoInAuto: $prove prove, tutte giuste")
}
