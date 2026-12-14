package it.gdanav.gdanav_app.auto

import kotlin.math.roundToInt

/**
 * Quanto scaldava il telefono e quanto disegnava la scena 3D sull'auto,
 * nell'ultimo viaggio: i conti, senza Android ([DiagnosiCalore] li riempie).
 *
 * «Il telefono si surriscalda.» Da fuori non si vede né quanto caldo sente
 * Android né quanti fotogrammi fa davvero la scena: qui si tengono, un
 * campione ogni tanto, e si leggono dal telefono nella scheda «Android
 * Auto», anche a viaggio finito.
 */
internal class RegistroCalore {
    /**
     * Un campione: il telefono ([stato] termico di Android da 0 a 6, il
     * [margine] prima della frenata — 1 è la frenata —, la [batteria] in
     * gradi, [carica] come la dice Android: 0 no, 1 presa, 2 USB, 4 senza
     * fili) e la scena negli ultimi [secondi] ([fotogrammi] disegnati,
     * quanti ne [voluti] al secondo, a che [velocita] in m/s, il [livello]
     * di alleggerimento da 0 a 3).
     */
    data class Campione(
        val ora: Long,
        val stato: Int? = null,
        val margine: Double? = null,
        val batteria: Double? = null,
        val carica: Int = 0,
        val livello: Int = 0,
        val telefono: Boolean = false,
        val nascosta: Boolean = false,
        val fotogrammi: Int = 0,
        val secondi: Double = 0.0,
        val voluti: Double? = null,
        val velocita: Double = 0.0,
        val msDisegno: Double? = null,
        val larghezza: Int = 0,
        val altezza: Int = 0,
        val triangoli: Int = 0,
    )

    /** Un pezzo di viaggio ([PEZZO_MS]): il peggio che si è visto. */
    private class Pezzo(val minuto: Int) {
        var stato: Int? = null
        var margine: Double? = null
        var batteria: Double? = null
        var livello = 0
        var fotogrammi = 0
        var secondi = 0.0
    }

    private var inizio = 0L
    private var ultimo: Campione? = null
    private var campioni = 0
    private val secondiAlLivello = DoubleArray(LIVELLI)
    private var secondiInUso = 0.0
    private var secondiNascosta = 0.0
    private var statoMassimo: Int? = null
    private var margineMassimo: Double? = null
    private var batteriaPrima: Double? = null
    private var batteriaMassima: Double? = null
    private var cariche = 0
    private var fotogrammiInMarcia = 0
    private var secondiInMarcia = 0.0
    private var volutiInMarcia = 0.0
    private var secondiCoiVoluti = 0.0
    private var piuLento: Double? = null
    private var fotogrammiDaFermi = 0
    private var secondiDaFermi = 0.0
    private val pezzi = ArrayDeque<Pezzo>()

    val vuoto get() = campioni == 0

    fun campione(c: Campione) {
        // Una finestra che non dice niente (l'orologio della pagina fermo, un salto): fuori.
        if (c.secondi <= 0.0 || c.secondi > FINESTRA_MASSIMA_S || c.fotogrammi < 0) return
        if (campioni == 0) inizio = c.ora
        campioni++
        ultimo = c
        secondiAlLivello[c.livello.coerceIn(0, LIVELLI - 1)] += c.secondi
        if (c.telefono) secondiInUso += c.secondi
        c.stato?.let { statoMassimo = maxOf(statoMassimo ?: it, it) }
        c.margine?.let { margineMassimo = maxOf(margineMassimo ?: it, it) }
        c.batteria?.let {
            if (batteriaPrima == null) batteriaPrima = it
            batteriaMassima = maxOf(batteriaMassima ?: it, it)
        }
        cariche = cariche or c.carica
        val pezzo = pezzoDi(c.ora)
        c.stato?.let { pezzo.stato = maxOf(pezzo.stato ?: it, it) }
        c.margine?.let { pezzo.margine = maxOf(pezzo.margine ?: it, it) }
        c.batteria?.let { pezzo.batteria = maxOf(pezzo.batteria ?: it, it) }
        pezzo.livello = maxOf(pezzo.livello, c.livello.coerceIn(0, LIVELLI - 1))
        // Con un'altra app sullo schermo dell'auto la scena non disegna: non è lenta.
        if (c.nascosta) {
            secondiNascosta += c.secondi
            return
        }
        if (c.velocita >= IN_MARCIA_MS) {
            fotogrammiInMarcia += c.fotogrammi
            secondiInMarcia += c.secondi
            c.voluti?.let {
                volutiInMarcia += it * c.secondi
                secondiCoiVoluti += c.secondi
            }
            val alSecondo = c.fotogrammi / c.secondi
            if (c.secondi >= FINESTRA_MINIMA_S) piuLento = minOf(piuLento ?: alSecondo, alSecondo)
            pezzo.fotogrammi += c.fotogrammi
            pezzo.secondi += c.secondi
        } else {
            fotogrammiDaFermi += c.fotogrammi
            secondiDaFermi += c.secondi
        }
    }

