package it.gdanav.gdanav_app.auto

import java.util.Locale

/**
 * «Quanto hai speso?» sull'auto, dopo una ricarica fatta in viaggio.
 *
 * Dal campo: «non fa inserire il costo della ricarica per calcolare il costo
 * del viaggio». La domanda c'era solo sul telefono, che in macchina sta in
 * tasca. Qui la parte senza Android — cosa si legge dal telefono, cosa si
 * scrive sullo schermo, e come si capisce l'importo scritto — per provarla
 * senza l'auto; gli schermi sono [SchermoSpesa] e [SchermoImporto].
 */
object SpesaInAuto {
    /**
     * La ricarica di cui si chiede la spesa: [i] è il suo posto fra quelle
     * del viaggio (torna al telefono con l'importo), [dove] la colonnina o
     * «Ricarica per strada», [stima] gli euro dalla tariffa, se si sa.
     */
    data class Ricarica(val i: Int, val dove: String, val kwh: Double, val stima: Double?)

    /** Dal telefono: `{i, dove, kwh, stima}`; vuoto, niente da chiedere. */
    fun leggi(dati: Any?): Ricarica? {
        val m = dati as? Map<*, *> ?: return null
        val i = (m["i"] as? Number)?.toInt() ?: return null
        val kwh = (m["kwh"] as? Number)?.toDouble() ?: return null
        if (i < 0 || !kwh.isFinite() || kwh <= 0) return null
        val stima = (m["stima"] as? Number)?.toDouble()?.takeIf { it.isFinite() && it > 0 }
        return Ricarica(i, (m["dove"] as? String)?.trim().orEmpty(), kwh, stima)
    }

    /**
     * Quale domanda è. Si apre una volta in viaggio, alla prima fermata, e
     * una all'arrivo ([allArrivo]) se non si è ancora risposto: non a ogni
     * semaforo.
     */
    fun chiave(r: Ricarica, allArrivo: Boolean = false): String =
        "${r.i}/${numero(r.kwh, 1)}${if (allArrivo) "/arrivo" else ""}"

    /** Aperta, resta solo da fermi e finché la domanda è quella: ripartiti, la mappa. */
    fun daChiudere(mostrata: Ricarica, ora: Ricarica?, daFermi: Boolean): Boolean =
        !daFermi || ora == null || chiave(ora) != chiave(mostrata)

    /**
     * Quando aprire la domanda sopra la mappa: c'è, non è già stata aperta
     * ([giaChiesta]), si è fermi (in marcia la tastiera dell'auto non c'è) e
     * davanti c'è la mappa o il riepilogo dell'arrivo, non uno schermo aperto
     * da chi guida.
     */
    fun daAprire(
        r: Ricarica?,
        giaChiesta: Set<String>,
        daFermi: Boolean,
        sopraLaMappa: Boolean,
        allArrivo: Boolean = false,
    ): Boolean = r != null && chiave(r, allArrivo) !in giaChiesta && daFermi && sopraLaMappa

    /** «Hai ricaricato 32 kWh a Area 60. Quanto hai speso?» */
    fun domanda(r: Ricarica): String {
        val dove = if (r.dove.isEmpty() || r.dove == "Ricarica per strada") "" else " a ${r.dove}"
        val stima = r.stima?.let { " Dalla tariffa: circa ${importo(it)}." } ?: ""
        return "Hai ricaricato ${numero(r.kwh, 0)} kWh$dove. Quanto hai speso?$stima"
    }

    /** «18,50 €». */
    fun importo(euro: Double): String = "${numero(euro, 2)} €"

    /**
     * L'importo scritto (o dettato) sull'auto: «18,50», «18.5», «18 €»,
     * «18 euro». `null` se non è un importo: lì si richiede.
     */
    fun euro(testo: String): Double? {
        val pulito = testo.lowercase(Locale.ITALY)
            .replace("€", "")
            .replace("euro", "")
            .filterNot { it.isWhitespace() || it == '\u00a0' }
            .replace(',', '.')
        if (!IMPORTO.matches(pulito)) return null
        return pulito.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 && it <= MASSIMO }
    }

    private fun numero(n: Double, decimali: Int): String = String.format(Locale.ITALY, "%.${decimali}f", n)

    private val IMPORTO = Regex("""\d{1,4}(\.\d{1,2})?""")

    /** Oltre non è una ricarica: è un numero sbagliato. */
    private const val MASSIMO = 500.0
}
