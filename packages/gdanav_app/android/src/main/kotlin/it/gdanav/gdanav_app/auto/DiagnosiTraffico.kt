package it.gdanav.gdanav_app.auto

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Rect
import android.graphics.RectF
import android.util.Log
import org.json.JSONObject
import org.maplibre.android.log.Logger
import org.maplibre.android.log.LoggerDefinition
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.tile.TileOperation
import java.util.concurrent.atomic.AtomicInteger

/**
 * Cosa ha visto del traffico la mappa dell'auto: se lo strato c'è, quanti
 * riquadri di TomTom sono arrivati e quanti no — con l'errore —, quanti
 * tratti di coda c'erano sullo schermo.
 *
 * «Sul telefono il traffico si vede, su Android Auto no.» Il codice dà
 * all'auto lo stesso strato del telefono, con la stessa chiave e la stessa
 * MapLibre: quindi o i riquadri sull'auto non arrivano, e qui si legge
 * l'errore, o arrivano e sullo schermo non c'era niente da disegnare. Lo si
 * legge dal telefono, nella scheda «Android Auto», anche a viaggio finito.
 *
 * Della chiave non si scrive mai niente: dagli errori si toglie.
 */
object DiagnosiTraffico {
    /** La sorgente e gli strati del traffico nello stile (`stile.dart`). */
    const val SORGENTE = "traffico"
    private val STRATI = arrayOf("traffico", "traffico-locale")
    private const val CHIAVE = "diagnosi_traffico"

    @Volatile var strato: Boolean? = null
    private val daRete = AtomicInteger()
    private val arrivati = AtomicInteger()
    private val errori = AtomicInteger()
    @Volatile private var ultimoErrore: String? = null
    @Volatile private var tratti = 0
    @Volatile private var massimo = 0
    @Volatile private var zoom = 0.0
    @Volatile private var quando = 0L
    @Volatile private var inizio = 0L

    /* La scena 3D sull'auto, com'era l'ultima volta che ha detto il suo stato
     * alla regia ([RendererMappa]): «schermo a metà non è centrata», «lo zoom
     * non va». Sull'auto non si vede niente di tutto questo: qui si legge in
     * che processo girava, quanti pixel fa un punto della pagina, quanto era
     * grande la superficie e le aree che Android Auto ha lasciato libere. */
    @Volatile private var scena: String? = null
    private val sceneAperte = AtomicInteger()
    private var preferenze: SharedPreferences? = null
    private var ascoltaLog = false

    /** Una sessione nuova sull'auto: i conti ripartono da zero. */
    fun inizia(context: Context) {
        preferenze = context.applicationContext.getSharedPreferences("gdanav", Context.MODE_PRIVATE)
        strato = null
        daRete.set(0)
        arrivati.set(0)
        errori.set(0)
        ultimoErrore = null
        tratti = 0
        massimo = 0
        zoom = 0.0
        quando = 0L
        scena = null
        sceneAperte.set(0)
        inizio = System.currentTimeMillis()
        DiagnosiCalore.inizia(context)
        ascoltaErrori()
    }

    /** Una scena 3D aperta sull'auto: a ogni cambio di superficie se ne apre una nuova. */
    fun scenaAperta() {
        sceneAperte.incrementAndGet()
    }

    /** Lo stato della scena 3D appena detto alla regia. */
    fun scena3d(
        dove: String,
        scala: Float?,
        densita: Float,
        larghezza: Int,
        altezza: Int,
        visibile: Rect?,
        stabile: Rect?,
        sopra: Double,
        sinistra: Double,
        destra: Double,
        zoom: Double,
        guasto: String?,
    ) {
        fun area(r: Rect?) = if (r == null) JSONObject.NULL else "${r.left},${r.top},${r.right},${r.bottom}"
        scena = runCatching {
            JSONObject().apply {
                put("dove", dove)
                put("scala", scala?.toDouble() ?: JSONObject.NULL)
                put("densita", densita.toDouble())
                put("larghezza", larghezza)
                put("altezza", altezza)
                put("visibile", area(visibile))
                put("stabile", area(stabile))
                // La riga del viaggio: 0 lunga, 1 a mezzo schermo, 2 a un terzo.
                put("scheda", PonteAuto.strettezza)
                put("sopra", sopra)
                put("sinistra", sinistra)
                put("destra", destra)
                put("zoom", zoom)
                put("guasto", guasto ?: JSONObject.NULL)
                put("aperte", sceneAperte.get())
                put("quando", System.currentTimeMillis())
            }.toString()
        }.getOrNull()
    }

    /** Ogni riquadro chiesto, arrivato o sbagliato, di qualunque sorgente: si contano quelli del traffico. */
    fun riquadro(operazione: TileOperation, sorgente: String?) {
        if (sorgente != SORGENTE) return
        when (operazione) {
            TileOperation.RequestedFromNetwork -> daRete.incrementAndGet()
            TileOperation.LoadFromNetwork, TileOperation.LoadFromCache -> arrivati.incrementAndGet()
            TileOperation.Error -> errori.incrementAndGet()
            else -> Unit
        }
    }

