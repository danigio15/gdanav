package it.gdanav.gdanav_app.auto

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.location.Location
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import it.gdanav.gdanav_app.musica.LettoreDiCasa
import it.gdanav.gdanav_app.musica.LettoreTelefono
import java.util.concurrent.CopyOnWriteArrayList

/**
 * Quello che il telefono sa e lo schermo dell'auto mostra. L'app Flutter lo
 * aggiorna sul canale `gdanav/schermo_auto`; l'auto manda indietro batteria e
 * autonomia sul canale `gdanav/auto`, e «fine» quando si ferma la guida e la
 * posizione del suo GPS su quello dello schermo.
 */
object PonteAuto {
    /** La prossima manovra e il viaggio, mentre si guida. */
    data class Guida(
        val tipo: Int,
        val distanzaM: Double,
        val strada: String,
        val istruzione: String,
        val restantiM: Double,
        val restantiS: Long,
        val arrivoMs: Long,
        val destinazione: String,
        val uscita: String = "",
        val verso: String = "",
        val rotonda: Int? = null,
        /** Di quanto si gira nella rotonda, in senso antiorario (90 a destra, 180 dritto, 270 a sinistra). */
        val rotondaAngolo: Int? = null,
        val corsie: List<CorsiaAuto> = emptyList(),
        val dopoTipo: Int? = null,
        val dopoStrada: String = "",
        /** L'uscita della rotonda dopo, per il tipo giusto della manovra. */
        val dopoRotonda: Int? = null,
        val dopoRotondaAngolo: Int? = null,
        /** Le frasi della manovra dalla più lunga alla più corta (`frasiManovra` dell'app). */
        val frasi: List<String> = emptyList(),
        /** Le frasi del «poi», dalla più lunga: «Poi a destra · Via Roma», «Poi». */
        val dopoFrasi: List<String> = emptyList(),
        /** La vista dello svincolo da mostrare, se pronta (vedi [svincoli]). */
        val svincolo: Int? = null,
        /** Il pedaggio che resta, per la scheda dell'arrivo: «~12,40 € pedaggio». */
        val pedaggio: String? = null,
        /** Che strada si fa, dal percorso (la velocità prevista del tratto), per lo zoom. */
        val stradaKmh: Double? = null,
        /** Quanti minuti del tempo che resta sono traffico: colora il tempo (0: niente). */
        val trafficoMin: Int = 0,
        /** La striscia del traffico di lato, come sul telefono (vuota: niente code). */
        val striscia: List<CodaInStriscia> = emptyList(),
        /** Il viaggio va oltre la cima della striscia: in cima niente bandiera. */
        val strisciaTagliata: Boolean = false,
        /** Dove si è sulla striscia, da 0 (in fondo) a 1 (la meta): il viaggio fatto fin qui. */
        val strisciaQui: Float = 0f,
    )

    /** Una coda sulla striscia: da 0 (in fondo) a 1 (la cima), coi minuti e «12 km» o «ci sei». */
    data class CodaInStriscia(val da: Float, val a: Float, val livello: Int, val minuti: Int, val sotto: String)

    /** Una corsia prima dello svincolo: le frecce, se è giusta, quale seguire. */
    data class CorsiaAuto(val direzioni: List<String>, val giusta: Boolean, val consigliata: String?)

    @Volatile var stileChiaro: String? = null
    @Volatile var stileScuro: String? = null

    /** Gli stili della vista immersiva: strade in metri, corsie, edifici sopra il percorso. */
    @Volatile var stileChiaroImmersiva: String? = null
    @Volatile var stileScuroImmersiva: String? = null

    /** I GeoJSON delle sorgenti dello stile, come li usa la mappa del telefono. */
    @Volatile var sorgenti: Map<String, String> = emptyMap()

    /** Dove sei: centro della mappa, e la rotta in gradi. */
    @Volatile var qui: DoubleArray? = null
    @Volatile var rotta: Double = 0.0

    /** La rotta del segnaposto (la mappa guarda un po' avanti) e la sua immagine. */
    @Volatile var rottaIo: Double = 0.0

    /** La velocità lungo la strada, in m/s: fra due posizioni la mappa porta avanti l'auto da sola (`RendererMappa`). */
    @Volatile var velocita: Double = 0.0

    /**
     * In guida, il pezzo di percorso attorno all'auto (a coppie lat, lon) e
     * dove ci sta l'auto, in metri dal suo inizio: la freccia scorre sopra,
     * e agli svincoli e nelle rotonde non esce di strada ([MotoAuto]).
     */
    @Volatile var pista: DoubleArray? = null
    @Volatile var pistaQui: Double = 0.0
    @Volatile var icona: String = "freccia"
    @Volatile var guida: Guida? = null

    /** Un posto da scegliere in auto: Casa, Lavoro, un preferito, un recente o un risultato. */
    data class Luogo(
        val etichetta: String,
        val nome: String,
        val descrizione: String,
        val lat: Double,
        val lon: Double,
        val tipo: String,
        /** Un viaggio pianificato: si parte con le sue tappe, non solo verso la meta. */
        val viaggio: String? = null,
    ) {
        fun comeMappa(): Map<String, Any> =
            mapOf("nome" to nome, "descrizione" to descrizione, "lat" to lat, "lon" to lon) +
                (viaggio?.let { mapOf("viaggio" to it) } ?: emptyMap())
    }

    @Volatile var luoghi: List<Luogo> = emptyList()

    fun casa(): Luogo? = luoghi.firstOrNull { it.tipo == "casa" }
    fun lavoro(): Luogo? = luoghi.firstOrNull { it.tipo == "lavoro" }

