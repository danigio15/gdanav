package it.gdanav.gdanav_app.auto

import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.AUDIO
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.AVANTI
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.CASA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.CENTRA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.CERCA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.FINE
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.MENO
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.MENU
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.MUSICA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.PERCORSI
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.PIU
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.SEGNALA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.SPOSTA
import it.gdanav.gdanav_app.auto.ComandiRapidiAuto.Tasto.VISTA

/*
 * Le prove di [ComandiRapidiAuto]: quali tasti stanno sulla mappa dell'auto,
 * in alto e a lato. Come quelle della disposizione del lettore, un `main`
 * che si ferma al primo conto sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc ComandiRapidiAuto.kt ComandiRapidiAutoProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.ComandiRapidiAutoProvaKt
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
    val disponi = ComandiRapidiAuto::disponi

    // --- senza guida: come prima ---------------------------------------
    uguale("fermi", disponi(false, false, false, false, true, false).inAlto, listOf(CERCA, MENU))
    uguale("fermi, a lato", disponi(false, false, false, false, true, false).sullaMappa, listOf(SPOSTA, PIU, MENO, VISTA))
    uguale("fermi con la casa", disponi(false, false, false, true, true, false).inAlto, listOf(CERCA, CASA, MENU))
    uguale("fermi con la musica in alto", disponi(false, true, true, false, true, false).inAlto, listOf(MUSICA, AVANTI, CERCA, MENU))
    uguale("fermi con la musica e la casa: niente ⏭", disponi(false, true, true, true, true, false).inAlto, listOf(MUSICA, CERCA, CASA, MENU))
    uguale("fermi, mappa spostata", disponi(false, false, false, false, true, true).sullaMappa, listOf(SPOSTA, PIU, MENO, CENTRA))
    vero("fermi: niente Segnala né audio", disponi(false, false, false, true, true, false).let { SEGNALA !in it.inAlto + it.sullaMappa && AUDIO !in it.inAlto + it.sullaMappa })

    vero("fermi: niente «percorsi»", listOf(false, true).all { casa -> disponi(false, false, false, casa, true, false).let { PERCORSI !in it.inAlto + it.sullaMappa } })

    // --- in guida: Segnala, l'audio e «percorsi» fra i comandi rapidi ----
    // «Sul lato sinistro devi mettere il tasto con ricalcola percorso»: a
    // lato, accanto allo zoom, al posto della vista (che resta nel Menu).
    disponi(true, false, false, false, true, false).let { d ->
        uguale("guida: in alto", d.inAlto, listOf(SEGNALA, AUDIO, MENU, FINE))
        uguale("guida: «percorsi» accanto allo zoom", d.sullaMappa, listOf(SPOSTA, PIU, MENO, PERCORSI))
    }
    // Con la casa di GdAHome in alto resta un posto: Segnala («tieni Segnala,
    // sposta l'audio nel Menu»); l'audio si cambia dal Menu.
    disponi(true, false, false, true, true, false).let { d ->
        uguale("guida con la casa: in alto", d.inAlto, listOf(CASA, SEGNALA, MENU, FINE))
        vero("guida con la casa: l'audio nel Menu", AUDIO !in d.inAlto + d.sullaMappa)
        uguale("guida con la casa: «percorsi» accanto allo zoom", d.sullaMappa, listOf(SPOSTA, PIU, MENO, PERCORSI))
    }
    // La mappa spostata: «Centra» non si scalza mai, «percorsi» aspetta.
    uguale("guida con la casa, spostata: Centra", disponi(true, false, false, true, true, true).sullaMappa, listOf(SPOSTA, PIU, MENO, CENTRA))
    uguale("guida, spostata: Centra", disponi(true, false, false, false, true, true).sullaMappa, listOf(SPOSTA, PIU, MENO, CENTRA))
    // ⏯ in alto (le auto senza tocchi): ⏭ e l'audio cedono il posto.
    disponi(true, true, true, false, true, false).let { d ->
        uguale("guida con ⏯: in alto", d.inAlto, listOf(MUSICA, SEGNALA, MENU, FINE))
        uguale("guida con ⏯: «percorsi» a lato", d.sullaMappa, listOf(SPOSTA, PIU, MENO, PERCORSI))
    }
    // ⏯ e la casa: in alto non resta posto, e a lato ce n'è uno solo, di
    // «percorsi»: l'audio e Segnala restano nel Menu.
    disponi(true, true, true, true, true, false).let { d ->
        uguale("guida con ⏯ e la casa: in alto", d.inAlto, listOf(MUSICA, CASA, MENU, FINE))
        uguale("guida con ⏯ e la casa: a lato", d.sullaMappa, listOf(SPOSTA, PIU, MENO, PERCORSI))
    }
    // Senza il modo «sposta» (API 1) a lato c'è un posto in più: ci torna
    // quello che in alto non entra, o la vista.
    uguale("guida, senza sposta: la vista resta", disponi(true, false, false, false, false, false).sullaMappa, listOf(PIU, MENO, PERCORSI, VISTA))
    uguale("guida con la casa, senza sposta", disponi(true, false, false, true, false, false).sullaMappa, listOf(PIU, MENO, PERCORSI, AUDIO))
    uguale("guida con ⏯ e la casa, senza sposta", disponi(true, true, false, true, false, false).sullaMappa, listOf(PIU, MENO, PERCORSI, SEGNALA))
    uguale("guida senza sposta, spostata: «percorsi» e Centra", disponi(true, false, false, true, false, true).sullaMappa, listOf(PIU, MENO, PERCORSI, CENTRA))
    // In guida la lente sta nel Menu.
    for (musica in listOf(false, true)) for (casa in listOf(false, true)) for (libera in listOf(false, true)) {
        val d = disponi(true, musica, true, casa, true, libera)
        val nome = "guida musica=$musica casa=$casa libera=$libera"
        vero("$nome: al più quattro in alto", d.inAlto.size <= ComandiRapidiAuto.MASSIMO)
        vero("$nome: al più quattro a lato", d.sullaMappa.size <= ComandiRapidiAuto.MASSIMO)
        vero("$nome: Menu e Fine sempre", MENU in d.inAlto && FINE in d.inAlto)
        vero("$nome: la casa sempre in alto", !casa || CASA in d.inAlto)
        vero("$nome: ⏯ sempre in alto", !musica || MUSICA in d.inAlto)
        vero("$nome: + e − sempre", PIU in d.sullaMappa && MENO in d.sullaMappa)
        vero("$nome: niente lente", CERCA !in d.inAlto)
        vero("$nome: nessun tasto due volte", (d.inAlto + d.sullaMappa).toSet().size == (d.inAlto + d.sullaMappa).size)
        // Solo con ⏯ e la casa insieme Segnala non ha posto: lì resta nel Menu.
        vero("$nome: Segnala c'è, se non ci sono ⏯ e la casa insieme", (musica && casa) || SEGNALA in d.inAlto)
        // L'audio fra i tasti solo quando in alto ce ne stanno due: senza la casa e senza ⏯.
        vero("$nome: l'audio fra i tasti solo senza la casa e senza ⏯", (AUDIO in d.inAlto + d.sullaMappa) == (!musica && !casa))
        vero("$nome: «percorsi» c'è, se la mappa non è spostata", libera || PERCORSI in d.sullaMappa)
        vero("$nome: «percorsi» mai in alto", PERCORSI !in d.inAlto)
        vero("$nome: «sposta» resta (senza, niente tocchi sulla mappa)", SPOSTA in d.sullaMappa)
        vero("$nome: Centra con la mappa spostata", !libera || CENTRA in d.sullaMappa)
    }

    // --- il giro dell'audio, come il tasto del telefono ------------------
    uguale("voce → avvisi", ComandiRapidiAuto.audioDopo("tutto"), "avvisi")
    uguale("avvisi → muto", ComandiRapidiAuto.audioDopo("avvisi"), "silenzio")
    uguale("muto → voce", ComandiRapidiAuto.audioDopo("silenzio"), "tutto")
    uguale("la frase del muto", ComandiRapidiAuto.frase("silenzio"), "Audio: muto")

    // --- in guida i tasti si nascondono, e tornano a un tocco ----------
    val dieci = ComandiRapidiAuto.IN_VISTA_MS
    vero("in guida, appena toccato: in vista", !ComandiRapidiAuto.nascosti(true, true, 1_000, 1_000 + dieci - 1))
    vero("in guida, passato il tempo: nascosti", ComandiRapidiAuto.nascosti(true, true, 1_000, 1_000 + dieci))
    vero("da fermi: mai nascosti", !ComandiRapidiAuto.nascosti(false, true, 0, 10 * dieci))
    vero("auto senza tocchi: mai nascosti («Fine» deve restare)", !ComandiRapidiAuto.nascosti(true, false, 0, 10 * dieci))
    uguale("nascosti: in alto il solo Menu", ComandiRapidiAuto.ridotta().inAlto, listOf(MENU))
    // Senza striscia a lato Android Auto sposta il Menu a sinistra e stacca la scheda del viaggio dal margine.
    // «sposta» sugli schermi a tocco non si vede: a lato resta sempre «+».
    uguale("nascosti: a lato «sposta» e «+»", ComandiRapidiAuto.ridotta(sposta = true).sullaMappa, listOf(SPOSTA, PIU))
    uguale("nascosti, senza «sposta»: a lato il solo «+»", ComandiRapidiAuto.ridotta(sposta = false).sullaMappa, listOf(PIU))
    vero("nascosti: niente «percorsi» (torna con un tocco)", PERCORSI !in ComandiRapidiAuto.ridotta().sullaMappa)

    println("ComandiRapidiAuto: $prove conti, tutti giusti")
}