    /** Quanti tratti di coda ci sono adesso sullo schermo dell'auto. */
    fun contaTratti(mappa: MapLibreMap, larghezza: Int, altezza: Int) {
        if (larghezza <= 0 || altezza <= 0) return
        val n = try {
            mappa.queryRenderedFeatures(RectF(0f, 0f, larghezza.toFloat(), altezza.toFloat()), *STRATI).size
        } catch (e: Exception) {
            return
        }
        tratti = n
        zoom = mappa.cameraPosition.zoom
        quando = System.currentTimeMillis()
        if (n > massimo) massimo = n
        salva()
    }

    /*
     * Gli errori dei riquadri MapLibre li scrive nel suo registro («Failed to
     * load tile … for source traffico: HTTP status code 403»). Si ascolta il
     * registro, e tutto continua ad andare in logcat come prima.
     */
    private fun ascoltaErrori() {
        if (ascoltaLog) return
        ascoltaLog = true
        Logger.setLoggerDefinition(object : LoggerDefinition {
            override fun v(tag: String?, msg: String?) { Log.v(tag, msg ?: "") }
            override fun v(tag: String?, msg: String?, tr: Throwable?) { Log.v(tag, msg ?: "", tr) }
            override fun d(tag: String?, msg: String?) { Log.d(tag, msg ?: "") }
            override fun d(tag: String?, msg: String?, tr: Throwable?) { Log.d(tag, msg ?: "", tr) }
            override fun i(tag: String?, msg: String?) { Log.i(tag, msg ?: "") }
            override fun i(tag: String?, msg: String?, tr: Throwable?) { Log.i(tag, msg ?: "", tr) }
            override fun w(tag: String?, msg: String?) {
                Log.w(tag, msg ?: "")
                guarda(msg)
            }
            override fun w(tag: String?, msg: String?, tr: Throwable?) {
                Log.w(tag, msg ?: "", tr)
                guarda(msg)
            }
            override fun e(tag: String?, msg: String?) {
                Log.e(tag, msg ?: "")
                guarda(msg)
            }
            override fun e(tag: String?, msg: String?, tr: Throwable?) {
                Log.e(tag, msg ?: "", tr)
                guarda(msg)
            }
        })
    }

    private fun guarda(messaggio: String?) {
        val m = messaggio ?: return
        if (!m.contains("source $SORGENTE") && !m.contains("tomtom", ignoreCase = true)) return
        ultimoErrore = senzaChiave(m).take(240)
        /* Senza rete gli errori dei riquadri arrivano a decine al secondo: una
         * scrittura delle preferenze per ciascuno era una coda di scritture su
         * disco, che Android aspetta sul filo principale quando la sessione
         * cambia stato. L'errore si tiene in memoria, e si scrive al più ogni
         * tanto (e a fine sessione, da `RendererMappa`). */
        val ora = System.currentTimeMillis()
        if (ora - ultimoSalvato < SALVA_AL_PIU_OGNI_MS) return
        ultimoSalvato = ora
        salva()
    }

    @Volatile private var ultimoSalvato = 0L
    private const val SALVA_AL_PIU_OGNI_MS = 10_000L
    private val CHIAVE_IN_CHIARO = Regex("""key=[^&\s"']+""")

    /** Un indirizzo con la chiave dentro diventa un indirizzo senza. */
    fun senzaChiave(testo: String): String = testo.replace(CHIAVE_IN_CHIARO, "key=…")

    fun comeMappa(): Map<String, Any?> {
        val o = if (inizio > 0L) adesso() else letto() ?: return emptyMap()
        val mappa = HashMap<String, Any?>()
        for (k in o.keys()) mappa[k] = o.get(k).takeUnless { it == JSONObject.NULL }
        return mappa
    }

    private fun adesso() = JSONObject().apply {
        put("inizio", inizio)
        put("strato", strato ?: JSONObject.NULL)
        put("richiesti", daRete.get())
        put("arrivati", arrivati.get())
        put("errori", errori.get())
        put("ultimo_errore", ultimoErrore ?: JSONObject.NULL)
        put("tratti", tratti)
        put("massimo", massimo)
        put("zoom", zoom)
        put("quando", quando)
        // Un testo, non un oggetto: così passa dal canale com'è.
        put("scena3d", scena ?: JSONObject.NULL)
        // Il calore del telefono e i fotogrammi veri della scena ([DiagnosiCalore]).
        put("calore", DiagnosiCalore.comeTesto() ?: JSONObject.NULL)
    }

    private fun letto(): JSONObject? = try {
        preferenze?.getString(CHIAVE, null)?.let { JSONObject(it) }
    } catch (e: Exception) {
        null
    }

    /** Anche a processo chiuso, la scheda sul telefono ritrova l'ultimo viaggio. */
    fun salva() {
        if (inizio == 0L) return
        preferenze?.edit()?.putString(CHIAVE, adesso().toString())?.apply()
    }

    /** Per la scheda sul telefono, dopo che il processo è ripartito. */
    fun leggi(context: Context) {
        if (preferenze == null) {
            preferenze = context.applicationContext.getSharedPreferences("gdanav", Context.MODE_PRIVATE)
        }
    }
}
