// La segnaletica a terra solo vicino: righe e frecce delle corsie si
// disegnano entro [VICINO_M] dall'auto (e dal punto che la mappa guarda).
//
// «Il telefono si surriscalda.» Nella vista «Corsie» una tessera piena porta
// la vernice e le frecce di tutte le sue strade, anche di quelle a un
// chilometro e mezzo che non si guarderanno mai da vicino: in città erano
// 114 mila triangoli su 424 mila a ogni fotogramma, in autostrada 165 mila
// su 594 mila, e oltre i seicento metri una riga è più sottile di un pixel
// (tolte, cambiava meno di un pixel su mille). I triangoli si ordinano una
// volta per celle di [CELLA_M]; a ogni [PASSO_M] di strada si copiano
// nell'indice della geometria quelli delle celle vicine, e si disegnano
// solo quelli. Una chiamata di disegno come prima, niente geometria nuova.

/** Entro questa distanza (m) righe e frecce si disegnano sempre. */
export const VICINO_M = 600;

/**
 * Lo zoom della vista «Corsie» in marcia: da lì in su vale [VICINO_M]. Più
 * da lontano (la telecamera libera, la panoramica) a schermo ci sta più
 * strada, e il raggio cresce con lei: vedi [raggioVicino].
 */
export const ZOOM_VICINO = 17.5;

/** Il lato di una cella (m). */
export const CELLA_M = 100;

/** Ogni quanti metri di strada si rifà il conto delle celle vicine. */
export const PASSO_M = 25;

/**
 * I triangoli di una geometria ([posizioni] xyz, [indici] a tre a tre)
 * ordinati per celle di [lato] (nelle unità della geometria): gli `indici`
 * riordinati (dello stesso tipo) e le `celle`, ognuna col suo pezzo di
 * indici (`inizio`, `quanti`) e il cerchio che contiene tutti i suoi
 * triangoli (`cx`, `cy`, `r`): una riga lunga sta nella cella del suo
 * centro, ma il cerchio arriva fin dove arriva lei.
 */
export function perCelle(posizioni, indici, lato) {
  const n = Math.floor(indici.length / 3);
  const diChi = new Int32Array(n);
  const numero = new Map();
  const celle = [];
  for (let t = 0; t < n; t++) {
    const a = indici[t * 3] * 3;
    const b = indici[t * 3 + 1] * 3;
    const c = indici[t * 3 + 2] * 3;
    const x = (posizioni[a] + posizioni[b] + posizioni[c]) / 3;
    const y = (posizioni[a + 1] + posizioni[b + 1] + posizioni[c + 1]) / 3;
    const chiave = `${Math.floor(x / lato)},${Math.floor(y / lato)}`;
    let i = numero.get(chiave);
    if (i === undefined) {
      i = celle.length;
      numero.set(chiave, i);
      celle.push({ inizio: 0, quanti: 0, x0: Infinity, y0: Infinity, x1: -Infinity, y1: -Infinity });
    }
    diChi[t] = i;
    const cella = celle[i];
    cella.quanti += 3;
    for (const v of [a, b, c]) {
      const px = posizioni[v];
      const py = posizioni[v + 1];
      if (px < cella.x0) cella.x0 = px;
      if (px > cella.x1) cella.x1 = px;
      if (py < cella.y0) cella.y0 = py;
      if (py > cella.y1) cella.y1 = py;
    }
  }
  let inizio = 0;
  for (const cella of celle) {
    cella.inizio = inizio;
    inizio += cella.quanti;
  }
  const messi = new Int32Array(celle.length);
  const ordinati = new indici.constructor(n * 3);
  for (let t = 0; t < n; t++) {
    const i = diChi[t];
    const qui = celle[i].inizio + messi[i];
    ordinati[qui] = indici[t * 3];
    ordinati[qui + 1] = indici[t * 3 + 1];
    ordinati[qui + 2] = indici[t * 3 + 2];
    messi[i] += 3;
  }
  return {
    indici: ordinati,
    celle: celle.map((c) => ({ inizio: c.inizio, quanti: c.quanti, cx: (c.x0 + c.x1) / 2, cy: (c.y0 + c.y1) / 2, r: Math.hypot(c.x1 - c.x0, c.y1 - c.y0) / 2 })),
  };
}

/**
 * Le celle che arrivano entro [raggio] da uno dei [punti] (`[x, y]`, nelle
 * unità della geometria): i loro numeri, in ordine.
 */
export function celleVicine(celle, punti, raggio) {
  const vicine = [];
  for (let i = 0; i < celle.length; i++) {
    const c = celle[i];
    for (const [x, y] of punti) {
      if (Math.hypot(c.cx - x, c.cy - y) - c.r <= raggio) {
        vicine.push(i);
        break;
      }
    }
  }
  return vicine;
}

/**
 * Copia in [dove] gli indici delle celle [vicine] di [ordinata] (da
 * [perCelle]), in fila dall'inizio; restituisce quanti ne ha messi.
 */
export function copiaVicine(ordinata, vicine, dove) {
  let n = 0;
  for (const i of vicine) {
    const c = ordinata.celle[i];
    dove.set(ordinata.indici.subarray(c.inizio, c.inizio + c.quanti), n);
    n += c.quanti;
  }
  return n;
}

/**
 * Entro quanti metri si disegnano righe e frecce a questo [zoom]:
 * [VICINO_M] nella vista «Corsie» in marcia, il doppio a ogni livello di
 * zoom più lontano (da un livello più su, a schermo ci sta il doppio della
 * strada: dall'alto, a seicento metri, le righe si vedevano finire).
 */
export function raggioVicino(zoom) {
  if (!Number.isFinite(zoom)) return VICINO_M;
  return VICINO_M * 2 ** Math.max(0, ZOOM_VICINO - zoom);
}

/**
 * Se i [punti] di adesso sono abbastanza lontani da quelli dell'ultimo conto
 * ([prima]) da rifarlo: uno di più o di meno, o uno spostato di [passo].
 */
export function daRifare(prima, punti, passo = PASSO_M) {
  if (!prima || prima.length !== punti.length) return true;
  for (let i = 0; i < punti.length; i++) {
    if (Math.hypot(punti[i][0] - prima[i][0], punti[i][1] - prima[i][1]) >= passo) return true;
  }
  return false;
}
