package it.gdanav.gdanav_app.auto

/**
 * Le aree di servizio che restano sul percorso, come le manda il telefono
 * col cruscotto: i cartelli verdi sopra la mappa dell'auto e l'elenco che si
 * apre toccandoli.
 *
 * Dal campo, davanti al navigatore di serie dell'auto: «riusciamo a farlo
 * così, le informazioni autogrill, e se clicchi ti fa vedere tutti quelli
 * lungo il tragitto». Sul telefono sono `CartelloArea` e l'elenco delle
 * aree; qui gli stessi dati, già scritti dal telefono (nome breve, quanto
 * manca, i servizi nell'ordine dei cartelli veri).
 *
 * Solo conti e frasi, senza Android: si prova con `AreeInAutoProva.kt`.
 */
object AreeInAuto {
    /** Un cartello: il nome, quanto manca («12 km», «600 m»), i servizi, e GPL o metano. */
    data class Cartello(
        val nome: String,
        val distanza: String,
        val servizi: List<String> = emptyList(),
        val carburanti: String? = null,
    )

    /**
     * [tutte] quelle che restano (al più quante ne manda il telefono),
     * [rimaste] quante sono davvero, [inVista] quante tenerne sopra la mappa
     * adesso: zero finché la prima è lontana.
     */
    data class Aree(val tutte: List<Cartello> = emptyList(), val rimaste: Int = 0, val inVista: Int = 0)

    /** I servizi che il telefono nomina, nell'ordine dei cartelli. */
    val SERVIZI = listOf("ricarica", "parcheggio", "carburante", "ristorante", "bar", "bagni", "market")

    /** Il nome dell'immagine di un servizio, fra quelle mandate dal telefono. */
    fun immagine(servizio: String) = "cartello-$servizio"

    /** Il nome dell'immagine del tasto delle statistiche. */
    const val IMMAGINE_STATISTICHE = "cartello-statistiche"

    /**
     * Quello che manda il telefono: `aree` (l'elenco), `aree_rimaste`,
     * `aree_cartelli`. Un'app di prima non manda niente: nessun cartello.
     * Un'area senza nome o senza distanza non si mostra; un servizio che
     * quest'auto non conosce si salta.
     */
    fun leggi(elenco: Any?, rimaste: Any?, inVista: Any?): Aree {
        val tutte = (elenco as? List<*>).orEmpty().mapNotNull { voce ->
            val m = voce as? Map<*, *> ?: return@mapNotNull null
            val nome = (m["nome"] as? String)?.trim().orEmpty()
            val distanza = (m["distanza"] as? String)?.trim().orEmpty()
            if (nome.isEmpty() || distanza.isEmpty()) return@mapNotNull null
            Cartello(
                nome = nome,
                distanza = distanza,
                servizi = (m["servizi"] as? List<*>).orEmpty().filterIsInstance<String>().filter { it in SERVIZI },
                carburanti = (m["carburanti"] as? String)?.trim()?.takeIf { it.isNotEmpty() },
            )
        }
        return Aree(
            tutte = tutte,
            rimaste = ((rimaste as? Number)?.toInt() ?: tutte.size).coerceAtLeast(tutte.size),
            inVista = ((inVista as? Number)?.toInt() ?: 0).coerceIn(0, tutte.size),
        )
    }

    /** Quanti cartelli al più sopra la mappa. */
    const val CARTELLI = 2

    /**
     * Quanti cartelli mettere sopra la mappa: quelli che dice il telefono,
     * mai più di [CARTELLI] né di quanti ce ne stanno ([posto]); uno solo
     * quando sopra il tachimetro c'è già la sosta programmata ([conSosta]).
     */
    fun daMostrare(aree: Aree, posto: Int, conSosta: Boolean): Int =
        minOf(aree.inVista, CARTELLI, posto.coerceAtLeast(0), if (conSosta) 1 else CARTELLI)

    /** I km in due pezzi, il numero grande e l'unità piccola: («28», «km»), («600», «m»). */
    fun inDue(distanza: String): Pair<String, String> {
        val spazio = distanza.lastIndexOf(' ')
        return if (spazio < 0) distanza to "" else distanza.substring(0, spazio) to distanza.substring(spazio + 1)
    }

    /** Il titolo dell'elenco, come sul telefono. */
    fun titolo(rimaste: Int) = when (rimaste) {
        0 -> "Aree di servizio"
        1 -> "1 area di servizio rimasta"
        else -> "$rimaste aree di servizio rimaste"
    }

    const val NESSUNA = "Nessuna area di servizio rimasta sul percorso."

    /** La riga dell'elenco: «Colle Est · 12 km». */
    fun riga(c: Cartello) = "${c.nome} · ${c.distanza}"

    /**
     * Quello che c'è, a parole: «Ricarica · Carburante (GPL) · Ristorante ·
     * Bar · Bagni · Market». Il parcheggio non si dice: c'è sempre.
     */
    fun servizi(c: Cartello): String = c.servizi.mapNotNull { s ->
        when (s) {
            "ricarica" -> "Ricarica"
            "carburante" -> c.carburanti?.let { "Carburante ($it)" } ?: "Carburante"
            "ristorante" -> "Ristorante"
            "bar" -> "Bar"
            "bagni" -> "Bagni"
            "market" -> "Market"
            else -> null
        }
    }.joinToString(" · ")
}
