package it.gdanav.gdanav_app.auto

import kotlin.math.roundToInt

/**
 * La riga dell'auto nella scheda dell'arrivo di Android Auto, sotto tempo,
 * ora e km (`TravelEstimate.setTripText`), nelle sue varianti: dalla più
 * lunga alla più corta, con gli stessi dati in tutte.
 *
 * Dal campo, con la foto, due volte: «schermo diviso a metà con la parte
 * grande il quadrato dei dati di viaggio continua ad essere tagliato» —
 * «41% · 169 km · arrivo 38% · 21° · 1,0…». La riga sta su una riga sola, e
 * quello che non ci sta Android Auto lo taglia coi puntini. La larghezza
 * della scheda la sa solo Android Auto: noi diamo tutte le varianti
 * ([varianti]), e lui mostra la prima che ci sta; e la prima la sceglie
 * [strettezza] dallo spazio che ha la mappa, per le auto che delle varianti
 * prendono solo la prima.
 *
 * Qui niente Android: solo testo e colori, per provarlo senza l'auto.
 * `GuidaAuto.testoDelViaggio` ne fa il `CarText` coi colori dell'auto.
 */
object RigaDelViaggioAuto {
    enum class Colore { ROSSO, VERDE, AMBRA }

    /** Un pezzo di testo, col suo colore se ne ha uno. */
    data class Tratto(val testo: String, val colore: Colore? = null)

    /**
     * La prossima area di servizio dove l'auto trova la sua energia: il
     * [simbolo] («⛽», «⛽ GPL», «⚡»), il [nome] e la [distanza] («12 km»).
     * Dal campo: «l'indicazione del prossimo autogrill devi metterla nelle
     * info viaggio». Nella riga lunga in fondo, col nome; nelle corte senza
     * nome, subito dopo la batteria, perché i puntini non la portino via.
     */
    data class Area(val simbolo: String, val nome: String, val distanza: String)

    /** La mappa ha tutto lo schermo, o quasi: la riga lunga, con le parole. */
    const val LARGA = 0

    /** A mezzo schermo: «🔋 41% → 38%», il pedaggio senza la parola. */
    const val STRETTA = 1

    /** A un terzo: senza i simboli, e poi senza gli spazi. */
    const val STRETTISSIMA = 2

    /** Quante varianti ci sono, dalla [LARGA] alla più corta di tutte. */
    private const val VARIANTI = 4

    /** Sotto questa larghezza (in punti) la mappa è a mezzo schermo. */
    const val LARGHEZZA_STRETTA_DP = 1000f

    /** Sotto questa, a un terzo dello schermo. */
    const val LARGHEZZA_STRETTISSIMA_DP = 600f

    /**
     * Larga meno di due volte l'altezza: non è lo schermo intero di un'auto
     * larga (1920×720 è 2,7; 1280×720 è 1,8, e lì la scheda è stretta lo
     * stesso: la riga corta dice le stesse cose).
     */
    const val PROPORZIONE_STRETTA = 2.0f

    /**
     * Quanto è stretta la mappa, da [LARGA] a [STRETTISSIMA].
     *
     * [larghezzaPx] e [altezzaPx] sono la superficie che Android Auto dà alla
     * mappa; [stabilePx] la larghezza della sua area stabile, se l'ha già
     * detta. Si guardava solo la superficie: ma a schermo diviso la
     * superficie può restare quella di tutto lo schermo, con l'altra app
     * sopra («con lo schermo diviso la navigazione si nasconde sotto l'altro
     * pezzo di schermo», vedi `RendererMappa.areaPerIlCentro`), e allora la
     * mappa sembrava larga e la riga restava quella lunga, tagliata. L'area
     * stabile toglie proprio l'altra app (le schede no): è lei che dice
     * quanto è larga la mappa.
     */
    fun strettezza(larghezzaPx: Int, altezzaPx: Int, densita: Float, stabilePx: Int? = null): Int {
        val px = stabilePx?.takeIf { it in 1..larghezzaPx } ?: larghezzaPx
        if (px <= 0 || densita <= 0f) return LARGA
        val dp = px / densita
        return when {
            dp < LARGHEZZA_STRETTISSIMA_DP -> STRETTISSIMA
            dp < LARGHEZZA_STRETTA_DP -> STRETTA
            altezzaPx > 0 && px.toFloat() / altezzaPx < PROPORZIONE_STRETTA -> STRETTA
            else -> LARGA
        }
    }

