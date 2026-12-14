package it.gdanav.gdanav_app.auto

/**
 * La ricerca sull'auto, senza Android Auto attorno: cosa si è scritto, cosa
 * c'è in pagina, e quando la pagina va ridisegnata. [SchermoCerca] ne fa la
 * schermata; qui ci sono i conti, provati a parte ([RicercaInAutoProva]).
 *
 * Dal campo, due volte: «non si riesce più a fare il cerca: dopo tre lettere
 * va in ricerca», e poi ancora «non fa scrivere: parte la ricerca e toglie la
 * scritta messa». Android Auto tiene lui il campo, e ogni volta che la
 * schermata si ridisegna lo può rimettere a posto a modo suo: quando cambia
 * forma (la rotella al posto dell'elenco) lo svuota. La regola allora è
 * ridisegnare il meno possibile, e mai mentre si scrive:
 *
 *  - quando la ricerca **parte** non si ridisegna niente: resta quello che
 *    c'era (le ultime ricerche, o i risultati di prima). Niente rotella: la
 *    schermata è sempre un elenco;
 *  - si ridisegna solo quando **arrivano** i risultati, e solo se sono per
 *    il testo che c'è nel campo in quel momento: se intanto si è scritto
 *    ancora, quei risultati si buttano e arriveranno quelli giusti;
 *  - risultati uguali a quelli in pagina non ridisegnano, e lo stesso testo
 *    non si cerca due volte di fila.
 */
class RicercaInAuto<L> {
    /** Cosa c'è in pagina. */
    enum class Pagina { RECENTI, RISULTATI }

    /** Cosa fare dopo [parte]: la richiesta da mandare (o nessuna) e se ridisegnare. */
    data class Passo(val richiesta: Int?, val ridisegna: Boolean)

    /** Quello che c'è nel campo, lettera per lettera. */
    var scritto = ""
        private set

    var pagina = Pagina.RECENTI
        private set

    var risultati: List<L> = emptyList()
        private set

    /** Il testo dei [risultati] in pagina. */
    private var risultatiDi: String? = null

    /** La richiesta in viaggio, e il suo testo. */
    private var ultima = 0
    private var inViaggio: String? = null

    /** Una lettera in più o in meno: si ricorda e basta. */
    fun scrive(testo: String) {
        scritto = testo
    }

    /** La pausa è finita (o si è premuto Cerca): si cerca [testo]. */
    fun parte(testo: String): Passo {
        scritto = testo
        val pulito = testo.trim()
        if (pulito.length < MINIMO) {
            // Poche lettere: la richiesta in viaggio non serve più, e si
            // torna alle ultime ricerche (se in pagina c'era altro).
            ultima++
            inViaggio = null
            val cambia = pagina != Pagina.RECENTI
            pagina = Pagina.RECENTI
            risultati = emptyList()
            risultatiDi = null
            return Passo(null, cambia)
        }
        // Lo stesso testo già in pagina, o già chiesto: niente da fare.
        if (pulito == inViaggio || (inViaggio == null && pagina == Pagina.RISULTATI && pulito == risultatiDi)) {
            return Passo(null, false)
        }
        inViaggio = pulito
        return Passo(++ultima, false)
    }

    /** I [trovati] della [richiesta]: `true` se la pagina va ridisegnata. */
    fun arrivati(richiesta: Int, trovati: List<L>): Boolean {
        if (richiesta != ultima) return false
        val testo = inViaggio ?: return false
        inViaggio = null
        // Intanto si è scritto ancora: questi non sono per il campo di adesso.
        if (scritto.trim() != testo) return false
        val cambia = pagina != Pagina.RISULTATI || risultati != trovati
        pagina = Pagina.RISULTATI
        risultati = trovati
        risultatiDi = testo
        return cambia
    }

    companion object {
        /** Sotto queste lettere non si cerca. */
        const val MINIMO = 3
    }
}
