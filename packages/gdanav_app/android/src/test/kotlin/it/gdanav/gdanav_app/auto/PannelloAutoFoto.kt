package it.gdanav.gdanav_app.auto

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.view.View
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

/**
 * Il pannello sopra la mappa dell'auto ([PannelloAuto]) disegnato davvero,
 * senza un'auto e senza un telefono: Robolectric con la grafica vera di
 * Android. Prova i cartelli verdi delle aree di servizio e il tasto delle
 * statistiche (dove stanno, quanti, e cosa fa un tocco) e, se si chiede,
 * ne lascia la fotografia.
 *
 * ```sh
 * cd app/android && FOTO_AUTO=/tmp/foto-auto ./gradlew :gdanav_app:testDebugUnitTest
 * ```
 *
 * `FOTO_AUTO` è la cartella delle fotografie (senza, si prova e basta).
 * `FOTO_AUTO_ICONE` è la cartella con le icone bianche dei cartelli come le
 * manda il telefono (le scrive `test/foto/cartelli_statistiche_foto.dart`,
 * in `icone-auto`); `FOTO_AUTO_SFONDI` una cartella con `chiaro.png` e
 * `scuro.png` da mettere sotto al posto della mappa (per uno schermo solo:
 * `chiaro-640x720.png`).
 *
 * Nella fotografia c'è solo quello che disegna GdANav sopra la mappa. La
 * manovra, l'arrivo e i tasti li disegna Android Auto, non noi: al loro
 * posto ci sono due riquadri con scritto cosa ci va, e un triangolo dove la
 * mappa tiene la freccia dell'auto. Dati inventati.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35])
class PannelloAutoFoto {
    private val foto = System.getenv("FOTO_AUTO")?.takeIf { it.isNotBlank() }?.let { File(it).apply { mkdirs() } }
    private val icone = System.getenv("FOTO_AUTO_ICONE")?.takeIf { it.isNotBlank() }?.let { File(it) }
    private val sfondi = System.getenv("FOTO_AUTO_SFONDI")?.takeIf { it.isNotBlank() }?.let { File(it) }

    private val colle = AreeInAuto.Cartello(
        nome = "Colle Est",
        distanza = "12 km",
        servizi = listOf("ricarica", "parcheggio", "carburante", "ristorante", "bar", "bagni"),
        carburanti = "GPL",
    )
    private val valle = AreeInAuto.Cartello(
        nome = "Valle dei Castagni Ovest",
        distanza = "47 km",
        servizi = listOf("parcheggio", "carburante", "bar", "bagni", "market"),
    )
    private val nord = AreeInAuto.Cartello("Nord Est", "83 km", listOf("ricarica", "parcheggio", "bar"))
    private val statistiche = StatisticheInAuto.Statistiche(distanza = "42 km", durata = "36 min")

    private val guida = PonteAuto.Guida(
        tipo = 8,
        distanzaM = 23_000.0,
        strada = "Autostrada",
        istruzione = "Continua",
        restantiM = 140_000.0,
        restantiS = 5_000,
        arrivoMs = 0,
        destinazione = "Nord",
    )

    @Before
    fun prepara() {
        PonteAuto.immagini = icone?.listFiles { f -> f.extension == "png" }.orEmpty().mapNotNull { f ->
            BitmapFactory.decodeFile(f.path)?.let { f.nameWithoutExtension to it }
        }.toMap()
        PonteAuto.guida = guida
        PonteAuto.pedaggioNellaStima = true
        MusicaInAuto.api5 = true
    }

    @After
    fun rimetti() {
        PonteAuto.cruscotto = PonteAuto.Cruscotto()
        PonteAuto.guida = null
        PonteAuto.immagini = emptyMap()
        PonteAuto.pedaggioNellaStima = false
        MusicaInAuto.api5 = false
    }

    private fun cruscotto(aree: AreeInAuto.Aree, sosta: Boolean = false, conStatistiche: Boolean = true) = PonteAuto.Cruscotto(
        batteria = 64.0,
        autonomiaKm = 231.0,
        velocita = 126.0,
        limite = 130,
        sostaNome = if (sosta) "Colonnine Pineta Est" else null,
        sostaKm = if (sosta) 58.0 else null,
        sostaBatteria = if (sosta) 21.0 else null,
        areaTesto = "Colle Est · 12 km",
        aree = aree,
        statistiche = if (conStatistiche) statistiche else null,
    )

    /**
     * Uno schermo dell'auto: i pixel, la densità, dove Android Auto lascia
     * libera la mappa ([libera], e [stabile]), e dove mette le sue schede.
     */
    private class Schermo(
        val largo: Int,
        val alto: Int,
        val densita: Float,
        val libera: Rect,
        val stabile: Rect = libera,
        val manovra: RectF? = null,
        val arrivo: RectF? = null,
    )

    /**
     * Uno schermo grande e largo: le schede di Android Auto in una colonna
     * a sinistra. Le misure sono quelle prese sullo schermo di un'auto vera
     * (dopo «allinea cartello autogrill»): la scheda dei dati del viaggio è
     * larga 400 punti, finisce 18 punti prima dell'area libera ed è alta,
     * con due righe di dati, un quinto abbondante dell'area libera.
     */
    private val grande = Schermo(
        1920, 1056, 1.5f,
        libera = Rect(935, 0, 1920, 1056),
        manovra = RectF(308f, 20f, 908f, 250f),
        arrivo = RectF(308f, 830f, 908f, 1050f),
    )

    /** Lo schermo più comune, 1280×720 a 240 punti: la stessa colonna, più stretta. */
    private val comune = Schermo(
        1280, 720, 1.5f,
        libera = Rect(610, 0, 1280, 720),
        manovra = RectF(18f, 18f, 592f, 270f),
        arrivo = RectF(18f, 560f, 592f, 702f),
    )

    /** A mezzo schermo: la mappa è una colonna stretta, le schede le stanno sopra. */
    private val mezzo = Schermo(
        640, 720, 1.5f,
        libera = Rect(0, 210, 640, 720),
        stabile = Rect(0, 0, 640, 720),
        manovra = RectF(18f, 18f, 622f, 192f),
    )

    private class Disegnato(val pannello: PannelloAuto, val immagine: Bitmap)

    private fun disegna(s: Schermo, c: PonteAuto.Cruscotto, scuro: Boolean = false): Disegnato {
        PonteAuto.cruscotto = c
        val pannello = PannelloAuto(RuntimeEnvironment.getApplication(), s.densita)
        pannello.measure(
            View.MeasureSpec.makeMeasureSpec(s.largo, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(s.alto, View.MeasureSpec.EXACTLY),
        )
        pannello.layout(0, 0, s.largo, s.alto)
        pannello.area = s.libera
        pannello.areaStabile = s.stabile
        pannello.notte = scuro
        val immagine = Bitmap.createBitmap(s.largo, s.alto, Bitmap.Config.ARGB_8888)
        val tela = Canvas(immagine)
        sfondo(tela, s, scuro)
        pannello.draw(tela)
        return Disegnato(pannello, immagine)
    }

    /** Sotto: la mappa (se c'è la sua immagine), le schede di Android Auto e la freccia dell'auto. */
    private fun sfondo(tela: Canvas, s: Schermo, scuro: Boolean) {
        // Quella fatta per questo schermo («chiaro-640x720.png»), se c'è; se no quella di tutti.
        val luce = if (scuro) "scuro" else "chiaro"
        val mappa = sfondi?.let { c -> listOf(File(c, "$luce-${s.largo}x${s.alto}.png"), File(c, "$luce.png")).firstOrNull { it.exists() } }
            ?.let { BitmapFactory.decodeFile(it.path) }
        if (mappa != null) {
            // Riempie lo schermo tenendo le proporzioni, dal centro.
            val k = maxOf(s.largo.toFloat() / mappa.width, s.alto.toFloat() / mappa.height)
            val w = mappa.width * k
            val h = mappa.height * k
            tela.drawBitmap(
                mappa,
                null,
                RectF((s.largo - w) / 2, (s.alto - h) / 2, (s.largo + w) / 2, (s.alto + h) / 2),
                Paint(Paint.FILTER_BITMAP_FLAG),
            )
        } else {
            tela.drawColor(if (scuro) Color.rgb(28, 34, 44) else Color.rgb(226, 232, 226))
        }
        // La freccia dell'auto, dove la tiene la mappa: al centro dell'area
        // stabile, a due terzi dell'altezza libera.
        val cx = (s.stabile.left + s.stabile.right) / 2f
        val cy = s.libera.top + s.libera.height() * 0.65f
        val r = 16f * s.densita
        val punta = Path().apply {
            moveTo(cx, cy - r)
            lineTo(cx + r * 0.8f, cy + r * 0.8f)
            lineTo(cx, cy + r * 0.35f)
            lineTo(cx - r * 0.8f, cy + r * 0.8f)
            close()
        }
        tela.drawPath(punta, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(240, 110, 40) })
        val scheda = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(224, 32, 36, 44) }
        val scritta = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(200, 255, 255, 255)
            textSize = 15f * s.densita
            typeface = Typeface.DEFAULT
        }
        val m = 12f * s.densita
        fun riquadro(r: RectF, righe: List<String>) {
            tela.drawRoundRect(r, m, m, scheda)
            righe.forEachIndexed { i, t -> tela.drawText(t, r.left + m, r.top + m * 2.2f + i * scritta.textSize * 1.35f, scritta) }
        }
        s.manovra?.let { riquadro(it, listOf("Scheda di Android Auto:", "la manovra e le corsie")) }
        s.arrivo?.let { riquadro(it, listOf("Scheda di Android Auto:", "i dati del viaggio (arrivo, tempo, km, batteria)")) }
    }

    private fun salva(d: Disegnato, nome: String) {
        val dove = foto ?: return
        File(dove, "$nome.png").outputStream().use { d.immagine.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    /** I pixel col verde dei cartelli. */
    private fun verdi(immagine: Bitmap): List<Pair<Int, Int>> {
        val verde = Color.rgb(11, 110, 58)
        val trovati = mutableListOf<Pair<Int, Int>>()
        for (y in 0 until immagine.height) for (x in 0 until immagine.width step 4) {
            if (immagine.getPixel(x, y) == verde) trovati += x to y
        }
        return trovati
    }

    /** Quanto è alto un cartello su questo schermo, in pixel. */
    private fun cartello(s: Schermo) = 62f * s.densita

    /** Nella colonna di sinistra, fra la scheda della manovra e quella dei dati del viaggio. */
    private fun nellaColonna(s: Schermo, v: List<Pair<Int, Int>>) {
        assertTrue("i cartelli ci sono", v.isNotEmpty())
        assertTrue("a sinistra dell'area libera, coi dati del viaggio", v.maxOf { it.first } < s.libera.left)
        assertTrue("dentro lo schermo", v.minOf { it.first } > 0)
        assertTrue("sopra la scheda dei dati del viaggio, mai sotto", v.maxOf { it.second } < s.arrivo!!.top)
        assertTrue("sotto la scheda della manovra", v.minOf { it.second } > s.manovra!!.bottom)
        // Appoggiati alla scheda: al più un filo di mappa in mezzo.
        assertTrue("vicini alla scheda dei dati", s.arrivo.top - v.maxOf { it.second } < 60 * s.densita)
    }

    /**
     * A filo della scheda dei dati del viaggio: larghi come lei, dallo
     * stesso bordo allo stesso bordo, e appoggiati sopra con un filo di
     * mappa. Dal campo: «allinea cartello autogrill» — erano più stretti
     * della scheda, spostati a destra e staccati.
     */
    private fun aFiloDellaScheda(s: Schermo, v: List<Pair<Int, Int>>) {
        val scheda = s.arrivo!!
        val filo = 6 * s.densita
        assertEquals("il bordo sinistro è quello della scheda", scheda.left, v.minOf { it.first }.toFloat(), filo)
        assertEquals("il bordo destro è quello della scheda", scheda.right, v.maxOf { it.first }.toFloat(), filo)
        val stacco = scheda.top - v.maxOf { it.second }
        assertTrue("appoggiati sopra la scheda: staccati di $stacco", stacco > 0 && stacco < 20 * s.densita)
    }

    private fun alti(v: List<Pair<Int, Int>>) = v.maxOf { it.second } - v.minOf { it.second }

    /** Tocca in fila alla riga [y]: `true` se qualche punto apre le statistiche. */
    private fun toccaLaRiga(d: Disegnato, s: Schermo, y: Float): Boolean =
        (s.libera.left..s.largo step 6).any { d.pannello.tocco(it.toFloat(), y, s.largo, s.alto) }

    @Test
    fun `i cartelli verdi stanno in basso a sinistra coi dati del viaggio, e toccandoli si apre l'elenco`() {
        val aree = AreeInAuto.Aree(listOf(colle, valle, nord), rimaste = 3, inVista = 2)
        for (scuro in listOf(false, true)) {
            val d = disegna(grande, cruscotto(aree), scuro)
            salva(d, "cartelli-${if (scuro) "scuro" else "chiaro"}")
            val v = verdi(d.immagine)
            nellaColonna(grande, v)
            aFiloDellaScheda(grande, v)
            assertTrue("sono due, uno sopra l'altro: alti ${alti(v)}", alti(v) > cartello(grande) * 1.8f && alti(v) < cartello(grande) * 2.3f)

            var aperte = 0
            var aperteStatistiche = 0
            d.pannello.alleAree = { aperte++ }
            d.pannello.alleStatistiche = { aperteStatistiche++ }
            val (x, y) = v[v.size / 2]
            assertTrue("il tocco sul cartello è nostro", d.pannello.tocco(x.toFloat(), y.toFloat(), grande.largo, grande.alto))
            assertEquals(1, aperte)
            assertEquals(0, aperteStatistiche)
            // La mappa, lontano da tutto, resta della mappa.
            assertFalse(d.pannello.tocco(grande.largo - 40f, 300f, grande.largo, grande.alto))
            assertEquals(1, aperte)
            // Il tasto tondo a destra del tachimetro: le statistiche.
            val tachimetro = grande.alto - 10 * grande.densita - 54 * grande.densita * 1.7f / 2
            assertTrue("il tasto delle statistiche si tocca", toccaLaRiga(d, grande, tachimetro))
            assertTrue(aperteStatistiche > 0)
            assertEquals(1, aperte)
        }
    }

    @Test
    fun `con la sosta programmata i cartelli restano due, e la sosta sta sopra il tachimetro`() {
        val aree = AreeInAuto.Aree(listOf(colle, valle), rimaste = 2, inVista = 2)
        val d = disegna(grande, cruscotto(aree, sosta = true))
        salva(d, "sosta-e-cartelli")
        val v = verdi(d.immagine)
        nellaColonna(grande, v)
        assertTrue("due: alti ${alti(v)}", alti(v) > cartello(grande) * 1.8f)
    }

    @Test
    fun `sullo schermo comune i due cartelli stanno fra le due schede`() {
        val aree = AreeInAuto.Aree(listOf(colle, valle, nord), rimaste = 3, inVista = 2)
        val d = disegna(comune, cruscotto(aree))
        salva(d, "schermo-comune")
        val v = verdi(d.immagine)
        nellaColonna(comune, v)
        assertTrue("due: alti ${alti(v)}", alti(v) > cartello(comune) * 1.8f)
    }

    @Test
    fun `a mezzo schermo la colonna non c'è, e la freccia dell'auto non si copre, resta la riga, che si tocca`() {
        val aree = AreeInAuto.Aree(listOf(colle, valle), rimaste = 5, inVista = 2)
        val d = disegna(mezzo, cruscotto(aree))
        salva(d, "mezzo-schermo")
        // I cartelli finirebbero sulla freccia dell'auto: non si mettono.
        assertTrue(verdi(d.immagine).isEmpty())
        var aperte = 0
        d.pannello.alleAree = { aperte++ }
        // La riga piccola sopra il tachimetro («Colle Est · 12 km»): toccandola, l'elenco.
        val sopraIlTachimetro = mezzo.alto - 10 * mezzo.densita - 54 * mezzo.densita * 1.7f - 8 * mezzo.densita - 12 * mezzo.densita
        assertTrue(d.pannello.tocco(60f, sopraIlTachimetro, mezzo.largo, mezzo.alto))
        assertEquals(1, aperte)
    }

    @Test
    fun `a mezzo schermo, senza guida la freccia non c'entra e i cartelli stanno sopra il tachimetro`() {
        // Come appena prima che la guida parta: il posto c'è tutto.
        PonteAuto.guida = null
        val aree = AreeInAuto.Aree(listOf(colle, valle), rimaste = 5, inVista = 2)
        val d = disegna(mezzo, cruscotto(aree))
        val v = verdi(d.immagine)
        assertTrue(v.isNotEmpty())
        assertTrue("dentro lo schermo", v.maxOf { it.first } < mezzo.largo - 10)
        assertTrue("sotto la scheda di Android Auto", v.minOf { it.second } >= mezzo.libera.top)
    }

    @Test
    fun `lontano dalle aree niente cartelli, e senza statistiche niente tasto`() {
        val lontane = AreeInAuto.Aree(listOf(colle), rimaste = 1, inVista = 0)
        val d = disegna(grande, cruscotto(lontane, conStatistiche = false).copy(areaTesto = null))
        salva(d, "senza-cartelli")
        assertTrue(verdi(d.immagine).isEmpty())
        var aperte = 0
        d.pannello.alleAree = { aperte++ }
        d.pannello.alleStatistiche = { aperte++ }
        for (x in 0..grande.largo step 8) for (y in 0..grande.alto step 8) {
            assertFalse(d.pannello.tocco(x.toFloat(), y.toFloat(), grande.largo, grande.alto))
        }
        assertEquals(0, aperte)
    }
}