    /**
     * Le varianti della riga, dalla più lunga che serve a [strettezza] alla
     * più corta; vuota se non c'è niente da dire.
     *
     * - larga: «9 min + 5 min di traffico · 🔋 41% · arrivo 38% · 155 km · ☀ 21° · ~1,05 € pedaggio · ⛽ Colle Est 12 km»
     * - stretta: «🔋 41% → 38% · 155 km · ⛽ area a 12 km · ☀ 21° · ~1,05 €»
     * - più stretta: «41%→38% · 155 km · ⛽ area 12 km · 21° · ~1,05 €»
     * - la più corta: «41%→38% 155km ⛽12km 21° ~1,05€»
     *
     * [pedaggioLungo] è quello della scheda («~1,05 € pedaggio»),
     * [pedaggioBreve] quello della barra («~1,05 €»).
     *
     * [trafficoMin]: i minuti in più per il traffico che resta davanti;
     * [restantiMin] il tempo che resta, traffico compreso (quello grande della
     * scheda). In testa alla riga i due pezzi del tempo: «9 min + 5 min di
     * traffico». «Sono nel traffico e non mi indica quanti minuti sono in più
     * del traffico», e poi: «devo capire quanto è solo il traffico, quindi
     * deve uscire tempo reale + minuti traffico». Il tempo grande diventava
     * rosso, ma non diceva quanto era coda; ora si legge il viaggio senza
     * coda e la coda a parte. I minuti del traffico arancio fino a nove,
     * rossi da dieci, come il tempo; nelle varianti strette «9 + 5 min».
     */
    fun varianti(
        batteria: Double?,
        stimata: Boolean,
        autonomiaKm: Double?,
        arrivo: Double?,
        meteoEmoji: String?,
        temperatura: Double?,
        pedaggioLungo: String?,
        pedaggioBreve: String?,
        strettezza: Int = LARGA,
        trafficoMin: Int = 0,
        restantiMin: Int? = null,
        area: Area? = null,
    ): List<List<Tratto>> {
        val tutte = (0 until VARIANTI).map {
            variante(
                it, batteria, stimata, autonomiaKm, arrivo, meteoEmoji, temperatura, pedaggioLungo, pedaggioBreve,
                trafficoMin, restantiMin, area,
            )
        }
        if (tutte.all { it.isEmpty() }) return emptyList()
        val dalla = strettezza.coerceIn(LARGA, VARIANTI - 1)
        // Due varianti uguali (niente batteria, niente pedaggio…) una volta sola.
        return tutte.drop(dalla).filter { it.isNotEmpty() }.distinctBy { testo(it) }
    }

    /** Il testo di una variante, senza colori. */
    fun testo(tratti: List<Tratto>): String = tratti.joinToString("") { it.testo }

