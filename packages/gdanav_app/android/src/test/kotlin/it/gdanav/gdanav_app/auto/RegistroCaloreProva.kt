package it.gdanav.gdanav_app.auto

import it.gdanav.gdanav_app.auto.RegistroCalore.Campione

/*
 * Le prove di [RegistroCalore]: cosa resta, dei campioni di un viaggio, per
 * la scheda «Android Auto» sul telefono. Un `main` che si ferma al primo
 * conto sbagliato, col solo compilatore Kotlin:
 *
 *   kotlinc RegistroCalore.kt RegistroCaloreProva.kt -include-runtime -d prova.jar
 *   java -cp prova.jar it.gdanav.gdanav_app.auto.RegistroCaloreProvaKt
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

private const val T0 = 1_700_000_000_000L

/** Un campione di quindici secondi, al secondo [s] del viaggio. */
private fun c(
    s: Int,
    fotogrammi: Int = 300,
    velocita: Double = 12.0,
    livello: Int = 0,
    stato: Int? = 0,
    margine: Double? = 0.5,
    batteria: Double? = 30.0,
    carica: Int = 0,
    telefono: Boolean = false,
    nascosta: Boolean = false,
    secondi: Double = 15.0,
    voluti: Double? = 24.0,
) = Campione(
    ora = T0 + s * 1000L,
    stato = stato,
    margine = margine,
    batteria = batteria,
    carica = carica,
    livello = livello,
    telefono = telefono,
    nascosta = nascosta,
    fotogrammi = fotogrammi,
    secondi = secondi,
    voluti = voluti,
    velocita = velocita,
    msDisegno = 6.24,
    larghezza = 1600,
    altezza = 900,
    triangoli = 484_000,
)

@Suppress("UNCHECKED_CAST")
private fun pezzi(m: Map<String, Any?>) = m["pezzi"] as List<Map<String, Any?>>

