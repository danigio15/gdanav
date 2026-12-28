package it.gdanav.gdanav_app.auto

/**
 * Le statistiche del viaggio sullo schermo dell'auto: quanta strada, da
 * quanto, a che velocità, il consumo e i costi fin qui.
 *
 * Dal campo, davanti alle «Statistiche di guida» del navigatore di serie:
 * «statistiche di viaggio così, aggiungendo i costi», «aggiungendo i km».
 * I numeri li fa il telefono (`StatisticheViaggio`), gli stessi della sua
 * scheda e del riepilogo all'arrivo; qui si mettono in righe.
 *
 * Solo conti e frasi, senza Android: si prova con `StatisticheInAutoProva.kt`.
 */
object StatisticheInAuto {
    data class Statistiche(
        val distanza: String,
        val resta: String? = null,
        val durata: String? = null,
        val massima: String? = null,
        val media: String? = null,
        val consumo: String? = null,
        /** (cosa, quanto), col totale in fondo. */
        val costi: List<Pair<String, String>> = emptyList(),
    )

    private fun frase(m: Map<*, *>, chiave: String) = (m[chiave] as? String)?.trim()?.takeIf { it.isNotEmpty() }

    /** Quello che manda il telefono col cruscotto; `null` senza una guida, o da un'app di prima. */
    fun leggi(dati: Any?): Statistiche? {
        val m = dati as? Map<*, *> ?: return null
        val distanza = frase(m, "distanza") ?: return null
        return Statistiche(
            distanza = distanza,
            resta = frase(m, "resta"),
            durata = frase(m, "durata"),
            massima = frase(m, "massima"),
            media = frase(m, "media"),
            consumo = frase(m, "consumo"),
            costi = (m["costi"] as? List<*>).orEmpty().mapNotNull { r ->
                val coppia = (r as? List<*>)?.filterIsInstance<String>()
                if (coppia == null || coppia.size != 2 || coppia.any { it.isBlank() }) null else coppia[0] to coppia[1]
            },
        )
    }

    const val TITOLO = "Statistiche di viaggio"
    const val SENZA_PREZZI = "Metti i prezzi nelle opzioni dell'auto, sul telefono, per vederli."

    /**
     * Le righe (titolo, testo), al più [limite] (quante ne mostra l'auto):
     * la strada, il tempo con le velocità, il consumo, i costi. I costi sono
     * l'ultima e non si perdono: se le righe sono troppe se ne va il consumo.
     */
    fun righe(s: Statistiche, limite: Int): List<Pair<String, String>> {
        val strada = "${s.distanza} percorsi" to (s.resta?.let { "Ne restano $it" } ?: "")
        val velocita = listOfNotNull(s.media?.let { "Media $it" }, s.massima?.let { "massima $it" }).joinToString(" · ")
        val tempo = s.durata?.let { "In viaggio da $it" to velocita } ?: if (velocita.isEmpty()) null else "Velocità" to velocita
        val consumo = s.consumo?.let { "Consumo" to it }
        val totale = s.costi.lastOrNull()?.takeIf { it.first == "Totale" }?.second
        val voci = (if (totale != null) s.costi.dropLast(1) else s.costi).joinToString(" · ") { "${it.first} ${it.second}" }
        val costi = when {
            s.costi.isEmpty() -> "Costi fin qui" to SENZA_PREZZI
            totale != null -> "Costi fin qui: $totale" to voci
            else -> "Costi fin qui" to voci
        }
        val tutte = listOfNotNull(strada, tempo, consumo, costi)
        val n = limite.coerceAtLeast(1)
        return if (tutte.size <= n) tutte else tutte.take(n - 1) + tutte.last()
    }
}