    /** Sopra la mappa: batteria, velocità e limite, arrivo, sosta, meteo. */
    data class Cruscotto(
        /** Auto termica: niente batteria né colonnine. */
        val elettrica: Boolean = true,
        /** Termica plug-in: distributori e anche colonnine. */
        val plugin: Boolean = false,
        val batteria: Double? = null,
        /** Fra due letture la batteria è una stima: si scrive «~21%». */
        val batteriaStimata: Boolean = false,
        val autonomiaKm: Double? = null,
        /** L'autonomia la dice l'auto (non una stima). */
        val autonomiaAuto: Boolean = false,
        val velocita: Double? = null,
        val limite: Int? = null,
        val arrivoBatteria: Double? = null,
        /** I km di autonomia che resteranno all'arrivo (la riga del viaggio). */
        val autonomiaArrivoKm: Double? = null,
        val sostaNome: String? = null,
        val sostaKm: Double? = null,
        val sostaBatteria: Double? = null,
        /**
         * In autostrada, senza una sosta di ricarica davanti: la prossima
         * area di servizio, già scritta («Area di servizio Colle Est · 12 km · ⛽ ⚡ ☕»).
         */
        val areaTesto: String? = null,
        /**
         * La prossima area di servizio dove l'auto trova la sua energia, per
         * la riga del viaggio: il simbolo («⛽», «⛽ GPL», «⚡»), il nome e
         * quanto manca («12 km»).
         */
        val area: RigaDelViaggioAuto.Area? = null,
        val meteoTemperatura: Double? = null,
        val meteoEmoji: String? = null,
        val meteoDove: String? = null,
        /** Il pedaggio che resta, breve: «~12,40 €». */
        val pedaggio: String? = null,
        /** Le aree di servizio che restano sul percorso: i cartelli verdi e l'elenco. */
        val aree: AreeInAuto.Aree = AreeInAuto.Aree(),
        /** Le statistiche del viaggio fin qui; `null` senza una guida. */
        val statistiche: StatisticheInAuto.Statistiche? = null,
    )

    @Volatile var cruscotto = Cruscotto()

    /** La segnalazione che si avvicina, e quella appena passata. */
    data class Avviso(
        val titolo: String? = null,
        val tipo: String? = null,
        /** La seconda riga, quando non è «tra 300 m»: la ZTL («Il percorso la evita»). */
        val testo: String? = null,
        val metri: Double? = null,
        val limite: Int? = null,
        val ancoraId: String? = null,
        val ancoraTesto: String? = null,
    )

    @Volatile var avviso = Avviso()

    /**
     * La strada a risparmio (o più rapida) proposta dal telefono: il titolo,
     * «−1,8 kWh · +4 min · arrivi con il 31%», e l'id per la risposta.
     * Senza id, nessuna.
     */
    data class Strada(val id: String? = null, val titolo: String? = null, val testo: String? = null)

    @Volatile var strada = Strada()

    /**
     * L'auto mostra gli avvisi di Android Auto (API 5): la strada proposta va
     * lì, coi due tasti, e non nel pannello sulla mappa.
     */
    @Volatile var conAvvisi = false

    /**
     * La strada proposta sta coi tasti in alto e il testo nel pannello sulla
     * mappa: sulle auto senza avvisi, e quando sullo schermo c'è un avviso
     * che conta di più (un urgente di casa) e il suo non può uscire. Lo dice
     * [SchermoNavigazione] a ogni novità.
     */
    @Volatile var stradaNeiTasti = false

    /**
     * L'auto scrive un testo accanto ai km che restano (API 5,
     * `TravelEstimate.setTripText`): in guida batteria, km, batteria
     * all'arrivo, meteo e pedaggio vanno lì, e non nella barra sulla mappa.
     */
    @Volatile var pedaggioNellaStima = false

    /**
     * Quanto spazio ha la mappa in larghezza, da [RigaDelViaggioAuto.LARGA]
     * a [RigaDelViaggioAuto.STRETTISSIMA] (mezzo schermo, un terzo, accanto
     * a un'altra app): la riga del viaggio si accorcia
     * ([GuidaAuto.testoDelViaggio]). Lo dice [RendererMappa] dalla superficie
     * e dall'area stabile che Android Auto gli dà.
     */
    @Volatile var strettezza = RigaDelViaggioAuto.LARGA

    /**
     * Lo schermo dell'auto è basso ([SchedaManovraAuto.basso]): la scheda
     * della manovra si fa più piccola. Lo dice [RendererMappa] dalla
     * superficie.
     */
    @Volatile var schermoBasso = false

    /** Le opzioni del percorso e la voce, per il menu. */
    @Volatile var opzioni: Map<String, Any?> = emptyMap()

    /** Le viste degli svincoli, disegnate dall'app: le ultime, per manovra. */
    @Volatile var svincoli: Map<Int, Bitmap> = emptyMap()

    /** Le icone delle segnalazioni, disegnate dall'app. */
    @Volatile var immagini: Map<String, Bitmap> = emptyMap()

    /** Cosa dire quando non si guida: «Calcolo il percorso…», o cosa non va. */
    @Volatile var messaggio: String? = null

    /**
     * Il riepilogo dell'arrivo: «Sei arrivato a …» e le sue righe (durata e
     * distanza, consumo, ricariche, costo). Lo mostra [SchermoRiepilogoArrivo]; `null`
     * in viaggio, e dopo «Fine».
     */
    /** Una delle strade fra cui scegliere prima di partire, come la carta del telefono. */
    data class VoceStrada(
        val nome: String,
        val eco: Boolean,
        val durataS: Long,
        val metri: Double,
        val via: String,
        val km: String,
        val arrivo: Int?,
        val consumo: String?,
        val risparmio: String?,
        val pedaggio: String?,
        val paga: Boolean,
        val traffico: String?,
    )

    /**
     * Le strade del viaggio calcolato, prima di partire ([SchermoStrade]):
     * «quando c'è il calcolo percorso questo non esce su Android Auto».
     * [id] cambia con un viaggio nuovo: le risposte valgono per quello.
     */
    data class Strade(
        val id: String,
        val meta: String,
        val scelta: Int,
        val voci: List<VoceStrada>,
        val soste: List<SosteInAuto.Sosta> = emptyList(),
    )

    @Volatile var strade: Strade? = null

    data class Arrivo(val titolo: String, val righe: List<Pair<String, String>>)

    @Volatile var arrivo: Arrivo? = null

    /**
     * Manca la batteria (nessuna auto elettrica, o la batteria non si sa): il
     * telefono propone l'auto termica. [primaria]: senza auto elettrica è la
     * proposta principale. Senza id, nessuna proposta.
     */
    data class Termica(val id: String? = null, val titolo: String? = null, val primaria: Boolean = false)

    @Volatile var termica = Termica()

    /**
     * La ricarica fatta in viaggio di cui il telefono chiede la spesa
     * («Quanto hai speso?», [SchermoSpesa]); `null`, niente da chiedere.
     */
    @Volatile var ricarica: SpesaInAuto.Ricarica? = null

    /** Un tasto sotto un avviso di casa: [id] torna al telefono. */
    data class TastoCasa(val id: String, val etichetta: String, val principale: Boolean)

