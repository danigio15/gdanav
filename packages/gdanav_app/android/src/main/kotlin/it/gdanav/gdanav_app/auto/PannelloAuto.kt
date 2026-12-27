package it.gdanav.gdanav_app.auto

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.SystemClock
import android.view.View
import it.gdanav.gdanav_app.auto.DisposizioneMusica.Forma
import it.gdanav.gdanav_app.auto.DisposizioneMusica.Riq
import it.gdanav.gdanav_app.auto.DisposizioneMusica.Zona
import it.gdanav.gdanav_app.musica.LettoreTelefono
import it.gdanav.gdanav_app.musica.SceltaApp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Sopra la mappa dell'auto, poco e dentro l'area che le schede di Android
 * Auto lasciano libera, perché la mappa si veda: in basso a sinistra, dal
 * lato di chi guida, velocità e limite, e sopra una barra sottile coi dati
 * dell'auto (batteria, km, alla meta), il meteo e la prossima sosta; in alto
 * solo l'avviso della segnalazione che si avvicina, finché serve, e a destra
 * il lettore musicale, che si comanda col dito ([musica], [tocco]). Manovra,
 * corsie, svincolo e arrivo no: stanno nelle schede di Android Auto, come
 * vuole Google per i navigatori (NF-2). Qui si compone solo l'immagine dello
 * svincolo col cartello, che va nella scheda ([svincoloConCartello]).
 */
class PannelloAuto(context: Context, private val densita: Float) : View(context) {
    /** L'area non coperta dalle schede di Android Auto. */
    var area: Rect? = null
        set(v) {
            field = v
            invalidate()
        }

    /**
     * L'area che le schede fisse di Android Auto non coprono mai: lì sotto
     * sta fermo il lettore musicale. `null` finché l'auto non la dice.
     */
    var areaStabile: Rect? = null
        set(v) {
            field = v
            invalidate()
        }

    /** La mappa è quella della notte: il lettore prende un filo chiaro intorno. */
    var notte = false
        set(v) {
            if (field == v) return
            field = v
            invalidate()
        }

    /** Più grande quando si disegna sull'immagine dello svincolo. */
    private var scala = 1f

    private fun dp(v: Float) = v * densita * scala

