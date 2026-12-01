package it.gdanav.gdanav_app.auto

/**
 * Quanto mettere nella scheda della manovra di Android Auto, secondo quanto è
 * alto lo schermo. Solo conti: niente di Android, così si provano da soli
 * (`android/src/test/kotlin/.../auto/SchedaManovraAutoProva.kt`).
 *
 * Dal campo: «sui display piccoli in navigazione i due riquadri delle
 * indicazioni sono troppo grandi, occupano tanto spazio». Le schede le
 * disegna Android Auto, e la loro misura non la scegliamo noi; ma cresce con
 * quello che ci si mette: la frase su due righe, le corsie, l'immagine dello
 * svincolo, e sotto il «Poi» nella sua scheda. Su uno schermo basso
 * ([basso]: 800×480, o i 1920×720 larghi ma bassi) allora:
 *
 * - la frase parte dalla seconda variante, quella corta che sta su una riga
 *   («Rotonda, 2ª uscita · Via …» e non «Alla rotonda prendi la 2ª uscita
 *   in Via …»): la strada c'è già sotto, nella sua riga ([frasi]);
 * - niente immagine dello svincolo, che da sola è alta quanto mezzo schermo:
 *   l'uscita e la direzione restano nella frase ([conSvincolo]);
 * - il «Poi» solo se la manovra non ha già le corsie: le due cose insieme
 *   sono le due schede alte una sull'altra ([conPoi]).
 *
 * Sugli schermi alti tutto come prima.
 */
object SchedaManovraAuto {
    /** Sotto quest'altezza (in punti) lo schermo dell'auto è basso. */
    const val ALTEZZA_BASSA_DP = 520f

    /** Lo schermo alto [altezzaPx] pixel, a densità [densita], è basso. */
    fun basso(altezzaPx: Int, densita: Float): Boolean =
        altezzaPx > 0 && densita > 0f && altezzaPx / densita < ALTEZZA_BASSA_DP

    /** Le varianti della frase da dare all'auto, dalla più lunga che conviene. */
    fun frasi(tutte: List<String>, basso: Boolean): List<String> =
        if (basso && tutte.size > 1) tutte.drop(1) else tutte

    /** Se mettere l'immagine dello svincolo col cartello. */
    fun conSvincolo(basso: Boolean): Boolean = !basso

    /** Se mettere il «Poi», quando il telefono l'ha mandato: [conCorsie] se la manovra ha le corsie. */
    fun conPoi(basso: Boolean, conCorsie: Boolean): Boolean = !basso || !conCorsie
}