    /**
     * L'avviso di casa in vista (dentro GdAHome: la lavatrice, l'antifurto,
     * il fumo), come lo manda `lib/auto/avvisi_di_casa_in_auto.dart`. Al più
     * due tasti, già scelti dal telefono. [secondi] `null`: resta finché non
     * lo si chiude (gli urgenti). [conferma]: è la domanda «Sì / No» di un
     * tasto che fa qualcosa da lontano.
     */
    data class AvvisoCasa(
        val id: String,
        val titolo: String,
        val testo: String,
        val urgente: Boolean,
        val secondi: Int?,
        val conferma: Boolean,
        val icona: Bitmap?,
        val tasti: List<TastoCasa>,
    )

    @Volatile var avvisoCasa: AvvisoCasa? = null

    /** GdANav Premium: l'app lo dice, l'auto lo ricorda anche a telefono spento. */
    private var preferenze: SharedPreferences? = null

    fun premium(context: Context): Boolean =
        context.getSharedPreferences("gdanav", Context.MODE_PRIVATE).getBoolean("premium", false)

    /**
     * Se in auto si guida. Di solito è Premium; dentro GdAHome, senza una casa
     * abbinata, si guida base. Un'app di prima non lo dice, e allora vale
     * Premium come sempre.
     */
    fun guidaInAuto(context: Context): Boolean {
        val scritte = context.getSharedPreferences("gdanav", Context.MODE_PRIVATE)
        return if (scritte.contains("guida_in_auto")) {
            scritte.getBoolean("guida_in_auto", false)
        } else {
            scritte.getBoolean("premium", false)
        }
    }

    /** Se l'app ha già detto almeno una volta com'è messo il Premium. */
    fun premiumNoto(context: Context): Boolean =
        context.getSharedPreferences("gdanav", Context.MODE_PRIVATE).contains("premium")

    /** Premium si compra nell'app che ospita GdANav (GdAHome), non in GdANav. */
    fun premiumOspite(context: Context): Boolean =
        context.getSharedPreferences("gdanav", Context.MODE_PRIVATE).getBoolean("premium_ospite", false)

    /** Questa versione è troppo vecchia: serve un aggiornamento (e intanto niente Premium). */
    fun aggiorna(context: Context): Boolean =
        context.getSharedPreferences("gdanav", Context.MODE_PRIVATE).getBoolean("aggiorna", false)

    private val principale = Handler(Looper.getMainLooper())
    private val ascoltatori = CopyOnWriteArrayList<() -> Unit>()
    private var canale: MethodChannel? = null
    private var sinkEnergia: EventChannel.EventSink? = null
    private var ultimaEnergia: Map<String, Any?>? = null

    fun ascolta(f: () -> Unit) = ascoltatori.add(f)

    fun smetti(f: () -> Unit) = ascoltatori.remove(f)

    /** Per la notifica di navigazione. */
    private var contesto: Context? = null
    private var ultimaNotifica = 0L

    fun collega(messenger: BinaryMessenger, context: Context) {
        contesto = context.applicationContext
        preferenze = context.applicationContext.getSharedPreferences("gdanav", Context.MODE_PRIVATE)
        canale = MethodChannel(messenger, "gdanav/schermo_auto").also { c ->
            c.setMethodCallHandler { call, risultato ->
                // Il telefono, partendo, chiede se lo schermo dell'auto è
                // acceso: l'`in_auto` mandato prima che ascoltasse può essersi
                // perso.
                if (call.method == "chiedi_in_auto") {
                    risultato.success(inAutoAdesso)
                    return@setMethodCallHandler
                }
                gestisci(call)
                risultato.success(null)
            }
        }
        EventChannel(messenger, "gdanav/auto").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sinkEnergia = events
                if (ultimaEnergia != null || ultimaVelocita != null) mandaAuto()
            }