    private val testo = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textSize = dp(21f)
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    }
    private val testoPiccolo = Paint(testo).apply {
        textSize = dp(16f)
        typeface = Typeface.DEFAULT
        color = Color.argb(225, 255, 255, 255)
    }
    private val pieno = Paint(Paint.ANTI_ALIAS_FLAG)
    private val bordo = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val numero = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    }

    fun aggiorna() = postInvalidate()

    /**
     * Da dove parte, in alto, il lettore musicale: il bordo alto dell'area
     * libera, che sale e scende coi tasti in alto (Android Auto li nasconde
     * dopo qualche secondo senza tocchi e li rimette al primo tocco).
     *
     * Prima stava fermo al punto più basso, per non saltare su e giù coi
     * tasti; ma «quando scompaiono i tasti cerca eccetera, le info della
     * musica devono andare sopra, non devono stare lì». Adesso sale, piano
     * ([DisposizioneMusica.altoVerso]), e quando i tasti tornano scende
     * subito sotto di loro. Si ricomincia se cambia la superficie (lo schermo
     * diviso).
     */
    private var altoMostrato = Float.NaN
    private var altoMostratoPer = 0L
    private var altoMostratoIl = 0L

    private fun altoDelLettore(a: Rect): Float {
        val per = (width.toLong() shl 32) or height.toLong()
        val ora = SystemClock.uptimeMillis()
        if (per != altoMostratoPer) {
            altoMostratoPer = per
            altoMostrato = Float.NaN
        }
        val meta = a.top.toFloat()
        altoMostrato = DisposizioneMusica.altoVerso(altoMostrato, meta, ora - altoMostratoIl)
        altoMostratoIl = ora
        // Ancora in salita: il prossimo fotogramma lo porta un po' più su.
        if (altoMostrato != meta) postInvalidateOnAnimation()
        return altoMostrato
    }

    override fun onDraw(canvas: Canvas) {
        val tutta = Rect(0, 0, width, height)
        val a = area?.let { Rect(it) }?.takeIf { it.intersect(tutta) && !it.isEmpty } ?: tutta
        val margine = dp(10f)
        val c = PonteAuto.cruscotto

        // A mezzo schermo il cartello dello svincolo lo mettiamo noi: vedi
        // [cartelloAMezzoSchermo]. L'avviso, se c'è, gli sta sotto.
        val sottoIlCartello = cartelloAMezzoSchermo(canvas, a, margine)

        // In alto niente, per vedere la strada davanti: solo l'avviso che si
        // avvicina (autovelox, polizia, incidente…), finché serve.
        val alto = (sottoIlCartello ?: a.top.toFloat()) + margine
        val riquadroAvviso = avviso(canvas, a.left + margine, a.right - margine, alto)

        // In basso a sinistra, dal lato di chi guida: velocità e limite, e
        // sopra una barra sottile coi dati dell'auto e il meteo.
        val tachimetro = velocita(canvas, a, c)
        // In guida batteria, km, batteria all'arrivo, meteo e pedaggio stanno
        // nella scheda dell'arrivo, sotto tempo e km, quando l'auto lo sa
        // scrivere (`GuidaAuto.testoDelViaggio`): qui resta la sosta, se c'è.
        // Senza guida la scheda non c'è, e la barra resta; e sulle auto più
        // vecchie anche in guida.
        // A destra la striscia del traffico, come sul telefono, se davanti
        // c'è qualche coda.
        val occupaStriscia = PonteAuto.guida?.takeIf { it.striscia.isNotEmpty() }?.let { striscia(canvas, a, margine, it) }
        val nellaScheda = PonteAuto.pedaggioNellaStima && PonteAuto.guida != null
        val riquadroBarra = barra(
            canvas,
            a,
            tachimetro,
            if (nellaScheda) c.copy(batteria = null, meteoTemperatura = null, pedaggio = null) else c,
        )

        // La musica, come in Waze: il lettore in alto a destra, in guida e a
        // mappa libera. Per ultimo: sa dove sta tutto il resto, e non lo
        // copre ([musica]).
        musica(
            canvas,
            a,
            tutta,
            margine,
            sottoIlCartello,
            riquadroAvviso,
            occupaStriscia.orEmpty(),
            listOfNotNull(tachimetro, riquadroBarra),
        )
    }

    /**
     * Il cartello dello svincolo sulla mappa, quando la mappa sta a mezzo
     * schermo.
     *
     * Dal campo, col video: «quando è aperto a metà i cartelli degli svincoli
     * non escono». Il cartello normalmente sta nell'immagine dello svincolo,
     * dentro la scheda della manovra; ma Android Auto quell'immagine la mostra
     * solo se c'è posto, e a mezzo schermo il posto non c'è. Allora, quando
     * l'area libera è più alta che larga (o quasi) e ci si avvicina a
     * un'uscita o a un bivio con le indicazioni, il cartello lo si disegna qui,
     * in cima all'area libera. A schermo intero no: c'è già nella scheda.
     *
     * Restituisce dove finisce, per mettere sotto quello che viene dopo.
     */
    private fun cartelloAMezzoSchermo(canvas: Canvas, a: Rect, margine: Float): Float? {
        val g = PonteAuto.guida ?: return null
        if (a.width() > a.height() * STRETTA) return null
        if (g.uscita.isEmpty() && g.verso.isEmpty()) return null
        if (g.distanzaM > CARTELLO_DA_M) return null
        val box = cartelloUscita(
            canvas,
            a.left + margine,
            a.right - margine,
            a.top + margine,
            a.width() - margine * 2,
            g,
            righe = 2,
        )
        return box.bottom
    }

    /** L'ultima vista composta per la scheda: id, cartello, immagine. */
    private var composta: Triple<Int, String, Bitmap>? = null

    /**
     * La vista dello svincolo per la scheda della manovra, col cartello
     * dell'uscita disegnato sopra dal lato giusto e piantato coi suoi pali.
     */
    fun svincoloConCartello(vista: Bitmap, id: Int, g: PonteAuto.Guida): Bitmap {
        if (g.uscita.isEmpty() && g.verso.isEmpty()) return vista
        val chiave = "${g.uscita}|${g.verso}|${g.tipo}|${g.strada}"
        composta?.let { (i, k, b) -> if (i == id && k == chiave) return b }
        val b = vista.copy(Bitmap.Config.ARGB_8888, true)
        // Il cartello piccolo, nel cielo dal lato dell'uscita: la scena deve
        // restare libera per vedere le corsie.
        scala = b.width / (500f * densita)
        try {
            val m = dp(10f)
            cartelloUscita(Canvas(b), m, b.width - m, m, b.width * 0.38f, g, pali = b.height * 0.52f, righe = 2)
        } finally {
            scala = 1f
        }
        composta = Triple(id, chiave, b)
        return b
    }

    /**
     * Il cartello dell'uscita come in autostrada: verde, bordo bianco, in alto
     * «USCITA» col numero, sotto le strade (A1, E45) e le direzioni. Blu se non
     * è un'uscita numerata (strada extraurbana). Sta dal lato dell'uscita
     * fra [sinistra] e [destra] (al centro se si va dritto); con [pali], i
     * due pali fin lì sotto. Restituisce dove sta.
     */
    private fun cartelloUscita(
        canvas: Canvas,
        sinistra: Float,
        destra: Float,
        y: Float,
        larghezzaMassima: Float,
        g: PonteAuto.Guida,
        pali: Float? = null,
        righe: Int = 3,
    ): RectF {
        val autostrada = g.uscita.isNotEmpty() || g.tipo in 18..21 || Regex("^[AE] ?\\d").containsMatchIn(g.verso)
        val colore = if (autostrada) Color.rgb(0, 122, 61) else Color.rgb(21, 88, 176)
        val parti = g.verso.split(" · ", ";").flatMap { it.split(", ", "/") }.map { it.trim() }.filter { it.isNotEmpty() }
        val sigle = parti.filter { Regex("^[AESTR]{1,2} ?\\d+[a-z]?$").matches(it) }.take(3)
        val luoghi = parti.filter { it !in sigle }.take(righe)
        val nome = Paint(testo).apply { textSize = dp(22f) }
        val etichetta = Paint(testo).apply { textSize = dp(13f) }
        val sigla = Paint(testo).apply { textSize = dp(16f) }
        val righeLuoghi = luoghi.ifEmpty { listOf(g.strada.ifEmpty { g.istruzione }) }.filter { it.isNotEmpty() }
        val interno = dp(14f)
        val hTesta = if (g.uscita.isNotEmpty()) dp(34f) else 0f
        // Col numero d'uscita, le strade stanno sulla stessa riga.
        val hSigle = if (sigle.isNotEmpty() && g.uscita.isEmpty()) dp(32f) else 0f
        val hRiga = dp(28f)
        // Nomi lunghi: prima si rimpicciolisce un po' il testo, poi si taglia.
        val spazioNomi = larghezzaMassima - interno * 2 - dp(36f)
        val piuLungo = righeLuoghi.maxOfOrNull { nome.measureText(it) } ?: 0f
        if (piuLungo > spazioNomi && spazioNomi > 0) nome.textSize *= max(0.7f, spazioNomi / piuLungo)
        val larghezzaTesto = maxOf(
            righeLuoghi.maxOfOrNull { nome.measureText(it) } ?: 0f,
            sigle.sumOf { (sigla.measureText(it) + dp(22f)).toDouble() }.toFloat() +
                if (g.uscita.isNotEmpty()) etichetta.measureText("USCITA") + dp(60f) else 0f,
        )
        val w = (larghezzaTesto + interno * 2 + dp(36f)).coerceIn(dp(180f), larghezzaMassima.coerceAtLeast(dp(180f)))
        val h = interno + hTesta + hSigle + hRiga * righeLuoghi.size.coerceAtLeast(1) + interno - dp(6f)
        val x = when (lato(g.tipo)) {
            1 -> destra - w
            -1 -> sinistra
            else -> (sinistra + destra - w) / 2
        }
        val box = RectF(x, y, x + w, y + h)
        pali?.let { fondo ->
            // Due pali grigi sotto il cartello, fino alla strada.
            pieno.color = Color.rgb(120, 126, 134)
            for (f in listOf(0.22f, 0.78f)) {
                val px = box.left + box.width() * f
                canvas.drawRect(RectF(px - dp(3f), box.bottom - dp(4f), px + dp(3f), max(fondo, box.bottom)), pieno)
            }
        }
        pieno.color = colore
        canvas.drawRoundRect(box, dp(10f), dp(10f), pieno)
        bordo.color = Color.WHITE
        bordo.strokeWidth = dp(2.5f)
        val dentro = RectF(box.left + dp(4f), box.top + dp(4f), box.right - dp(4f), box.bottom - dp(4f))
        canvas.drawRoundRect(dentro, dp(7f), dp(7f), bordo)
        var riga = box.top + interno
        var inizioSigle = box.left + interno
        if (g.uscita.isNotEmpty()) {
            // «USCITA 12» in un riquadro bianco col numero verde.
            canvas.drawText("USCITA", box.left + interno, riga + dp(19f), etichetta)
            val n = accorcia(g.uscita, 6)
            val nw = sigla.measureText(n) + dp(16f)
            val xn = box.left + interno + etichetta.measureText("USCITA") + dp(8f)
            pieno.color = Color.WHITE
            canvas.drawRoundRect(RectF(xn, riga, xn + nw, riga + dp(26f)), dp(5f), dp(5f), pieno)
            val numeroVerde = Paint(sigla).apply { color = colore }
            canvas.drawText(n, xn + dp(8f), riga + dp(19f), numeroVerde)
            inizioSigle = xn + nw + dp(10f)
        }
        if (sigle.isNotEmpty()) {
            var xs = inizioSigle
            val y0 = if (g.uscita.isNotEmpty()) riga + dp(1f) else riga
            for (s in sigle) {
                // Autostrade: riquadro verde chiaro; strade europee: verde col bordo.
                val sw = sigla.measureText(s) + dp(14f)
                pieno.color = if (s.startsWith("E")) Color.rgb(0, 150, 70) else Color.WHITE
                canvas.drawRoundRect(RectF(xs, y0, xs + sw, y0 + dp(24f)), dp(5f), dp(5f), pieno)
                val t = Paint(sigla).apply { color = if (s.startsWith("E")) Color.WHITE else colore }
                canvas.drawText(s, xs + dp(7f), y0 + dp(18f), t)
                xs += sw + dp(8f)
            }
        }
        riga += hTesta + hSigle
        // Le direzioni, con la freccia verso l'uscita.
        val freccia = when (lato(g.tipo)) {
            1 -> "↗"
            -1 -> "↖"
            else -> "↑"
        }
        for ((i, l) in righeLuoghi.withIndex()) {
            val spazio = box.right - interno - box.left - interno - dp(30f)
            var t = l
            while (nome.measureText(t) > spazio && t.length > 4) t = t.dropLast(2) + "…"
            canvas.drawText(t, box.left + interno, riga + dp(21f), nome)
            if (i == 0) {
                val f = Paint(nome).apply { textAlign = Paint.Align.RIGHT; textSize = dp(26f) }
                canvas.drawText(freccia, box.right - interno, riga + dp(22f), f)
            }
            riga += hRiga
        }
        return box
    }

    private val muto = Color.argb(185, 255, 255, 255)
    private val sfondoScheda = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(230, 24, 28, 36) }

    private fun font(sp: Float, grassetto: Boolean = true, colore: Int = Color.WHITE) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = dp(sp)
        typeface = if (grassetto) Typeface.create(Typeface.DEFAULT, Typeface.BOLD) else Typeface.DEFAULT
        color = colore
    }

    private fun taglia(p: Paint, t: String, spazio: Float): String {
        var s = t
        while (p.measureText(s) > spazio && s.length > 3) s = s.dropLast(2) + "…"
        return s
    }

    /**
     * La barra dei dati, sottile, in basso a sinistra sopra il tachimetro:
     * batteria (icona e %), km che restano, batteria alla meta, meteo; sopra,
     * piccola, la prossima sosta (o, in autostrada, la prossima area di
     * servizio). Con la termica solo il meteo. Restituisce
     * dove sta, se c'è.
     */
    private fun barra(canvas: Canvas, a: Rect, tachimetro: RectF?, c: PonteAuto.Cruscotto): RectF? {
        val b = c.batteria
        val meteo = c.meteoTemperatura
        if (b == null && meteo == null && c.sostaNome == null && c.areaTesto == null && c.pedaggio == null) return null
        val margine = dp(10f)
        val forte = font(20f)
        val piccolo = font(13f, grassetto = false, colore = muto)
        val p = dp(14f)
        val spazio = dp(9f)

        // I pezzi della riga: larghezza e come disegnarli da x, alla linea y.
        val pezzi = mutableListOf<Pair<Float, (Float, Float) -> Unit>>()
        if (b != null) {
            val colore = when {
                b < 20 -> Color.rgb(239, 83, 80)
                b < 50 -> Color.rgb(255, 193, 7)
                else -> Color.rgb(102, 187, 106)
            }
            // «~» fra due letture dell'auto: è la stima, come il pedaggio.
            val circa = if (c.batteriaStimata) "~" else ""
            val t = "$circa${b.roundToInt()}%"
            pezzi += (dp(32f) + forte.measureText(t)) to { x: Float, y: Float ->
                val corpo = RectF(x, y - dp(15f), x + dp(24f), y - dp(2f))
                bordo.color = Color.WHITE
                bordo.strokeWidth = dp(2f)
                canvas.drawRoundRect(corpo, dp(3f), dp(3f), bordo)
                pieno.color = Color.WHITE
                canvas.drawRect(RectF(corpo.right + dp(1f), y - dp(11f), corpo.right + dp(3f), y - dp(6f)), pieno)
                pieno.color = colore
                val livello = (b / 100.0).coerceIn(0.06, 1.0).toFloat()
                canvas.drawRect(RectF(corpo.left + dp(3f), corpo.top + dp(3f), corpo.left + dp(3f) + (corpo.width() - dp(6f)) * livello, corpo.bottom - dp(3f)), pieno)
                canvas.drawText(t, x + dp(32f), y, forte)
            }
            c.autonomiaKm?.let { km ->
                val t = "$circa${km.roundToInt()} km"
                pezzi += forte.measureText(t) to { x: Float, y: Float -> canvas.drawText(t, x, y, forte) }
            }
            c.arrivoBatteria?.let { v ->
                val t = "${v.roundToInt()}%"
                val colore2 = if (v < 10) Color.rgb(239, 83, 80) else Color.rgb(102, 187, 106)
                val valore = font(20f, colore = colore2)
                val etichetta = font(14f, grassetto = false, colore = muto)
                val spazioEtichetta = etichetta.measureText("meta") + dp(6f)
                pezzi += (spazioEtichetta + valore.measureText(t)) to { x: Float, y: Float ->
                    canvas.drawText("meta", x, y, etichetta)
                    canvas.drawText(t, x + spazioEtichetta, y, valore)
                }
            }
        }
        meteo?.let { m ->
            val t = "${c.meteoEmoji ?: ""} ${m.roundToInt()}°".trim()
            pezzi += forte.measureText(t) to { x: Float, y: Float -> canvas.drawText(t, x, y, forte) }
        }
        fun larghezzaDi(n: Int, somma: Float) = somma + spazio * 2 * (n - 1).coerceAtLeast(0)
        // Lo spazio che le schede di Android Auto lasciano: la barra non ci
        // deve finire sotto.
        val spazioMassimo = a.width() - margine * 2 - p * 2

        // Il pedaggio che resta, in ambra come la pastiglia del telefono: in
        // fila con gli altri se ci sta, se no piccolo nella riga di sopra
        // (con un'elettrica la riga ha già batteria, km, meta e meteo).
        val ambra = Color.rgb(255, 207, 112)
        var pedaggioSopra: String? = null
        c.pedaggio?.let { t ->
            val valore = font(20f, colore = ambra)
            val etichetta = font(14f, grassetto = false, colore = muto)
            val spazioEtichetta = etichetta.measureText("pedaggio") + dp(6f)
            val largo = spazioEtichetta + valore.measureText(t)
            val somma = pezzi.sumOf { it.first.toDouble() }.toFloat()
            if (larghezzaDi(pezzi.size + 1, somma + largo) <= spazioMassimo) {
                // Prima del meteo, che resta in fondo.
                val dove = if (meteo != null) pezzi.size - 1 else pezzi.size
                pezzi.add(dove, largo to { x: Float, y: Float ->
                    canvas.drawText("pedaggio", x, y, etichetta)
                    canvas.drawText(t, x + spazioEtichetta, y, valore)
                })
            } else {
                pedaggioSopra = "pedaggio $t"
            }
        }
        val larghezzaRiga = larghezzaDi(pezzi.size, pezzi.sumOf { it.first.toDouble() }.toFloat())
        // La sosta di ricarica programmata, su due righe: sopra, grande,
        // fra quanti chilometri («a nessuna parte mi dice fra quanti km c'è
        // la sosta programmata»: stava in fondo a una riga piccola e grigia,
        // dopo il nome, e guidando non si leggeva); sotto, piccolo, dove.
        val sostaTitolo = c.sostaNome?.let {
            c.sostaKm?.let { km -> "⚡ Sosta fra ${distanza(km.coerceAtLeast(0.0) * 1000)}" } ?: "⚡ Sosta"
        }
        val sostaArrivo = if (sostaTitolo == null) null else c.sostaBatteria?.let { "arrivi col ${it.roundToInt()}%" }
        // In autostrada, senza una sosta, la prossima area di servizio: una
        // riga sola, piccola come prima.
        val sosta = if (sostaTitolo == null) c.areaTesto else c.sostaNome
        val titoloPaint = font(20f, colore = Color.rgb(134, 239, 172))
        val arrivoPaint = font(14f, grassetto = false, colore = muto)
        val larghezzaTitolo = sostaTitolo?.let { t ->
            titoloPaint.measureText(t) + (sostaArrivo?.let { arrivoPaint.measureText(it) + dp(10f) } ?: 0f)
        } ?: 0f
        // Larga quanto la riga (e il pedaggio sopra, se c'è), mai più dello
        // spazio libero; la sosta, se è più lunga, si accorcia.
        val sopraPaint = font(14f, colore = ambra)
        val larghezzaSopra = pedaggioSopra?.let { sopraPaint.measureText(it) } ?: 0f
        val larghezzaTesta = when {
            sostaTitolo == null -> larghezzaSopra
            pedaggioSopra != null -> larghezzaTitolo + dp(14f) + larghezzaSopra
            else -> larghezzaTitolo
        }
        val w = (maxOf(
            if (pezzi.isEmpty()) sosta?.let { piccolo.measureText(it) } ?: dp(220f) else larghezzaRiga,
            larghezzaTesta,
        ) + p * 2).coerceAtMost(a.width() - margine * 2)
        // Solo la sosta (in guida il resto sta nella scheda dell'arrivo):
        // senza la riga vuota sotto.
        val hRiga = if (pezzi.isEmpty()) dp(10f) else dp(54f)
        val hTitolo = if (sostaTitolo != null) dp(26f) else 0f
        val hSosta = if (sosta != null || pedaggioSopra != null) dp(24f) else 0f
        val h = hRiga + hTitolo + hSosta

        // Dove: in basso a sinistra, sopra la capsula del tachimetro.
        val x = a.left + margine
        val basso = tachimetro?.let { it.top - dp(8f) } ?: (a.bottom - margine)
        val box = RectF(x, basso - h, x + w, basso)
        canvas.drawRoundRect(box, dp(18f), dp(18f), sfondoScheda)
        // In testa, se c'è una sosta programmata: «Sosta fra 121 km», grande
        // e verde, e accanto con quanta batteria ci si arriva; il pedaggio,
        // se non sta nella riga, a destra.
        sostaTitolo?.let { t ->
            val yTitolo = box.top + dp(27f)
            val spazioTitolo = w - p * 2 - if (pedaggioSopra != null) larghezzaSopra + dp(14f) else 0f
            val scritto = taglia(titoloPaint, t, spazioTitolo)
            canvas.drawText(scritto, box.left + p, yTitolo, titoloPaint)
            val dopo = box.left + p + titoloPaint.measureText(scritto) + dp(10f)
            sostaArrivo?.let {
                if (dopo + arrivoPaint.measureText(it) <= box.left + p + spazioTitolo) canvas.drawText(it, dopo, yTitolo, arrivoPaint)
            }
            pedaggioSopra?.let { canvas.drawText(it, box.right - p - larghezzaSopra, yTitolo, sopraPaint) }
        }
        // La riga piccola: il nome della sosta, o la prossima area di
        // servizio; senza una sosta, il pedaggio a destra o da solo.
        val ySopra = box.top + hTitolo + dp(19f)
        if (sostaTitolo == null) pedaggioSopra?.let {
            canvas.drawText(it, if (sosta != null) box.right - p - larghezzaSopra else box.left + p, ySopra, sopraPaint)
        }
        sosta?.let {
            val resta = w - p * 2 - if (sostaTitolo == null && pedaggioSopra != null) larghezzaSopra + dp(12f) else 0f
            val t = taglia(piccolo, it, resta)
            canvas.drawText(t, box.left + p, ySopra, piccolo)
        }
        val linea = box.bottom - hRiga / 2 + dp(7f)
        var cx = box.left + p + (w - p * 2 - larghezzaRiga).coerceAtLeast(0f) / 2
        for ((i, pezzo) in pezzi.withIndex()) {
            if (i > 0) {
                pieno.color = Color.argb(60, 255, 255, 255)
                canvas.drawRect(RectF(cx + spazio - dp(0.5f), linea - dp(17f), cx + spazio + dp(0.5f), linea + dp(3f)), pieno)
                cx += spazio * 2
            }
            pezzo.second(cx, linea)
            cx += pezzo.first
        }
        return box
    }

    /**
     * L'avviso al centro fra [sinistra] e [destra], da [alto]. Restituisce
     * dove sta, o `null` se non c'è niente da dire.
     */
    private fun avviso(canvas: Canvas, sinistra: Float, destra: Float, alto: Float): RectF? {
        val av = PonteAuto.avviso
        val titoloAvviso = av.titolo
        // La strada a risparmio, sulle auto senza gli avvisi di Android Auto:
        // qui il testo, i due tasti in alto. Viene prima: ha venti secondi.
        val strada = PonteAuto.strada
        val perStrada = strada.id != null && PonteAuto.stradaNeiTasti
        val (riga1, riga2, colore) = when {
            perStrada -> Triple(
                strada.titolo ?: "Strada a risparmio",
                listOfNotNull(strada.testo, "rispondi coi tasti in alto").joinToString(" · "),
                Color.argb(245, 22, 101, 52),
            )
            titoloAvviso != null -> Triple(
                titoloAvviso,
                av.testo ?: av.metri?.let { "tra ${distanza(it)}" },
                when (av.tipo) {
                    "autovelox" -> Color.rgb(245, 124, 0)
                    "polizia" -> Color.rgb(30, 136, 229)
                    "incidente", "chiusura" -> Color.rgb(229, 57, 53)
                    // La ZTL: scura, col cartello rosso che si vede da solo.
                    "ztl" -> Color.argb(245, 32, 33, 36)
                    else -> Color.rgb(251, 140, 0)
                },
            )
            av.ancoraTesto != null -> Triple(av.ancoraTesto, "Rispondi coi tasti in alto", Color.argb(235, 32, 38, 51))
            else -> Triple(null, null, 0)
        }
        if (riga1 == null) return null
        val icona = if (perStrada) null else av.tipo?.let { PonteAuto.immagini["segnala-$it"] }
        val limite = if (perStrada) null else av.limite
        val spazioIcona = if (icona != null) dp(48f) else 0f
        val spazioLimite = if (limite != null) dp(52f) else 0f
        val larghezza = max(testo.measureText(riga1), riga2?.let { testoPiccolo.measureText(it) } ?: 0f) +
            dp(30f) + spazioIcona + spazioLimite
        val cx = (sinistra + destra) / 2f
        val box = RectF(cx - larghezza / 2, alto, cx + larghezza / 2, alto + dp(62f))
        pieno.color = colore
        canvas.drawRoundRect(box, dp(18f), dp(18f), pieno)
        icona?.let {
            val lato = dp(40f)
            val dst = RectF(box.left + dp(10f), box.centerY() - lato / 2, box.left + dp(10f) + lato, box.centerY() + lato / 2)
            canvas.drawBitmap(it, null, dst, null)
        }
        val x = box.left + dp(15f) + spazioIcona
        canvas.drawText(riga1, x, box.top + dp(28f), testo)
        riga2?.let { canvas.drawText(it, x, box.top + dp(50f), testoPiccolo) }
        limite?.let { l -> cartello(canvas, box.right - dp(32f), box.centerY(), dp(23f), l) }
        return box
    }

    /**
     * In basso a sinistra, dal lato di chi guida, in una capsula sola: la
     * velocità e il limite. Arrivo, tempo e km che restano sono nella scheda
     * di Android Auto. Restituisce dove sta.
     */
    private fun velocita(canvas: Canvas, a: Rect, c: PonteAuto.Cruscotto): RectF? {
        val v = c.velocita ?: return null
        // Dal campo: «troppo piccoli, su TomTom e Maps sono più grandi».
        // Quasi il doppio dove c'è posto, un terzo in più sugli schermi bassi.
        val k = if (a.height() >= dp(320f)) 1.7f else 1.35f
        val margine = dp(10f)
        val h = dp(54f) * k
        val sinistra = a.left + margine
        val basso = a.bottom - margine
        val cy = basso - h / 2
        val r = dp(22f) * k

        // Da sinistra: velocità, poi il limite.
        var x = sinistra + dp(5f) * k
        val cxVelocita = x + r
        x += r * 2 + dp(6f) * k
        val cxLimite = c.limite?.let { x + r * 0.9f }
        if (cxLimite != null) x += r * 1.8f + dp(4f) * k
        val box = RectF(sinistra, basso - h, x + dp(1f), basso)
        canvas.drawRoundRect(box, h / 2, h / 2, sfondoScheda)
        cxLimite?.let { cartello(canvas, it, cy, r * 0.9f, c.limite!!) }
        val oltre = c.limite != null && v > c.limite + 3
        pieno.color = if (oltre) Color.rgb(229, 57, 53) else Color.WHITE
        canvas.drawCircle(cxVelocita, cy, r, pieno)
        numero.color = if (oltre) Color.WHITE else Color.rgb(32, 38, 51)
        numero.textSize = dp(19f) * k
        canvas.drawText("${v.roundToInt()}", cxVelocita, cy + dp(4f) * k, numero)
        numero.textSize = dp(8.5f) * k
        canvas.drawText("km/h", cxVelocita, cy + dp(15f) * k, numero)
        return box
    }

    /**
     * La striscia del traffico, di lato come sul telefono: «su Android Auto
     * non esce la linea ai lati del traffico con i minuti in più». In basso
     * l'auto, in cima la meta (o i puntini, se il viaggio va oltre); le code
     * colorate al loro posto e, a sinistra di ognuna, «+7 min» e quanto manca.
     * Restituisce quello che occupa (la striscia e le etichette): il lettore
     * musicale gli sta a sinistra.
     */
    private fun striscia(canvas: Canvas, a: Rect, margine: Float, g: PonteAuto.Guida): List<RectF> {
        val sopra = dp(46f)
        val sotto = dp(30f)
        val alto = a.top + margine + sopra
        val basso = a.bottom - margine - sotto
        val barra = basso - alto
        if (barra < dp(90f)) return emptyList()
        /* «La linea del traffico è troppo sottile»: a dieci dp, sullo schermo
         * dell'auto, era un filo azzurro sopra una mappa chiara. Più larga, e
         * con un bordo scuro dietro che la stacca dalla mappa. */
        val w = dp(18f)
        val cx = a.right - margine - dp(20f)
        // La striscia con la bandiera in cima e l'auto in fondo.
        val occupa = mutableListOf(RectF(cx - dp(16f), alto - sopra, cx + dp(16f), basso + sotto))
        fun y(f: Float) = alto + barra * (1f - f)
        fun colore(livello: Int) = when {
            livello >= 4 -> Color.rgb(156, 163, 175)
            livello == 3 -> Color.rgb(248, 113, 113)
            else -> Color.rgb(251, 191, 36)
        }
        val contorno = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = dp(2f)
            color = Color.WHITE
        }
        val tubo = RectF(cx - w / 2, alto, cx + w / 2, basso)
        val bordo = RectF(tubo).apply { inset(-dp(3.5f), -dp(3.5f)) }
        pieno.color = Color.argb(150, 15, 23, 42)
        canvas.drawRoundRect(bordo, bordo.width() / 2, bordo.width() / 2, pieno)
        pieno.color = Color.rgb(58, 176, 255)
        canvas.drawRoundRect(tubo, w / 2, w / 2, pieno)
        // Il viaggio già fatto, in grigio: da lì in su la strada che resta.
        val qui = y(g.strisciaQui)
        if (g.strisciaQui > 0f) {
            pieno.color = Color.rgb(148, 163, 184)
            canvas.drawRoundRect(RectF(cx - w / 2, qui, cx + w / 2, basso), w / 2, w / 2, pieno)
        }
        canvas.drawRoundRect(tubo, w / 2, w / 2, contorno)
        for (c in g.striscia) {
            val r = RectF(cx - w / 2, y(c.a), cx + w / 2, max(y(c.da), y(c.a) + dp(9f)))
            pieno.color = colore(c.livello)
            canvas.drawRoundRect(r, w / 2, w / 2, pieno)
            canvas.drawRoundRect(r, w / 2, w / 2, contorno)
        }
        // In cima: la bandiera della meta, o i puntini se il viaggio va oltre.
        if (g.strisciaTagliata) {
            numero.color = Color.rgb(58, 176, 255)
            numero.textSize = dp(22f)
            canvas.drawText("…", cx, alto - dp(10f), numero)
        } else {
            val asta = alto - dp(8f)
            pieno.color = Color.WHITE
            canvas.drawRect(cx - dp(7f), asta - dp(26f), cx - dp(5.5f), asta, pieno)
            val q = dp(4f)
            for (riga in 0 until 3) for (col in 0 until 3) {
                pieno.color = if ((riga + col) % 2 == 0) Color.WHITE else Color.rgb(32, 33, 36)
                val x0 = cx - dp(5.5f) + col * q
                val y0 = asta - dp(26f) + riga * q
                canvas.drawRect(x0, y0, x0 + q, y0 + q, pieno)
            }
        }
        /* L'auto, sulla striscia dove si è: «la linea del traffico laterale
         * non fa vedere dove mi trovo io». Prima stava sempre sotto, in
         * fondo; adesso sale col viaggio, e dentro una coda ci sta sopra. */
        val ay = if (g.strisciaQui > 0f) qui else basso + dp(16f)
        pieno.color = Color.rgb(58, 176, 255)
        canvas.drawCircle(cx, ay, dp(13f), pieno)
        contorno.strokeWidth = dp(2.5f)
        canvas.drawCircle(cx, ay, dp(13f), contorno)
        pieno.color = Color.WHITE
        val punta = android.graphics.Path().apply {
            moveTo(cx, ay - dp(8f))
            lineTo(cx + dp(6.5f), ay + dp(6f))
            lineTo(cx, ay + dp(2f))
            lineTo(cx - dp(6.5f), ay + dp(6f))
            close()
        }
        canvas.drawPath(punta, pieno)
        // Le etichette, dall'auto in su, senza sovrapporsi.
        val forte = font(17f)
        val piccolo = font(13f, grassetto = false, colore = muto)
        val hEtichetta = dp(40f)
        var libero = basso + sotto
        for (c in g.striscia) {
            if (c.minuti < 1) continue
            val centro = y((c.da + c.a) / 2f)
            val cima = minOf(centro - hEtichetta / 2, libero - hEtichetta - dp(4f))
            if (cima < a.top + margine) break
            forte.color = colore(c.livello)
            val riga1 = "+${c.minuti} min"
            val larga = max(forte.measureText(riga1), piccolo.measureText(c.sotto)) + dp(18f)
            val destra = cx - w / 2 - dp(8f)
            val box = RectF(destra - larga, cima, destra, cima + hEtichetta)
            canvas.drawRoundRect(box, dp(10f), dp(10f), sfondoScheda)
            pieno.color = colore(c.livello)
            canvas.drawRect(box.right - dp(3f), box.top + dp(6f), box.right, box.bottom - dp(6f), pieno)
            forte.textAlign = Paint.Align.RIGHT
            piccolo.textAlign = Paint.Align.RIGHT
            canvas.drawText(riga1, box.right - dp(9f), box.top + dp(18f), forte)
            if (c.sotto.isNotEmpty()) canvas.drawText(c.sotto, box.right - dp(9f), box.top + dp(34f), piccolo)
            occupa += box
            libero = cima
        }
        return occupa
    }

    /** Da che parte va la manovra: 1 destra, -1 sinistra, 0 dritto. */
    private fun lato(tipo: Int) = when (tipo) {
        9, 10, 11, 18, 20, 23, 37 -> 1
        14, 15, 16, 19, 21, 24, 38 -> -1
        else -> 0
    }

    /** Il cartello del limite: cerchio bianco col bordo rosso. */
    private fun cartello(canvas: Canvas, cx: Float, cy: Float, r: Float, limite: Int) {
        pieno.color = Color.WHITE
        canvas.drawCircle(cx, cy, r, pieno)
        bordo.color = Color.rgb(211, 47, 47)
        bordo.strokeWidth = r * 0.2f
        canvas.drawCircle(cx, cy, r - bordo.strokeWidth / 2, bordo)
        numero.color = Color.BLACK
        numero.textSize = r * if (limite >= 100) 0.72f else 0.85f
        canvas.drawText("$limite", cx, cy + numero.textSize * 0.35f, numero)
    }

    /** Come sul telefono: vedi [GuidaAuto.distanzaTesto]. */
    private fun distanza(m: Double): String = GuidaAuto.distanzaTesto(m)

    // --- il lettore musicale -----------------------------------------------

    /*
     * Dal campo, con la foto: «è uscito ma non mi piace, devi vederlo meglio,
     * deve essere comandabile». Il brano era un riquadro piccolo da guardare,
     * e i comandi stavano fra i tasti in alto. Adesso è un lettore: copertina
     * grande, titolo e artista che si leggono a colpo d'occhio, la barra del
     * brano, e ⏮ ⏯ ⏭ dentro, da toccare. Dove sta e quanto è grande lo decide
     * [DisposizioneMusica] (coi suoi conti provati a parte); qui si mette
     * insieme lo spazio, si disegna ([DisegnoMusica]) e si risponde al dito
     * ([tocco]).
     */

    private val disegnoMusica = DisegnoMusica { it * densita }

    /** Il lettore com'è disegnato adesso: il tocco guarda qui. `null`: non c'è. */
    private var disposta: DisposizioneMusica.Disposta? = null

    /** Il tasto appena toccato, acceso fino a [premutaFino] (`uptimeMillis`). */
    private var premuta: Zona? = null
    private var premutaFino = 0L
    private val spegni = Runnable { invalidate() }

    /** Quanti pixel è lunga, com'è disegnata, la parte piena della barra del brano. */
    private var pienaPx = 0
    private var battitoInProgramma = false

    /**
     * La barra del brano va avanti da sola: una volta al secondo, solo col
     * lettore aperto e la musica che suona, e si ridisegna (questa vista,
     * non la mappa) solo se la barra si è allungata di almeno un pixel.
     */
    private val battito: Runnable = object : Runnable {
        override fun run() {
            battitoInProgramma = false
            val barra = disposta?.avanzamento ?: return
            val b = LettoreTelefono.brano ?: return
            if (!b.suona || b.durataMs <= 0L) return
            val px = (barra.w * (LettoreTelefono.posizioneMs().toFloat() / b.durataMs).coerceIn(0f, 1f)).roundToInt()
            if (px != pienaPx) {
                invalidate()
            } else {
                battitoInProgramma = true
                postDelayed(this, BATTITO_MS)
            }
        }
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(battito)
        removeCallbacks(spegni)
        battitoInProgramma = false
        super.onDetachedFromWindow()
    }

    private fun RectF.riq() = Riq(left, top, right, bottom)

    /**
     * Il lettore musicale, in alto a destra sotto i tasti, e più su quando i
     * tasti spariscono ([altoDelLettore]), a sinistra della [striscia] del
     * traffico, sotto il cartello dello svincolo e sotto l'[avviso] se lo
     * toccherebbe, mai sopra tachimetro e barra dei dati ([inBasso]) né nella
     * colonna dove Android Auto mette l'avviso di casa. Se aperto non ci sta
     * si fa compatto, poi pillola, poi niente.
     */
    private fun musica(
        canvas: Canvas,
        a: Rect,
        tutta: Rect,
        margine: Float,
        sottoIlCartello: Float?,
        avviso: RectF?,
        striscia: List<RectF>,
        inBasso: List<RectF>,
    ) {
        if (!LettoreTelefono.conTasti) {
            disposta = null
            // Senza musica non c'è niente da dire ai tasti in alto.
            MusicaInAuto.inVista = true
            return
        }
        val b = LettoreTelefono.brano
        val stabile = areaStabile?.let { Rect(it) }?.takeIf { it.intersect(tutta) && !it.isEmpty } ?: tutta
        val fermo = altoDelLettore(a)
        val ostacoli = inBasso.mapTo(mutableListOf<Riq>()) { it.riq() }
        // L'avviso di casa lo disegna Android Auto, sopra la mappa, nella
        // colonna di sinistra: finché c'è, lì il lettore non entra.
        if (ArbitroAvvisi.unAvvisoInVista) {
            ostacoli += Riq(stabile.left.toFloat(), 0f, stabile.left + dp(COLONNA_AVVISO_DP), height.toFloat())
        }
        fun spazio(sotto: Float) = DisposizioneMusica.Spazio(
            sinistra = a.left + margine,
            alto = max(sottoIlCartello ?: 0f, sotto) + margine,
            destra = min(a.right, stabile.right) - margine,
            basso = a.bottom - margine,
            centroX = (stabile.left + stabile.right) / 2f,
            larghezza = stabile.width().toFloat(),
            k = densita,
            aDestra = striscia.map { it.riq() },
            sopra = listOfNotNull(avviso?.riq()),
            ostacoli = ostacoli,
        )
        // Niente che suona: la pillola dice chi parte con ▶ («▶ Spotify»,
        // con la sua icona), e mentre parte «Avvio Spotify…».
        val avvio = if (b == null) {
            val inCorso = LettoreTelefono.inAvvio
            val app = if (inCorso) LettoreTelefono.appInAvvio else LettoreTelefono.prossima
            PillolaAvvio(
                etichetta = if (inCorso) SceltaApp.testoAvvio(app?.nome) else app?.nome,
                icona = app?.icona,
                inCorso = inCorso,
            )
        } else {
            null
        }
        fun disponi(sotto: Float) = DisposizioneMusica.disponi(
            spazio(sotto),
            conBrano = b != null,
            ridotto = MusicaInAuto.ridotto,
            comandabile = MusicaInAuto.coiTasti,
            etichettaDp = avvio?.etichetta?.let { disegnoMusica.largaEtichetta(it) / densita } ?: 0f,
        )
        // Sotto i tasti in alto come sono adesso, e come se ci fossero
        // sempre (l'area stabile li conta anche nascosti): se il lettore ha i
        // tasti lo decide il secondo, che non cambia quando Android Auto li
        // nasconde o li rimette ([DisposizioneMusica.scegli]).
        val sempre = max(a.top, stabile.top).toFloat()
        val conTastiFissi = disponi(sempre)
        val d = DisposizioneMusica.scegli(disponi(fermo), conTastiFissi)
        disposta = d
        if (d != null) {
            val durata = b?.durataMs ?: 0L
            val parte = if (d.avanzamento != null && durata > 0L) LettoreTelefono.posizioneMs().toFloat() / durata else null
            val accesa = premuta.takeIf { SystemClock.uptimeMillis() < premutaFino }
            pienaPx = disegnoMusica.disegna(canvas, d, b, notte, accesa, parte, avvio)
            if (parte != null && b?.suona == true && !battitoInProgramma) {
                battitoInProgramma = true
                postDelayed(battito, BATTITO_MS)
            }
        }
        // Se il lettore coi tasti non ha posto, i tasti tornano in alto (e
        // viceversa): lo schermo si rifà. Mai solo perché i tasti in alto
        // sono spariti o tornati: vedi [DisposizioneMusica.scegli].
        val coiTasti = conTastiFissi?.coiTasti == true
        if (MusicaInAuto.inVista != coiTasti) {
            MusicaInAuto.inVista = coiTasti
            PonteAuto.rinfresca()
        }
    }

    /** Dove cade, sul lettore, un punto della superficie larga [larghezza] e alta [altezza]. */
    fun sulLettore(x: Float, y: Float, larghezza: Int, altezza: Int): Zona {
        val d = disposta?.takeIf { it.coiTasti } ?: return Zona.FUORI
        // La vista riempie la superficie: se non fosse così, il punto si
        // riporta alle misure con cui si è disegnato.
        val vx = if (larghezza > 0 && width > 0 && larghezza != width) x * width / larghezza else x
        val vy = if (altezza > 0 && height > 0 && altezza != height) y * height / altezza else y
        return DisposizioneMusica.tocco(d, vx, vy)
    }

    /**
     * Un tocco sulla superficie ([x], [y] in pixel, come li dà
     * `SurfaceCallback.onClick`). `true`: è caduto sul lettore, e la mappa non
     * lo deve vedere. Su un tasto fa il suo comando, e il tasto si accende per
     * un attimo; su un tasto spento (l'app che suona non accetta quel comando)
     * e sul resto del lettore non fa niente. Dal filo principale.
     */
    fun tocco(x: Float, y: Float, larghezza: Int, altezza: Int): Boolean {
        val zona = sulLettore(x, y, larghezza, altezza)
        if (zona == Zona.FUORI) return false
        val b = LettoreTelefono.brano
        when (zona) {
            Zona.PRECEDENTE -> if (b?.puoPrecedente != false) {
                LettoreTelefono.comando("precedente")
                accendi(zona)
            }
            // Senza brano fa partire l'app della musica (una volta: mentre
            // parte, un altro tocco non fa niente).
            Zona.PLAY_PAUSA -> if (b?.puoPlayPausa != false && !(b == null && LettoreTelefono.inAvvio)) {
                LettoreTelefono.comando("playPausa")
                accendi(zona)
            }
            Zona.SUCCESSIVO -> if (b?.puoSuccessivo != false) {
                LettoreTelefono.comando("successivo")
                accendi(zona)
            }
            // Richiuso a pillola, o riaperto: si ricorda per la sessione.
            Zona.LINGUETTA -> {
                MusicaInAuto.ridotto = disposta?.forma != Forma.PILLOLA
                invalidate()
            }
            else -> {}
        }
        return true
    }

    private fun accendi(zona: Zona) {
        premuta = zona
        premutaFino = SystemClock.uptimeMillis() + PREMUTO_MS
        invalidate()
        removeCallbacks(spegni)
        postDelayed(spegni, PREMUTO_MS + 20L)
    }

    private fun accorcia(s: String, n: Int) = if (s.length <= n) s else s.take(n - 1) + "…"

    private companion object {
        /** L'area libera è «a mezzo schermo» se non è più larga di così rispetto all'altezza. */
        const val STRETTA = 1.25f

        /** Da quanti metri prima il cartello si vede sulla mappa. */
        const val CARTELLO_DA_M = 2000.0

        /** Ogni quanto la barra del brano guarda se deve allungarsi. */
        const val BATTITO_MS = 1_000L

        /** Per quanto resta acceso un tasto del lettore appena toccato. */
        const val PREMUTO_MS = 180L

        /**
         * Quanto è larga, dal bordo sinistro, la colonna dove Android Auto
         * mette l'avviso di casa (la scheda è larga come quella della
         * manovra, più i margini): il lettore le sta a destra.
         */
        const val COLONNA_AVVISO_DP = 400f
    }
}
