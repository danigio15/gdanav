/**
 * Niente maschere di ritaglio per gli strati che non si vedono.
 *
 * «Il telefono si surriscalda.» MapLibre, prima di ogni strato dello stile,
 * ridisegna nello stencil le maschere delle tessere (due passate, una
 * chiamata di disegno per tessera) ogni volta che lo strato ha una sorgente
 * diversa da quello di prima — anche se lo strato è nascosto e non
 * disegnerà niente. Da vicino gli strati della mappa di sempre sono
 * nascosti (li sostituisce il 3D, vedi `stile3d.js`) ma restano nello stile,
 * mescolati agli altri: in guida erano 44 strati nascosti a fotogramma che
 * chiedevano le maschere, 80 chiamate di disegno su 660.
 *
 * Uno strato nascosto non tocca lo stencil (`renderLayer` esce subito, con
 * la stessa domanda): saltate le sue maschere, la sorgente «in maschera»
 * resta quella di prima e il primo strato visibile di un'altra sorgente le
 * ridisegna da sé. A schermo non cambia un pixel.
 *
 * `_renderTileClippingMasks` è un nome interno di MapLibre: se una versione
 * nuova non l'avesse più non si fa niente (e `maschere.test.js` lo dice).
 *
 * Restituisce `true` se la mappa è stata alleggerita.
 */
export function senzaMaschereDeiNascosti(mappa) {
  const pittore = mappa?.painter;
  const maschere = pittore?._renderTileClippingMasks;
  if (typeof maschere !== 'function' || pittore.__senzaMaschereDeiNascosti) return false;
  pittore._renderTileClippingMasks = function (strato, ...resto) {
    if (typeof strato?.isHidden === 'function' && strato.isHidden(this.transform.zoom)) return undefined;
    return maschere.call(this, strato, ...resto);
  };
  pittore.__senzaMaschereDeiNascosti = true;
  return true;
}