            override fun onCancel(arguments: Any?) {
                sinkEnergia = null
            }
        })
    }

    private fun gestisci(call: MethodCall) {
        // Il JavaScript per la scena 3D va dritto a lei: arriva a raffica (una
        // posizione al secondo, le immagini all'inizio) e non cambia niente
        // di quello che gli schermi mostrano.
        if (call.method == "web3d") {
            call.argument<String>("js")?.let { js -> scena3d?.invoke(js) }
            return
        }
        when (call.method) {
            "web3d_vuoi" -> vuole3d = call.argument<Boolean>("si") == true
            "web3d_no" -> if (lontana3dInUso || SystemClock.elapsedRealtime() - lontana3dChiusaMs < DOPO_LA_LONTANA_MS) {
                // Lo dice la pagina nel suo processo (o l'ha detto un attimo
                // prima che si chiudesse): non ci si arrende, si prova quella
                // dentro l'app. Il telefono deve dimenticare il suo «non va».
                lontana3dNonVa = true
                lontana3dChiusaMs = 0L
                canale?.invokeMethod("riprova3d", null)
            } else {
                nonVa3d = true
            }
            "stili" -> {
                stileChiaro = call.argument("chiaro")
                stileScuro = call.argument("scuro")
                stileChiaroImmersiva = call.argument("chiaro_immersiva")
                stileScuroImmersiva = call.argument("scuro_immersiva")
            }
            "sorgenti" -> {
                val nuove = HashMap(sorgenti)
                call.argument<Map<String, String>>("dati")?.let { nuove.putAll(it) }
                sorgenti = nuove
            }
            "posizione" -> {
                val lat = call.argument<Double>("lat")
                val lon = call.argument<Double>("lon")
                qui = if (lat != null && lon != null) doubleArrayOf(lat, lon) else null
                rotta = call.argument<Double>("rotta") ?: 0.0
                rottaIo = call.argument<Double>("rotta_io") ?: rotta
                velocita = numero(call, "velocita_ms") ?: 0.0
                pista = (call.argument<List<Any?>>("pista"))
                    ?.let { l -> DoubleArray(l.size) { (l[it] as? Number)?.toDouble() ?: Double.NaN } }
                    ?.takeIf { a -> a.size >= 4 && a.size % 2 == 0 && a.none { it.isNaN() } }
                pistaQui = numero(call, "pista_qui") ?: 0.0
                call.argument<String>("icona")?.let { icona = it }
            }
            "luoghi" -> {
                luoghi = (call.argument<List<Map<String, Any?>>>("elenco") ?: emptyList()).mapNotNull(::luogo)
            }
            "ricarica" -> ricarica = SpesaInAuto.leggi(call.arguments)
            "arrivo" -> {
                val titolo = call.argument<String>("titolo")
                arrivo = titolo?.let {
                    Arrivo(
                        it,
                        (call.argument<List<List<String>>>("righe") ?: emptyList())
                            .filter { r -> r.size == 2 }
                            .map { r -> r[0] to r[1] },
                    )
                }
            }
            "strade" -> strade = (call.arguments as? Map<*, *>)?.let { m ->
                val id = m["id"] as? String ?: return@let null
                val voci = vociStrade(m["voci"])
                if (voci.isEmpty()) {
                    null
                } else {
                    Strade(
                        id,
                        m["meta"] as? String ?: "",
                        (m["scelta"] as? Number)?.toInt() ?: 0,
                        voci,
                        SosteInAuto.leggi(m["soste"]),
                    )
                }
            }
            "messaggio" -> {
                messaggio = call.argument<String>("testo")
                termica = Termica(
                    id = call.argument<String>("termica"),
                    titolo = call.argument<String>("termica_titolo"),
                    primaria = call.argument<Boolean>("termica_primaria") == true,
                )
            }
            "cruscotto" -> cruscotto = Cruscotto(
                elettrica = call.argument<Boolean>("elettrica") != false,
                plugin = call.argument<Boolean>("plugin") == true,
                batteria = numero(call, "batteria"),
                batteriaStimata = call.argument<Boolean>("batteria_stimata") == true,
                autonomiaKm = numero(call, "autonomia_km"),
                autonomiaAuto = call.argument<Boolean>("autonomia_auto") == true,
                velocita = numero(call, "velocita"),
                limite = numero(call, "limite")?.toInt(),
                arrivoBatteria = numero(call, "arrivo_batteria"),
                autonomiaArrivoKm = numero(call, "autonomia_arrivo_km"),
                sostaNome = call.argument<String>("sosta_nome"),
                sostaKm = numero(call, "sosta_km"),
                sostaBatteria = numero(call, "sosta_batteria"),
                areaTesto = call.argument<String>("area_testo"),
                area = call.argument<String>("area_distanza")?.let { d ->
                    RigaDelViaggioAuto.Area(
                        simbolo = call.argument<String>("area_simbolo") ?: "⛽",
                        nome = call.argument<String>("area_nome") ?: "",
                        distanza = d,
                    )
                },
                meteoTemperatura = numero(call, "meteo_temperatura"),
                meteoEmoji = call.argument<String>("meteo_emoji"),
                meteoDove = call.argument<String>("meteo_dove"),
                pedaggio = call.argument<String>("pedaggio"),
                aree = AreeInAuto.leggi(
                    call.argument<Any?>("aree"),
                    call.argument<Any?>("aree_rimaste"),
                    call.argument<Any?>("aree_cartelli"),
                ),
                statistiche = StatisticheInAuto.leggi(call.argument<Any?>("statistiche")),
            )
            "avviso" -> avviso = Avviso(
                titolo = call.argument<String>("titolo"),
                tipo = call.argument<String>("tipo"),
                testo = call.argument<String>("testo"),
                metri = numero(call, "metri"),
                limite = numero(call, "limite")?.toInt(),
                ancoraId = call.argument<String>("ancora_id"),
                ancoraTesto = call.argument<String>("ancora_testo"),
            )
            "avviso_casa" -> {
                val m = call.arguments as? Map<*, *>
                val id = m?.get("id") as? String
                avvisoCasa = if (m == null || id == null) {
                    null
                } else {
                    val png = m["icona"] as? ByteArray
                    AvvisoCasa(
                        id = id,
                        titolo = m["titolo"] as? String ?: "",
                        testo = m["testo"] as? String ?: "",
                        urgente = m["urgente"] == true,
                        secondi = (m["secondi"] as? Number)?.toInt(),
                        conferma = m["conferma"] == true,
                        icona = png?.let { BitmapFactory.decodeByteArray(it, 0, it.size) },
                        tasti = (m["tasti"] as? List<*>).orEmpty().mapNotNull { t ->
                            val x = t as? Map<*, *> ?: return@mapNotNull null
                            val tid = x["id"] as? String ?: return@mapNotNull null
                            TastoCasa(tid, x["etichetta"] as? String ?: tid, x["principale"] == true)
                        }.take(2),
                    )
                }
            }
            "strada" -> strada = Strada(
                id = call.argument<String>("id"),
                titolo = call.argument<String>("titolo"),
                testo = call.argument<String>("testo"),
            )
            "opzioni" -> opzioni = (call.arguments as? Map<*, *>)?.entries?.associate { "${it.key}" to it.value } ?: emptyMap()
            /* Le immagini si decodificano fuori dal filo principale: la vista
             * dello svincolo è un PNG di 960×380, le icone sono un centinaio,
             * e il filo principale è quello che risponde ad Android Auto.
             * Pronte, tornano qui e avvisano gli schermi. */
            "svincolo" -> {
                val id = numero(call, "id")?.toInt()
                val png = call.argument<ByteArray>("png")
                if (id != null && png != null) {
                    RendererMappa.lavoro.execute {
                        val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size) ?: return@execute
                        principale.post {
                            svincoli = svincoli.entries.toList().takeLast(2).associate { it.key to it.value } + (id to bitmap)
                            avvisa()
                        }
                    }
                }
            }
            "immagini" -> {
                val png = call.argument<Map<String, ByteArray>>("png") ?: emptyMap()
                RendererMappa.lavoro.execute {
                    val lette = HashMap<String, Bitmap>()
                    png.forEach { (nome, byte) ->
                        BitmapFactory.decodeByteArray(byte, 0, byte.size)?.let { lette[nome] = it }
                    }
                    principale.post {
                        immagini = HashMap(immagini).apply { putAll(lette) }
                        avvisa()
                    }
                }
            }
            "premium" -> preferenze?.edit()
                ?.putBoolean("premium", call.argument<Boolean>("sbloccato") == true)
                ?.putBoolean("premium_ospite", call.argument<Boolean>("ospite") == true)
                ?.putBoolean("aggiorna", call.argument<Boolean>("aggiorna") == true)
                ?.putBoolean(
                    "guida_in_auto",
                    call.argument<Boolean>("guida_in_auto") ?: (call.argument<Boolean>("sbloccato") == true),
                )
                ?.apply()
            "guida" -> {
                guida = if (call.argument<Boolean>("attiva") == true) {
                    Guida(
                        tipo = call.argument<Int>("tipo") ?: 8,
                        distanzaM = call.argument<Double>("distanza") ?: 0.0,
                        strada = call.argument<String>("strada") ?: "",
                        istruzione = call.argument<String>("istruzione") ?: "",
                        restantiM = call.argument<Double>("restanti") ?: 0.0,
                        restantiS = (call.argument<Number>("secondi") ?: 0).toLong(),
                        arrivoMs = (call.argument<Number>("arrivo") ?: System.currentTimeMillis()).toLong(),
                        destinazione = call.argument<String>("destinazione") ?: "",
                        uscita = call.argument<String>("uscita") ?: "",
                        verso = call.argument<String>("verso") ?: "",
                        rotonda = numero(call, "rotonda")?.toInt(),
                        rotondaAngolo = numero(call, "rotonda_angolo")?.toInt(),
                        corsie = (call.argument<List<Map<String, Any?>>>("corsie") ?: emptyList()).map { c ->
                            CorsiaAuto(
                                direzioni = (c["direzioni"] as? List<*>)?.map { "$it" } ?: emptyList(),
                                giusta = c["giusta"] == true,
                                consigliata = c["consigliata"] as? String,
                            )
                        },
                        dopoTipo = numero(call, "dopo_tipo")?.toInt(),
                        dopoStrada = call.argument<String>("dopo_strada") ?: "",
                        dopoRotonda = numero(call, "dopo_rotonda")?.toInt(),
                        dopoRotondaAngolo = numero(call, "dopo_rotonda_angolo")?.toInt(),
                        frasi = frasi(call, "frasi"),
                        dopoFrasi = frasi(call, "dopo_frasi"),
                        svincolo = numero(call, "svincolo")?.toInt(),
                        pedaggio = call.argument<String>("pedaggio"),
                        stradaKmh = numero(call, "strada_kmh"),
                        trafficoMin = numero(call, "traffico_minuti")?.toInt() ?: 0,
                        striscia = ((call.argument<Map<String, Any?>>("striscia"))?.get("code") as? List<*>)
                            .orEmpty()
                            .mapNotNull { v ->
                                val c = v as? Map<*, *> ?: return@mapNotNull null
                                val da = (c["da"] as? Number)?.toFloat() ?: return@mapNotNull null
                                val a = (c["a"] as? Number)?.toFloat() ?: return@mapNotNull null
                                CodaInStriscia(
                                    da = da.coerceIn(0f, 1f),
                                    a = a.coerceIn(0f, 1f),
                                    livello = (c["livello"] as? Number)?.toInt() ?: 2,
                                    minuti = (c["minuti"] as? Number)?.toInt() ?: 0,
                                    sotto = c["sotto"] as? String ?: "",
                                )
                            },
                        strisciaTagliata = (call.argument<Map<String, Any?>>("striscia"))?.get("tagliata") == true,
                        strisciaQui = ((call.argument<Map<String, Any?>>("striscia"))?.get("qui") as? Number)
                            ?.toFloat()?.coerceIn(0f, 1f) ?: 0f,
                    )
                } else {
                    null
                }
            }
        }
        if (call.method == "guida") notifica()
        avvisa()
    }

    private var manovraNotificata: Int? = null

    /**
     * La notifica di navigazione segue la guida: subito se cambia la
     * manovra o finisce, altrimenti (la distanza che scende) al più una volta
     * al secondo.
     */
    /** Rifà la notifica subito: è cambiato chi c'è sullo schermo dell'auto. */
    fun notificaDaCapo() {
        manovraNotificata = null
        ultimaNotifica = 0
        notifica()
    }

    private fun notifica() {
        val c = contesto ?: return
        val g = guida
        val ora = System.currentTimeMillis()
        val chiave = g?.let { "${it.tipo}|${it.strada}|${it.uscita}" }?.hashCode()
        if (g != null && chiave == manovraNotificata && ora - ultimaNotifica < 1000) return
        manovraNotificata = chiave
        ultimaNotifica = ora
        NotificaGuida.aggiorna(c, g)
    }

    private fun numero(call: MethodCall, chiave: String): Double? = (call.argument<Any?>(chiave) as? Number)?.toDouble()

    /** Un elenco di frasi, senza quelle vuote: un'app di prima non lo manda. */
    private fun frasi(call: MethodCall, chiave: String): List<String> =
        (call.argument<Any?>(chiave) as? List<*>)?.filterIsInstance<String>()?.filter { it.isNotBlank() } ?: emptyList()

    /** Una domanda all'app, con la risposta sul filo principale. */
    fun chiedi(metodo: String, argomenti: Any?, risposta: (Any?) -> Unit = {}) {
        val c = canale ?: return risposta(null)
        principale.post {
            c.invokeMethod(metodo, argomenti, object : MethodChannel.Result {
                override fun success(r: Any?) = risposta(r)

                override fun error(codice: String, messaggio: String?, dettagli: Any?) = risposta(null)

                override fun notImplemented() = risposta(null)
            })
        }
    }

    /** Casa o Lavoro scelti dalla ricerca sull'auto. */
    fun imposta(tipo: String, l: Luogo, fatto: (Boolean) -> Unit) =
        chiedi("imposta", mapOf("tipo" to tipo, "luogo" to l.comeMappa())) { fatto(it == true) }

    fun cambiaOpzione(chiave: String, valore: Any) = chiedi("opzioni", mapOf(chiave to valore))

    fun alternaVoce() = chiedi("voce", null)

    /** Una scelta delle impostazioni fatta in auto: un avviso, il simbolo, le ZTL, il 3D aumentato. */
    fun scegli(dati: Map<String, Any>) = chiedi("scelta", dati)

    /** Segnala dove sei; la risposta è la frase da mostrare. */
    fun segnala(tipo: String, risposta: (String) -> Unit) =
        chiedi("segnala", mapOf("tipo" to tipo)) { risposta(it as? String ?: "Non è partita.") }

    fun ancora(id: String, si: Boolean) = chiedi("ancora", mapOf("id" to id, "si" to si))

    /** «Usa auto termica»: l'auto diventa termica, il viaggio si rifà e, se è pronto, parte. */
    fun usaTermica(id: String) {
        termica = Termica()
        messaggio = "Passo all'auto termica…"
        avvisa()
        chiedi("termica", mapOf("id" to id))
    }

    /** Una delle strade toccata sull'auto: si sceglie anche sul telefono. */
    fun scegliStrada(id: String, indice: Int) = chiedi("scegli_strada", mapOf("id" to id, "indice" to indice))

    /** «Avvia» sulle strade: si parte con quella scelta. */
    fun avvia(id: String, indice: Int) = chiedi("avvia", mapOf("id" to id, "indice" to indice))

    /**
     * «Cambia sosta» ([SchermoSoste]): ci si ferma alla colonnina [a] e non
     * più a [da]; il telefono ricalcola e rimanda le strade.
     */
    fun cambiaSosta(id: String, da: String, a: String) =
        chiedi("cambia_sosta", mapOf("id" to id, "da" to da, "a" to a))

    /** Le strade come le manda il telefono (`voci`), prima di partire e in guida. */
    private fun vociStrade(voci: Any?): List<VoceStrada> = (voci as? List<*>).orEmpty().mapNotNull { v ->
        val x = v as? Map<*, *> ?: return@mapNotNull null
        VoceStrada(
            nome = x["nome"] as? String ?: "Percorso",
            eco = x["eco"] == true,
            durataS = (x["durata_s"] as? Number)?.toLong() ?: 0L,
            metri = (x["metri"] as? Number)?.toDouble() ?: 0.0,
            via = x["via"] as? String ?: "",
            km = x["km"] as? String ?: "",
            arrivo = (x["arrivo"] as? Number)?.toInt(),
            consumo = x["consumo"] as? String,
            risparmio = x["risparmio"] as? String,
            pedaggio = x["pedaggio"] as? String,
            paga = x["paga"] == true,
            traffico = x["traffico"] as? String,
        )
    }

    /**
     * Il tasto «percorsi» in guida ([SchermoPercorsiInGuida]): il telefono
     * chiede le strade da dove si è e risponde con l'elenco ([risposta], sul
     * filo principale). Il viaggio non cambia: cambia con [prendiPercorso].
     * La risposta grezza la legge [PercorsiInGuida.leggi]; qui le righe.
     */
    fun percorsiInGuida(risposta: (PercorsiInGuida.Elenco, List<VoceStrada>) -> Unit) =
        chiedi("percorsi_in_guida", null) { r ->
            val voci = vociStrade((r as? Map<*, *>)?.get("voci")).take(PercorsiInGuida.RIGHE)
            principale.post { risposta(PercorsiInGuida.leggi(r, voci.size), voci) }
        }

    /**
     * Una delle strade dell'elenco [id], toccata: il telefono la prende senza
     * fermare la guida. [risposta] (sul filo principale): `presa`, `scaduta`
     * (l'elenco non vale più) o altro (non si è potuta calcolare).
     */
    fun prendiPercorso(id: String, indice: Int, risposta: (String?) -> Unit) =
        chiedi("prendi_percorso", mapOf("id" to id, "indice" to indice)) { r ->
            principale.post { risposta(r as? String) }
        }

    /** «Prendila» (o «Resto qui») sulla strada proposta. */
    fun rispondiStrada(id: String, si: Boolean) = chiedi("strada", mapOf("id" to id, "si" to si))

    /** Un tasto di un avviso di casa, toccato sull'auto. */
    fun tastoCasa(id: String, tasto: String) = chiedi("avviso_casa_tasto", mapOf("id" to id, "tasto" to tasto))

    /**
     * Un avviso di casa se n'è andato dall'auto senza che nessuno lo
     * toccasse (il tempo dell'auto, o l'auto non lo mostra). Il telefono, se
     * era uno senza tempo (un urgente, la domanda «Sì / No»), non lo tiene
     * più «in vista sull'auto»: i successivi passano. [conferma]: era la
     * domanda.
     */
    fun casaScaduta(id: String, conferma: Boolean) =
        chiedi("avviso_casa_tasto", mapOf("id" to id, "tasto" to "_scaduto", "conferma" to conferma))

    /** La sessione in auto è finita: l'avviso di casa tenuto qui non vale più. */
    fun fineSessione() {
        avvisoCasa = null
        stradaNeiTasti = false
    }

    /**
     * Se si è fermi, per quello che si può dire sull'auto solo da fermi
     * (l'invito a guardare il telefono). Vale la velocità del cruscotto
     * dell'auto, se la dà; se no quella del GPS del telefono. Senza una
     * posizione non si sa, e allora no.
     */
    fun daFermi(): Boolean {
        val auto = ultimaVelocita
        if (auto != null) return auto < FERMI_KMH
        val telefono = cruscotto.velocita ?: return false
        return qui != null && telefono < FERMI_KMH && velocita * 3.6 < FERMI_KMH
    }

    /** Sotto questa velocità si è fermi (il GPS da fermi non dice mai zero giusto). */
    private const val FERMI_KMH = 3.0

    /** È cambiato qualcosa fuori dal telefono (la musica): gli schermi si rifanno. */
    fun rinfresca() = avvisa()

    /** Le colonnine vicine, come luoghi da raggiungere. */
    /** Un punto toccato sulla mappa: il telefono dice cosa è e cosa sapere. */
    fun punto(proprieta: Map<String, Any?>, lat: Double, lon: Double, risposta: (Map<String, Any?>?) -> Unit) =
        chiedi("punto", mapOf("proprieta" to proprieta, "lat" to lat, "lon" to lon)) { r ->
            @Suppress("UNCHECKED_CAST")
            risposta(r as? Map<String, Any?>)
        }

    /** La scheda del punto, per [SchermoPunto]. */
    fun luogoDa(m: Map<String, Any?>): Luogo? = luogo(m)

    /** Auto termica: i distributori intorno. */
    fun distributori(risultati: (List<Luogo>) -> Unit) = chiedi("distributori", null) { r ->
        @Suppress("UNCHECKED_CAST")
        risultati(((r as? List<Map<String, Any?>>) ?: emptyList()).mapNotNull { luogo(it + ("tipo" to "distributore")) })
    }

    /** In guida: si passa dal distributore e poi si prosegue; fermi, ci si va. */
    fun passa(l: Luogo) {
        messaggio = "Passo da ${l.etichetta}…"
        avvisa()
        principale.post { canale?.invokeMethod("passa", l.comeMappa()) }
    }

    fun colonnine(risultati: (List<Luogo>) -> Unit) = chiedi("colonnine", null) { r ->
        @Suppress("UNCHECKED_CAST")
        risultati(((r as? List<Map<String, Any?>>) ?: emptyList()).mapNotNull { luogo(it + ("tipo" to "colonnina")) })
    }

    private fun luogo(m: Map<String, Any?>): Luogo? {
        val lat = (m["lat"] as? Number)?.toDouble() ?: return null
        val lon = (m["lon"] as? Number)?.toDouble() ?: return null
        val nome = m["nome"] as? String ?: return null
        return Luogo(
            etichetta = m["etichetta"] as? String ?: nome,
            nome = nome,
            descrizione = m["descrizione"] as? String ?: "",
            lat = lat,
            lon = lon,
            tipo = m["tipo"] as? String ?: "risultato",
            viaggio = m["viaggio"] as? String,
        )
    }

    /** La ricerca fatta sull'auto, con Photon come sul telefono. */
    fun cerca(testo: String, risultati: (List<Luogo>) -> Unit) {
        val c = canale ?: return risultati(emptyList())
        c.invokeMethod("cerca", mapOf("testo" to testo), object : MethodChannel.Result {
            override fun success(r: Any?) {
                @Suppress("UNCHECKED_CAST")
                risultati(((r as? List<Map<String, Any?>>) ?: emptyList()).mapNotNull(::luogo))
            }

            override fun error(codice: String, messaggio: String?, dettagli: Any?) = risultati(emptyList())

            override fun notImplemented() = risultati(emptyList())
        })
    }

    /** Una meta scelta sull'auto: il telefono calcola e parte la guida. */
    fun vai(l: Luogo) {
        messaggio = "Calcolo il percorso per ${l.etichetta}…"
        avvisa()
        principale.post { canale?.invokeMethod("vai", l.comeMappa()) }
    }

    /**
     * Il telefono ha mandato qualcosa. Ogni schermo aperto guarda da sé se è
     * cambiato quello che ha in pagina (la firma di [SchermoAggiornato]) e
     * solo allora si rifà: la guida arriva ogni secondo, e rifare tutto ogni
     * secondo fa tremare gli schermi che della guida non mostrano niente.
     */
    private fun avvisa() {
        /* Una volta per giro del filo principale: dal telefono arrivano a
         * raffica (posizione, cruscotto e guida a ogni lettura del GPS), e
         * ogni avviso rifaceva pannello e mappa di ogni schermo aperto. Gli
         * schermi leggono lo stato di adesso: uno basta per tutta la raffica. */
        if (avvisoInCoda) return
        avvisoInCoda = true
        principale.post {
            avvisoInCoda = false
            ascoltatori.forEach { it() }
        }
    }

    /** Un avviso è già in coda sul filo principale (si tocca solo da lì). */
    private var avvisoInCoda = false

    /** Quando l'auto ha detto la batteria l'ultima volta. */
    private var energiaLettaMs: Long = 0L
    private var ultimaVelocita: Double? = null
    private var ultimoOdometro: Double? = null

    /** Dall'auto: batteria in percentuale e autonomia in metri. */
    fun energiaDallAuto(batteria: Float, autonomiaM: Float?) {
        ultimaEnergia = mapOf(
            "batteria" to batteria.toDouble(),
            "autonomia_km" to autonomiaM?.let { it / 1000.0 },
        )
        energiaLettaMs = System.currentTimeMillis()
        mandaAuto()
    }

    /** Dall'auto: la velocità del cruscotto, in m/s. */
    fun velocitaDallAuto(ms: Float) {
        ultimaVelocita = ms * 3.6
        mandaAuto()
    }

    /** Dall'auto: il contachilometri, in metri. */
    fun contachilometriDallAuto(metri: Float) {
        ultimoOdometro = metri / 1000.0
        mandaAuto()
    }

    /**
     * Dall'auto: la posizione del suo GPS (vedi `SessioneGdanav`). Al telefono
     * va sul canale dello schermo, `posizione_auto`: dove, e direzione,
     * velocità e precisione solo se l'auto le dà, perché un valore che manca
     * non diventi uno zero (che per la direzione vorrebbe dire nord).
     */
    fun posizioneDallAuto(l: Location) {
        val dati = HashMap<String, Any?>()
        dati["lat"] = l.latitude
        dati["lon"] = l.longitude
        if (l.hasBearing()) dati["rotta"] = l.bearing.toDouble()
        if (l.hasSpeed()) dati["velocita_ms"] = l.speed.toDouble()
        if (l.hasAccuracy()) dati["precisione_m"] = l.accuracy.toDouble()
        dati["letto_ms"] = if (l.time > 0) l.time else System.currentTimeMillis()
        principale.post { canale?.invokeMethod("posizione_auto", dati) }
    }

    /** Tutto quello che l'auto ha detto finora, in una lettura sola. */
    private fun mandaAuto() {
        val dati = HashMap<String, Any?>(ultimaEnergia ?: emptyMap())
        dati["velocita_kmh"] = ultimaVelocita
        dati["odometro_km"] = ultimoOdometro
        /* L'ora è quella della batteria, non di adesso: velocità e
         * contachilometri arrivano ogni secondo, e con l'ora di adesso una
         * batteria detta una volta sola sembrava fresca per sempre. In marcia
         * restava 54 % mentre GdAHome, dalla casa, diceva gia' 51 %. */
        dati["letto_ms"] = if (ultimaEnergia != null && energiaLettaMs > 0) energiaLettaMs else System.currentTimeMillis()
        principale.post { sinkEnergia?.success(dati) }
    }

    /**
     * Una richiesta di navigazione dall'assistente o da un'altra app: può
     * arrivare mentre il motore Flutter si accende, e allora si riprova
     * finché l'app non risponde (al più una ventina di secondi).
     */
    fun naviga(uri: String) {
        messaggio = "Cerco la destinazione…"
        avvisa()
        mandaConRiprova("naviga", mapOf("uri" to uri), 40)
    }

    private fun mandaConRiprova(metodo: String, argomenti: Any?, tentativi: Int) {
        principale.post {
            val c = canale
            val riprova = {
                if (tentativi > 1) principale.postDelayed({ mandaConRiprova(metodo, argomenti, tentativi - 1) }, 500)
            }
            if (c == null) {
                riprova()
                return@post
            }
            c.invokeMethod(metodo, argomenti, object : MethodChannel.Result {
                override fun success(r: Any?) {}

                override fun error(codice: String, messaggio: String?, dettagli: Any?) {}

                override fun notImplemented() = riprova()
            })
        }
    }

    /**
     * Lo schermo dell'auto si è acceso o spento.
     *
     * Serve al telefono per sapere che **qualcuno sta guardando**: con lo
     * schermo acceso i dati dell'auto si chiedono freschi, anche senza un
     * percorso impostato. Prima li chiedeva solo la guida, e fermi in garage
     * la batteria restava quella di mezz'ora prima.
     *
     * Lo stato si tiene qui ([inAutoAdesso]) e al telefono va con **una sola
     * catena** di riprove, che manda sempre l'ultimo valore: prima ogni
     * chiamata aveva la sua, e acceso / spento / acceso nei secondi in cui il
     * Dart si accende potevano arrivare fuori ordine, lasciandolo su
     * «spento» con lo schermo acceso. Il Dart, partendo, lo chiede anche da
     * sé (`chiedi_in_auto`).
     *
     * Acceso lo schermo si riguarda anche il permesso della musica: può
     * essere stato dato mentre GdANav dormiva.
     */
    fun inAuto(si: Boolean) {
        inAutoAdesso = si
        principale.post {
            if (si) contesto?.let { LettoreTelefono.ricontrolla(it) }
            // Staccata l'auto, la musica di casa resta viva solo con l'app
            // aperta sul telefono (`LettoreDiCasa.sottofondo`).
            LettoreDiCasa.sottofondo()
            inAutoTentativi = IN_AUTO_TENTATIVI
            if (!inAutoInViaggio) {
                inAutoInViaggio = true
                mandaInAuto()
            }
        }
    }

    /** Se lo schermo dell'auto è acceso adesso. */
    @Volatile var inAutoAdesso = false
        private set

    /** Un `in_auto` è partito e non ha ancora risposta (si tocca dal filo principale). */
    private var inAutoInViaggio = false
    private var inAutoTentativi = 0
    private const val IN_AUTO_TENTATIVI = 40

    private fun mandaInAuto() {
        val c = canale
        if (c == null) {
            riprovaInAuto()
            return
        }
        val valore = inAutoAdesso
        c.invokeMethod("in_auto", mapOf("si" to valore), object : MethodChannel.Result {
            override fun success(r: Any?) {
                inAutoArrivato(valore)
            }

            override fun error(codice: String, messaggio: String?, dettagli: Any?) {
                inAutoArrivato(valore)
            }

            override fun notImplemented() {
                riprovaInAuto()
            }
        })
    }

    /** Il Dart non ascolta ancora: fra mezzo secondo, col valore di allora. */
    private fun riprovaInAuto() {
        if (inAutoTentativi > 1) {
            inAutoTentativi--
            principale.postDelayed({ mandaInAuto() }, 500)
        } else {
            inAutoInViaggio = false
        }
    }

    /** Arrivato: se nel frattempo è cambiato, parte quello nuovo. */
    private fun inAutoArrivato(valore: Boolean) {
        if (inAutoAdesso != valore) mandaInAuto() else inAutoInViaggio = false
    }

    /** La sessione dell'auto è finita: la prova di guida smette con lei. */
    fun fineProva() = principale.post { canale?.invokeMethod("prova_fine", null) }

    /** Android Auto ha acceso la prova di guida (NF-7): la simula il telefono. */
    fun provaDiGuida() = principale.post { canale?.invokeMethod("prova_guida", null) }

    /** L'auto ha chiesto di finire la guida (tasto sullo schermo o assistente). */
    fun fermaDallAuto() = principale.post { canale?.invokeMethod("ferma", null) }

    /**
     * La sessione dell'auto è finita (auto spenta, cavo staccato): il viaggio
     * resta, in sosta. Non è [fermaDallAuto]: vedi
     * `SchermoNavigazione.onStopNavigation`. Se intanto ne è già partita
     * un'altra (l'auto che si ricollega) lo schermo c'è: niente sosta.
     */
    fun sessioneFinita() = principale.post { if (!inAutoAdesso) canale?.invokeMethod("sessione_finita", null) }

    /** «Quanto hai speso?»: l'importo scritto sull'auto per la ricarica [i]. */
    fun pagaRicarica(i: Int, euro: Double) {
        ricarica = null
        avvisa()
        chiedi("paga_ricarica", mapOf("i" to i, "euro" to euro))
    }

    /** «Dopo»: la domanda si chiude, la stima resta. */
    fun ricaricaDopo() {
        ricarica = null
        avvisa()
        chiedi("ricarica_dopo", null)
    }

    // --- La scena 3D sull'auto (Scena3dAuto) ------------------------------

    /** Il telefono la vuole: il 3D aumentato è scelto, e non è andato male. */
    @Volatile var vuole3d = false

    /** Non va (WebGL che manca, troppo lenta): per questa sessione la mappa di sempre. */
    @Volatile var nonVa3d = false

    /**
     * La scena nel suo processo ([Scena3dLontana]) non è andata: finché l'app
     * resta aperta si usa quella dentro l'app ([Scena3dAuto]).
     */
    @Volatile var lontana3dNonVa = false

    /** La scena che si vede adesso è quella nel suo processo. */
    @Volatile var lontana3dInUso = false

    /** Quando la scena nel suo processo si è chiusa per un guasto (tempo dall'accensione). */
    @Volatile var lontana3dChiusaMs = 0L

    /** Un «non va» che arriva entro questo tempo dal guasto era ancora suo. */
    private const val DOPO_LA_LONTANA_MS = 4_000L

    /** Chi la mostra: gli si consegna il JavaScript che arriva dal telefono. */
    @Volatile var scena3d: ((String) -> Unit)? = null

    /**
     * Un messaggio della pagina 3D, per la regia sul telefono. Il resoconto
     * del ritmo si ferma qui, nella diagnosi ([DiagnosiCalore]): alla regia
     * non serve.
     */
    fun dalla3d(testo: String) {
        if (DiagnosiCalore.guarda(testo)) return
        principale.post { canale?.invokeMethod("dalla3d", mapOf("testo" to testo)) }
    }

    /** Come la vede l'auto: giorno o notte, la vista, quanto coprono le schede (in punti). */
    fun stato3d(notte: Boolean, vista: String, sopra: Double, sinistra: Double, destra: Double, zoom: Double) =
        principale.post {
            canale?.invokeMethod(
                "stato3d",
                mapOf(
                    "notte" to notte,
                    "vista" to vista,
                    "sopra" to sopra,
                    "sinistra" to sinistra,
                    "destra" to destra,
                    "zoom" to zoom,
                ),
            )
        }

    /** La scena 3D è chiusa: la regia sul telefono smette. */
    fun chiusa3d() = principale.post { canale?.invokeMethod("chiusa3d", null) }
}
