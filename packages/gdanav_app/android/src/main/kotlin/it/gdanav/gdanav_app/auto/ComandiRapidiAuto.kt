package it.gdanav.gdanav_app.auto

/**
 * Quali tasti stanno sulla mappa dell'auto, e dove: in alto (la striscia
 * delle azioni di Android Auto, [Disposizione.inAlto]) e a lato (quella della
 * mappa, [Disposizione.sullaMappa]). Solo conti: niente di Android, così si
 * provano da soli (`android/src/test/kotlin/.../auto/ComandiRapidiAutoProva.kt`).
 * Li usa `SchermoNavigazione`, che ne fa le `Action`.
 *
 * Dal campo: «i comandi del volume (voce, solo avvisi, nulla) della
 * navigazione meglio averli fra i comandi rapidi. Anche quello delle
 * segnalazioni incidenti, polizia ecc. Cercarli nel menù mentre guidi è
 * scomodo». In guida allora ci sono [Tasto.SEGNALA] (apre subito la scelta:
 * polizia, incidente…) e [Tasto.AUDIO] (un tocco passa a quello dopo: voce →
 * solo avvisi → muto → voce).
 *
 * Android Auto concede quattro tasti per striscia, e in guida erano già quasi
 * pieni. Si fa posto così:
 *
 * - la lente in guida sta sempre nel Menu, accanto al titolo (`SchermoMenu`);
 * - in alto, per primi quelli che non possono andare altrove: Menu e «Fine»,
 *   la casa di GdAHome (nel Menu il percorso dei suoi schermi passerebbe il
 *   limite di cinque), ⏯ sulle auto senza tocchi; poi Segnala e l'audio; ⏭
 *   solo se resta posto;
 * - quello che in alto non ci sta va a lato, al posto del tasto della vista
 *   (2D/3D), che resta nel Menu, in Impostazioni → Mappa. Prima l'audio:
 *   con la casa e ⏯ insieme in alto non resta posto, e Segnala resta solo
 *   nel Menu. «Centra», a mappa spostata, non lo scalza mai nessuno: per i
 *   venti secondi in cui c'è, gli altri aspettano (e tornano da soli quando
 *   la mappa torna sull'auto).
 *
 * Dal campo, con la foto dei tasti: «sul lato sinistro devi mettere il tasto
 * con ricalcola percorso e mostrare i vari percorsi veloci breve energy
 * saver». In guida allora c'è [Tasto.PERCORSI], a lato accanto allo zoom:
 * apre le strade fra cui scegliere da dove si è (`SchermoPercorsiInGuida`).
 * Ma le due strisce erano già piene (con la casa: casa, Segnala, Menu e
 * «Fine» in alto; sposta, + e −, l'audio a lato), e «sposta» non si può
 * togliere nemmeno dove non si vede: senza, Android Auto non manda più i
 * tocchi sulla mappa. Così «percorsi» prende a lato il posto che era della
 * vista o di quello che in alto non entrava, e in alto, quando c'è un posto
 * solo, ci va l'audio (vedi [disponi]): Segnala allora resta nel Menu, dove
 * ha la sua riga a due tocchi, mentre l'audio lì è in fondo a Impostazioni.
 * È una scelta sola, l'ordine di `importanza` in [disponi]: per tenere
 * Segnala e mandare l'audio nel Menu basta scambiarli. Con la casa e ⏯
 * insieme (un'auto senza tocchi dentro GdAHome) in alto non resta posto e a
 * lato ce n'è uno: è di «percorsi», e anche l'audio resta nel Menu.
 *
 * Senza guida tutto come prima: in alto ⏯ ⏭, «Cerca», la casa e «Menu»; a lato
 * sposta, + e −, la vista (o «Centra»).
 *
 * Dal campo, in guida: «i tasti a sinistra non devono uscire, anche perché
 * devono uscire le indicazioni stradali». Sulle auto che mandano i tocchi i
 * tasti allora si tolgono ([nascosti]) e tornano per [IN_VISTA_MS] a ogni
 * tocco sulla mappa; restano il Menu, perché Android Auto vuole almeno un
 * tasto in alto, e un tasto a lato ([ridotta]).
 */
object ComandiRapidiAuto {
    enum class Tasto { MUSICA, AVANTI, CERCA, CASA, SEGNALA, AUDIO, MENU, FINE, SPOSTA, PIU, MENO, VISTA, CENTRA, PERCORSI }

    data class Disposizione(val inAlto: List<Tasto>, val sullaMappa: List<Tasto>)

    /** Quanti tasti Android Auto concede in una striscia. */
    const val MASSIMO = 4

    /** L'ordine in cui stanno, da sinistra, i tasti in alto. */
    private val ordineInAlto = listOf(
        Tasto.MUSICA,
        Tasto.AVANTI,
        Tasto.CERCA,
        Tasto.CASA,
        Tasto.SEGNALA,
        Tasto.AUDIO,
        Tasto.MENU,
        Tasto.FINE,
    )