fun main() {
    // --- niente campioni --------------------------------------------------
    RegistroCalore().let { r ->
        vero("vuoto", r.vuoto)
        uguale("vuoto: niente da dire", r.comeMappa(), emptyMap())
    }

    // --- un viaggio: in marcia, fermo, poi caldo ---------------------------
    val r = RegistroCalore()
    // Due minuti in marcia a venti fotogrammi al secondo (ne voleva 24).
    for (i in 0 until 8) r.campione(c(i * 15, fotogrammi = 300))
    // Un minuto fermo al semaforo: un fotogramma al secondo.
    for (i in 8 until 12) r.campione(c(i * 15, fotogrammi = 15, velocita = 0.0, voluti = 15.0))
    // Poi il telefono scalda: stato «moderato», margine 0,91, la scena si alleggerisce di uno.
    for (i in 12 until 16) r.campione(c(i * 15, fotogrammi = 225, livello = 1, stato = 2, margine = 0.91, batteria = 41.26, carica = 4, telefono = i == 12))
    val m = r.comeMappa()
    vero("non più vuoto", !r.vuoto)
    uguale("l'inizio è il primo campione", m["inizio"], T0)
    uguale("l'ultimo campione", m["quando"], T0 + 15 * 15_000L)
    uguale("i campioni", m["campioni"], 16)
    uguale("lo stato più caldo", m["stato_massimo"], 2)
    uguale("lo stato di adesso", m["stato"], 2)
    uguale("il margine più alto", m["margine_massimo"], 0.91)
    uguale("la batteria all'inizio", m["batteria_prima"], 30.0)
    uguale("la batteria più calda, a un decimo", m["batteria_massima"], 41.3)
    uguale("in carica senza fili, a un certo punto", m["cariche"], 4)
    uguale("i secondi a ogni livello", m["secondi_al_livello"], listOf(180, 60, 0, 0))
    uguale("il telefono in uso", m["secondi_in_uso"], 15)
    uguale("in marcia: i secondi", m["secondi_in_marcia"], 180)
    // (8 × 300 + 4 × 225) / 180 = 18,3
    uguale("in marcia: i fotogrammi al secondo", m["fps_in_marcia"], 18.3)
    uguale("in marcia: quanti ne voleva", m["fps_voluti"], 24.0)
    uguale("in marcia: la finestra più lenta", m["fps_piu_lento"], 15.0)
    uguale("da fermi: i secondi", m["secondi_da_fermi"], 60)
    uguale("da fermi: un fotogramma al secondo", m["fps_da_fermi"], 1.0)
    uguale("il disegno, a un decimo", m["ms_disegno"], 6.2)
    uguale("la superficie", m["larghezza"] to m["altezza"], 1600 to 900)
    uguale("i triangoli", m["triangoli"], 484_000)
    uguale("quattro minuti: un pezzo solo", pezzi(m).size, 1)
    pezzi(m)[0].let { p ->
        uguale("pezzo: il minuto", p["minuto"], 0)
        uguale("pezzo: lo stato peggiore", p["stato"], 2)
        uguale("pezzo: il margine peggiore", p["margine"], 0.91)
        uguale("pezzo: la batteria più calda", p["batteria"], 41.3)
        uguale("pezzo: il livello più alto", p["livello"], 1)
        uguale("pezzo: i fotogrammi in marcia", p["fps"], 18.3)
    }

    // --- la storia: un pezzo ogni cinque minuti, non più di tre ore --------
    RegistroCalore().let { s ->
        s.campione(c(0))
        s.campione(c(299))
        s.campione(c(300, livello = 2))
        s.campione(c(1500, livello = 1))
        val p = pezzi(s.comeMappa())
        uguale("storia: i minuti", p.map { it["minuto"] }, listOf(0, 5, 25))
        uguale("storia: i livelli", p.map { it["livello"] }, listOf(0, 2, 1))
        for (i in 0 until 60) s.campione(c(3000 + i * 300))
        val q = pezzi(s.comeMappa())
        uguale("storia: al più trentasei pezzi", q.size, RegistroCalore.PEZZI_MASSIMI)
        uguale("storia: restano gli ultimi", q.last()["minuto"], (3000 + 59 * 300) / 60)
        vero("storia: i primi se ne vanno", (q.first()["minuto"] as Int) > 25)
    }

    // --- quel che non si sa, e le finestre che non dicono niente -----------
    RegistroCalore().let { s ->
        // Un telefono vecchio: niente stato, niente margine, niente batteria.
        s.campione(c(0, stato = null, margine = null, batteria = null, voluti = null))
        val n = s.comeMappa()
        uguale("senza stato", n["stato_massimo"], null)
        uguale("senza margine", n["margine_massimo"], null)
        uguale("senza batteria", n["batteria_massima"], null)
        uguale("senza i voluti non si dice quanti ne voleva", n["fps_voluti"], null)
        uguale("mai fermo: niente fotogrammi da fermi", n["fps_da_fermi"], null)
        // Finestre senza senso: non contano.
        s.campione(c(15, secondi = 0.0))
        s.campione(c(30, secondi = -3.0))
        s.campione(c(45, secondi = 500.0))
        s.campione(c(60, fotogrammi = -1))
        uguale("le finestre senza senso non contano", s.comeMappa()["campioni"], 1)
        // Una finestra corta conta nei secondi, ma non fa «la più lenta».
        s.campione(c(75, fotogrammi = 2, secondi = 2.0))
        uguale("una finestra corta non è la più lenta", s.comeMappa()["fps_piu_lento"], 20.0)
        // Un livello fuori scala si tiene nei limiti.
        s.campione(c(90, livello = 9))
        @Suppress("UNCHECKED_CAST")
        uguale("un livello fuori scala va all'ultimo", (s.comeMappa()["secondi_al_livello"] as List<Int>)[3], 15)
    }

    // --- un'altra app sullo schermo dell'auto: la scena non disegna --------
    RegistroCalore().let { s ->
        for (i in 0 until 4) s.campione(c(i * 15, fotogrammi = 300))
        for (i in 4 until 8) s.campione(c(i * 15, fotogrammi = 0, nascosta = true, stato = 3))
        val n = s.comeMappa()
        uguale("nascosta: i secondi", n["secondi_nascosta"], 60)
        uguale("nascosta: non abbassa i fotogrammi in marcia", n["fps_in_marcia"], 20.0)
        uguale("nascosta: non è la finestra più lenta", n["fps_piu_lento"], 20.0)
        uguale("nascosta: il calore si tiene lo stesso", n["stato_massimo"], 3)
    }

    println("RegistroCalore: $prove conti, tutti giusti")
}