    private fun pezzoDi(ora: Long): Pezzo {
        val minuto = (((ora - inizio).coerceAtLeast(0L) / PEZZO_MS) * (PEZZO_MS / 60_000L)).toInt()
        pezzi.lastOrNull()?.let { if (it.minuto == minuto) return it }
        val nuovo = Pezzo(minuto)
        pezzi.addLast(nuovo)
        while (pezzi.size > PEZZI_MASSIMI) pezzi.removeFirst()
        return nuovo
    }

    /** Tutto, per la scheda sul telefono: numeri, testi e liste soltanto. */
    fun comeMappa(): Map<String, Any?> {
        val u = ultimo ?: return emptyMap()
        return mapOf(
            "inizio" to inizio,
            "quando" to u.ora,
            "campioni" to campioni,
            "stato_massimo" to statoMassimo,
            "stato" to u.stato,
            "margine_massimo" to margineMassimo?.let(::due),
            "margine" to u.margine?.let(::due),
            "batteria_prima" to batteriaPrima?.let(::uno),
            "batteria_massima" to batteriaMassima?.let(::uno),
            "batteria" to u.batteria?.let(::uno),
            "cariche" to cariche,
            "secondi_al_livello" to secondiAlLivello.map { it.roundToInt() },
            "secondi_in_uso" to secondiInUso.roundToInt(),
            "secondi_nascosta" to secondiNascosta.roundToInt(),
            "secondi_in_marcia" to secondiInMarcia.roundToInt(),
            "fps_in_marcia" to media(fotogrammiInMarcia.toDouble(), secondiInMarcia),
            "fps_voluti" to media(volutiInMarcia, secondiCoiVoluti),
            "fps_piu_lento" to piuLento?.let(::uno),
            "secondi_da_fermi" to secondiDaFermi.roundToInt(),
            "fps_da_fermi" to media(fotogrammiDaFermi.toDouble(), secondiDaFermi),
            "ms_disegno" to u.msDisegno?.let(::uno),
            "larghezza" to u.larghezza,
            "altezza" to u.altezza,
            "triangoli" to u.triangoli,
            "pezzi" to pezzi.map {
                mapOf(
                    "minuto" to it.minuto,
                    "stato" to it.stato,
                    "margine" to it.margine?.let(::due),
                    "batteria" to it.batteria?.let(::uno),
                    "livello" to it.livello,
                    "fps" to media(it.fotogrammi.toDouble(), it.secondi),
                )
            },
        )
    }

    private fun media(quanti: Double, secondi: Double): Double? = if (secondi >= FINESTRA_MINIMA_S) uno(quanti / secondi) else null

    internal companion object {
        const val LIVELLI = 4

        /** Sotto, l'auto è ferma o quasi: la scena disegna solo quel che cambia. */
        const val IN_MARCIA_MS = 1.5

        /** Una finestra più corta non dice quanti fotogrammi al secondo. */
        const val FINESTRA_MINIMA_S = 5.0

        /** Una più lunga è un orologio saltato (la pagina sospesa). */
        const val FINESTRA_MASSIMA_S = 120.0

        /** Un pezzo di viaggio nella storia, e quanti se ne tengono (tre ore). */
        const val PEZZO_MS = 5 * 60_000L
        const val PEZZI_MASSIMI = 36

        fun uno(v: Double) = (v * 10).roundToInt() / 10.0
        fun due(v: Double) = (v * 100).roundToInt() / 100.0
    }
}