    private fun variante(
        n: Int,
        batteria: Double?,
        stimata: Boolean,
        autonomiaKm: Double?,
        arrivo: Double?,
        meteoEmoji: String?,
        temperatura: Double?,
        pedaggioLungo: String?,
        pedaggioBreve: String?,
        trafficoMin: Int = 0,
        restantiMin: Int? = null,
        area: Area? = null,
    ): List<Tratto> {
        val conParole = n == 0
        val conSimboli = n <= 1
        val compatta = n >= 3
        // Lo spazio che non va a capo dentro un pezzo, se l'auto va a capo:
        // si va a capo solo fra un pezzo e l'altro.
        val spazio = if (compatta) "" else NBSP
        val fra = if (compatta) " " else " · "
        val freccia = if (conSimboli) "$NBSP→$NBSP" else "→"
        val tratti = mutableListOf<Tratto>()
        fun pezzo(vararg t: Tratto) {
            if (tratti.isNotEmpty()) tratti += Tratto(fra)
            tratti += t
        }
        if (trafficoMin >= 1) {
            val colore = if (trafficoMin >= 10) Colore.ROSSO else Colore.AMBRA
            fun durata(m: Int, conMin: Boolean = true): String {
                val ore = m / 60
                val minuti = (m % 60).toString().padStart(2, '0')
                return when {
                    ore > 0 -> "$ore${spazio}h$spazio$minuti"
                    conMin -> "$m${spazio}min"
                    else -> "$m"
                }
            }
            // Il viaggio senza la coda: il tempo che resta meno i minuti del
            // traffico. Senza il tempo, solo i minuti in più.
            val senza = restantiMin?.let { (it - trafficoMin).coerceAtLeast(0) }
            val piu = if (compatta) "+" else "$NBSP+$NBSP"
            val coda = if (conParole) "${durata(trafficoMin)}${NBSP}di${NBSP}traffico" else durata(trafficoMin)
            if (senza == null) {
                pezzo(Tratto("+$coda", colore))
            } else {
                // Stretta: «9 + 5 min»; i minuti una volta sola quando sono minuti tutti e due.
                val soloMinuti = !conParole && senza < 60 && trafficoMin < 60
                pezzo(Tratto(durata(senza, conMin = !soloMinuti) + piu), Tratto(if (soloMinuti) durata(trafficoMin) else coda, colore))
            }
        }
        val circa = if (stimata) "~" else ""
        batteria?.let { b ->
            val pila = if (conSimboli) "🔋$NBSP" else ""
            val ora = Tratto("$pila$circa${b.roundToInt()}%", if (b < 20) Colore.ROSSO else null)
            val dopo = arrivo?.let { Tratto("${it.roundToInt()}%", if (it < 10) Colore.ROSSO else Colore.VERDE) }
            if (dopo != null && !conParole) pezzo(ora, Tratto(freccia), dopo) else pezzo(ora)
            // I km dopo l'arrivo: sono quelli che resteranno all'arrivo
            // («cambia i km auto con quelli attuali in quelli all'arrivo»).
            if (dopo != null && conParole) pezzo(Tratto("arrivo$NBSP"), dopo)
            autonomiaKm?.let { pezzo(Tratto("$circa${it.roundToInt()}${spazio}km")) }
        }
        // La prossima area di servizio: col nome nella riga lunga, in fondo,
        // «⛽ GPL Colle Est 12 km»; nelle altre il simbolo, «area» e i km,
        // subito dopo la batteria. Lì la scheda è stretta e Android Auto
        // taglia la coda coi puntini: si perdono il meteo e il pedaggio, non
        // l'area, che è stata chiesta apposta.
        //
        // Dal campo, con la foto della scheda: «che significa il flash? non si
        // capisce nulla». «⚡ 36 km» da solo non dice se è una sosta da fare,
        // una colonnina o i km che restano: senza il nome ci vuole la parola,
        // «⚡ area a 36 km». Solo nella più corta di tutte resta «⚡36km».
        fun prossimaArea() = area?.let { a ->
            val testo = when {
                conParole -> "${a.simbolo}${a.nome.takeIf { it.isNotBlank() }?.let { " $it" } ?: ""} ${a.distanza}"
                compatta -> "${a.simbolo} ${a.distanza}"
                conSimboli -> "${a.simbolo} area a ${a.distanza}"
                else -> "${a.simbolo} area ${a.distanza}"
            }
            pezzo(Tratto(if (compatta) testo.replace(" ", "").replace(NBSP, "") else testo.replace(" ", NBSP)))
        }
        if (!conParole) prossimaArea()
        temperatura?.let { m ->
            val sole = meteoEmoji?.takeIf { conSimboli && it.isNotEmpty() }?.let { "$it$NBSP" } ?: ""
            pezzo(Tratto("$sole${m.roundToInt()}°"))
        }
        val costo = if (conParole) pedaggioLungo else pedaggioBreve ?: pedaggioLungo?.let(::pedaggioCorto)
        if (!costo.isNullOrEmpty()) {
            // Come gli altri pezzi, dentro non si va a capo: «Con pedaggio»
            // spezzato lasciava «Con» in fondo alla riga e «pedaggio» sotto,
            // dove la scheda non arriva.
            val scritto = when {
                compatta -> costo.replace(" ", "").replace(NBSP, "")
                conParole -> costo
                else -> costo.replace(" ", NBSP)
            }
            pezzo(Tratto(scritto, Colore.AMBRA))
        }
        if (conParole) prossimaArea()
        return tratti
    }

    /**
     * Il pedaggio per le righe corte, quando l'auto non ha detto il suo breve:
     * «~1,05 € pedaggio» → «~1,05 €». Senza prezzo la riga lunga dice «Con
     * pedaggio» o «Con vignetta»: lì togliere « pedaggio» lasciava un «Con»
     * arancione da solo, che non vuol dire niente (dal campo, con la foto:
     * «⚡ 36 km · Con»). Resta la parola: «pedaggio», «vignetta».
     */
    fun pedaggioCorto(lungo: String): String =
        if (lungo.startsWith("Con ")) lungo.removePrefix("Con ") else lungo.removeSuffix(" pedaggio")

    /**
     * Lo spazio che non va a capo: «Guarda il meteo», il sole restava in
     * fondo a una riga e i gradi andavano sotto. Dentro un pezzo (il sole e
     * i gradi, «arrivo» e la percentuale, i km) non si va a capo; si va a
     * capo solo fra un pezzo e l'altro, dove c'è il «·».
     */
    const val NBSP = " "
}