    /**
     * I tasti. [guida]: si naviga. [musica]: ⏯ sta in alto (le auto che non
     * mandano i tocchi: altrimenti è nel lettore sulla mappa); [avanti]: c'è
     * un brano, e ⏭ ha senso. [casa]: GdANav sta dentro GdAHome. [sposta]:
     * l'auto conosce il modo «sposta» (dall'API 2). [libera]: la mappa è
     * stata spostata col dito, e il tasto della vista diventa «Centra».
     */
    fun disponi(
        guida: Boolean,
        musica: Boolean = false,
        avanti: Boolean = false,
        casa: Boolean = false,
        sposta: Boolean = true,
        libera: Boolean = false,
    ): Disposizione {
        val mappa = mutableListOf<Tasto>()
        if (sposta) mappa += Tasto.SPOSTA
        mappa += listOf(Tasto.PIU, Tasto.MENO)
        val ultimo = if (libera) Tasto.CENTRA else Tasto.VISTA
        if (!guida) {
            // Come prima: ⏭ solo senza la casa, che gli prende il posto.
            val alto = listOfNotNull(
                Tasto.MUSICA.takeIf { musica },
                Tasto.AVANTI.takeIf { musica && avanti && !casa },
                Tasto.CERCA,
                Tasto.CASA.takeIf { casa },
                Tasto.MENU,
            )
            return Disposizione(alto, mappa + ultimo)
        }
        // In guida, in ordine di importanza: chi non ha un altro posto prima.
        // L'audio prima di Segnala: a lato adesso c'è «percorsi», e quando in
        // alto resta un posto solo (con la casa, o con ⏯) ci va l'audio, che
        // nel Menu sta in fondo a Impostazioni; Segnala nel Menu ha la sua
        // riga. Per il contrario basta scambiarli qui.
        val importanza = listOfNotNull(
            Tasto.MENU,
            Tasto.FINE,
            Tasto.CASA.takeIf { casa },
            Tasto.MUSICA.takeIf { musica },
            Tasto.AUDIO,
            Tasto.SEGNALA,
            Tasto.AVANTI.takeIf { musica && avanti },
        )
        val alto = importanza.take(MASSIMO)
        // A lato: «Centra» prima di tutti; poi «percorsi», che un altro posto
        // non ce l'ha; poi quello che in alto non è entrato (non ⏭: è della
        // musica, non della mappa), l'audio per primo; la vista per ultima.
        // Sulle auto col modo «sposta» il posto è uno solo, ed è di «percorsi»
        // (di «Centra» finché la mappa è spostata).
        val avanzati = listOf(Tasto.AUDIO, Tasto.SEGNALA).filter { it in importanza.drop(MASSIMO) }
        val posto = MASSIMO - mappa.size
        val aLato = (
            listOfNotNull(Tasto.CENTRA.takeIf { libera }) +
                Tasto.PERCORSI +
                avanzati +
                listOfNotNull(Tasto.VISTA.takeIf { !libera })
            ).take(posto)
        // Disposti: quelli nuovi accanto allo zoom, la vista (o «Centra») in fondo.
        val ordinati = aLato.filter { it != ultimo } + aLato.filter { it == ultimo }
        return Disposizione(ordineInAlto.filter { it in alto }, mappa + ordinati)
    }

    /** Per quanto, in guida, i tasti restano in vista dopo un tocco sulla mappa. */
    const val IN_VISTA_MS = 10_000L

    /**
     * In guida i tasti stanno nascosti, e un tocco sulla mappa li riporta
     * per [IN_VISTA_MS]. [toccatoMs]: l'ultimo tocco (o quando la guida è
     * partita, o la mappa è tornata in cima). Solo se l'auto manda i tocchi
     * ([tocchi]): su un'auto con la sola manopola non tornerebbero più, e
     * «Fine» non si raggiungerebbe; lì restano come prima.
     */
    fun nascosti(guida: Boolean, tocchi: Boolean, toccatoMs: Long, oraMs: Long): Boolean =
        guida && tocchi && oraMs - toccatoMs >= IN_VISTA_MS

    /**
     * I tasti nascosti: in alto il solo Menu (Android Auto ne vuole almeno
     * uno), e a lato «+», con «sposta» davanti sulle auto che lo conoscono.
     *
     * A lato prima non restava niente. Dal campo: «prima era sul margine
     * sinistro, poi hai spostato la barra del menu e si è spostato anche
     * quello». Senza la striscia a lato, Android Auto rifà la disposizione:
     * il Menu va nella colonna a sinistra e la scheda del viaggio gli finisce
     * accanto, staccata dal margine. Con un tasto a lato la disposizione resta
     * quella di prima.
     *
     * E il tasto a lato dev'essere uno che si vede. Era il solo «sposta»: ma
     * sugli schermi a tocco Android Auto non lo mostra (la mappa si sposta
     * col dito), la striscia a lato restava vuota e si tornava daccapo. Dal
     * campo, con la foto, a macchina ferma: «ancora non allineati ai margini
     * sinistri le info viaggio e indicazioni». Allora c'è sempre «+», che si
     * vede su ogni auto.
     */
    fun ridotta(sposta: Boolean = true) =
        Disposizione(listOf(Tasto.MENU), listOfNotNull(Tasto.SPOSTA.takeIf { sposta }, Tasto.PIU))

    /** Il modo dell'audio dopo [adesso], come il tasto del telefono: tutto → avvisi → silenzio → tutto. */
    fun audioDopo(adesso: String): String = when (adesso) {
        "tutto" -> "avvisi"
        "avvisi" -> "silenzio"
        else -> "tutto"
    }

    /** Cosa dire, in un messaggio breve, del modo [audio] appena scelto. */
    fun frase(audio: String): String = when (audio) {
        "avvisi" -> "Audio: solo avvisi"
        "silenzio" -> "Audio: muto"
        else -> "Audio: voce e avvisi"
    }
}
