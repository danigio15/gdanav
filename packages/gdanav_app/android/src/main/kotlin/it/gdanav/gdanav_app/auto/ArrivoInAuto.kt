package it.gdanav.gdanav_app.auto

/**
 * Quando aprire sull'auto la schermata del riepilogo dell'arrivo
 * ([SchermoRiepilogoArrivo]), con «Fine».
 */
internal object ArrivoInAuto {
    /**
     * Si apre se c'è un riepilogo ([arrivo]), la guida è finita ([inGuida]
     * falso) e non è già aperto ([giaMostrato]). Il riepilogo arriva dal
     * telefono un attimo prima della guida finita: lì non si apre, e non si
     * segna come aperto, così si apre al giro dopo.
     */
    fun <T : Any> daAprire(arrivo: T?, giaMostrato: T?, inGuida: Boolean): Boolean =
        arrivo != null && giaMostrato == null && !inGuida

    /** Il riepilogo da segnare come aperto dopo questo giro (vedi [daAprire]). */
    fun <T : Any> mostrato(arrivo: T?, giaMostrato: T?, inGuida: Boolean): T? = when {
        arrivo == null -> null
        daAprire(arrivo, giaMostrato, inGuida) -> arrivo
        else -> giaMostrato
    }
}
