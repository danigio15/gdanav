// Le case fuori dalla strada: nessun edificio sull'asfalto che si disegna.
//
// «I palazzi sono ancora disegnati sulla strada»: in città, in curva, un
// isolato in piedi sulle corsie di destra, la strada che ci entrava sotto e
// l'auto accanto al muro. Le impronte degli edifici (soprattutto quelle
// ricavate dalle foto dal satellite) e le strade non stanno sempre dove
// stanno davvero, e le difese di prima guardavano poco: le strade si
// stringono fra le case solo se il loro mezzo resta fuori dai palazzi
// (`strettaFraLeCase`, e solo per i nastri della mappa: l'asfalto della
// vista «Corsie» è largo quanto le sue corsie), e un edificio si toglie solo
// se sta per buona parte su un'autostrada o una strada principale
// (`sullaCarreggiata`). Un palazzo su una via qualunque, su un quarto della
// carreggiata o oltre il mezzo, restava lì.
//
// Qui ogni edificio a terra si guarda contro l'asfalto come si disegna: i
// nastri della mappa con le loro larghezze (anche quelli della tessera
// accanto che entrano in questa) e l'asfalto delle corsie. Se ci entra, i
// punti dei muri sull'asfalto si spingono fuori, al bordo dalla parte dove il
// palazzo sta, e un poco oltre ([ARIA_DAL_BORDO_M]): la facciata segue il
// bordo della strada, anche in curva. Se dopo resta qualcosa sulla strada (un
// palazzo di traverso, una strada che lo attraversa) o ne resta troppo poco,
// l'edificio non si fa. Contano meno le strade di servizio (un capannone che
// una di loro attraversa resta) e la punta dei vicoli ciechi ([CAPO_CIECO_M]).
//
// Costa poco: l'asfalto è in una griglia, una volta per tessera; quasi tutti
// gli edifici si guardano con pochi conti sui loro spigoli, e solo quelli
// sull'asfalto si lavorano punto per punto.

import { area, distanzaSegmento, puntoDentroPoligono } from './ritaglio.js';

/** Quanto oltre il bordo dell'asfalto finisce un muro spinto fuori (m). */
export const ARIA_DAL_BORDO_M = 0.3;
/** Un punto di un muro più vicino di così al bordo (o dentro) va spinto fuori (m). */
const VICINO_M = 0.2;
/** Un punto sta sull'asfalto se è dentro più di così (m): un muro sul bordo non conta. */
const DENTRO_M = 0.05;
/** Ogni quanto un punto lungo i muri, per seguire il bordo in curva (m). */
const PASSO_MURO_M = 1.5;
/** Lo spigolo di una strada che finisce contro un muro può entrarci di tanto (m): non si vede. */
const SPIGOLO_DENTRO_M = 0.25;
/** Ogni quanto si guarda, lungo un muro già spinto, se taglia ancora l'asfalto (m). */
const PASSO_FINE_M = 0.4;
/** Due punti più vicini di così sono uno (m). */
const UNO_SULL_ALTRO_M = 0.1;
/** Un nodo nel muro, dopo le spinte, di al più tanti punti si scioglie; più grande, l'edificio non si fa. */
const NODO_MAX_PUNTI = 12;
/** Quanto può scostarsi dal muro un punto tolto alla fine (m). */
const TOLLERANZA_M = 0.05;
/** Di un edificio ritagliato deve restare almeno questa parte dell'area… */
const RESTA_ALMENO = 0.4;
/** …e almeno tanti m². */
const RESTA_ALMENO_M2 = 10;
/** Quante volte al più si spinge un punto (fra due strade che si incrociano si spinge più volte). */
const GIRI = 8;
/** Il lato della griglia dell'asfalto (m), e il tratto più lungo di un pezzo d'asfalto. */
const CELLA = 16;
/**
 * Dove una strada finisce nel nulla (un vicolo cieco contro un palazzo, un
 * passo carraio), gli ultimi metri non contano: le mappe la fanno finire
 * dentro il cortile, e lì l'asfalto sta sotto il palazzo, non davanti.
 */
export const CAPO_CIECO_M = 12;

/**
 * L'asfalto di una tessera, per gli edifici: dei quadrilateri (due punti a
 * sinistra, due a destra) in una griglia. `nastro` ne aggiunge una fila,
 * `vicini` dà quelli attorno a un rettangolo.
 */
export function nuovoAsfalto(cella = CELLA) {
  const griglia = new Map();
  let giro = 0;
  const metti = (q) => {
    const xs = [q.a0[0], q.a1[0], q.b0[0], q.b1[0]];
    const ys = [q.a0[1], q.a1[1], q.b0[1], q.b1[1]];
    q.minx = Math.min(...xs) - VICINO_M;
    q.maxx = Math.max(...xs) + VICINO_M;
    q.miny = Math.min(...ys) - VICINO_M;
    q.maxy = Math.max(...ys) + VICINO_M;
    if (!Number.isFinite(q.minx + q.maxx + q.miny + q.maxy)) return false;
    q.visto = 0;
    for (let cx = Math.floor(q.minx / cella); cx <= Math.floor(q.maxx / cella); cx++) {
      for (let cy = Math.floor(q.miny / cella); cy <= Math.floor(q.maxy / cella); cy++) {
        const k = cx + ',' + cy;
        let l = griglia.get(k);
        if (!l) griglia.set(k, (l = []));
        l.push(q);
      }
    }
    return true;
  };
  let nastri = 0;
  return {
    /**
     * Una striscia d'asfalto: i punti del bordo a [sinistra] e a [destra]
     * (`[x, y]`, uno per punto della linea). [salta(k)]: il tratto fra il
     * punto k-1 e k non c'è. [capi]: se la strada finisce nel nulla al primo
     * o all'ultimo punto (lì gli ultimi [CAPO_CIECO_M] metri non contano).
     * [servizio]: una strada di servizio (vedi [sgomberaEdificio]).
     */
    nastro(sinistra, destra, { salta = null, capi = [false, false], servizio = false } = {}) {
      const n = Math.min(sinistra.length, destra.length);
      if (n < 2) return;
      const id = nastri++;
      // I metri lungo il mezzo, per i capi ciechi.
      const s = [0];
      for (let k = 1; k < n; k++) {
        const mx = (sinistra[k][0] + destra[k][0] - sinistra[k - 1][0] - destra[k - 1][0]) / 2;
        const my = (sinistra[k][1] + destra[k][1] - sinistra[k - 1][1] - destra[k - 1][1]) / 2;
        s.push(s[k - 1] + Math.hypot(mx, my));
      }
      // I pezzi di questo nastro, in fila: dove la fila si interrompe (o
      // finisce) il pezzo ha un capo, un bordo d'asfalto anche lui.
      let prima = null;
      const fila = (q, k, u0, u1) => {
        const attaccato = prima && ((prima.k === k && Math.abs(prima.u1 - u0) < 1e-9) || (prima.k === k - 1 && prima.u1 > 1 - 1e-9 && u0 < 1e-9));
        if (!attaccato) {
          q.capo0 = true;
          if (prima) prima.q.capo1 = true;
        }
        prima = { q, k, u1 };
      };
      const da = capi[0] ? CAPO_CIECO_M : -Infinity;
      const a = capi[1] ? s[n - 1] - CAPO_CIECO_M : Infinity;
      for (let k = 1; k < n; k++) {
        if (salta?.(k)) continue;
        // Il tratto fra [da] e [a] (un vicolo cieco perde la punta).
        const t0 = Math.max(0, (da - s[k - 1]) / Math.max(1e-9, s[k] - s[k - 1]));
        const t1 = Math.min(1, (a - s[k - 1]) / Math.max(1e-9, s[k] - s[k - 1]));
        if (t1 <= t0) continue;
        const lungo = Math.max(
          Math.hypot(sinistra[k][0] - sinistra[k - 1][0], sinistra[k][1] - sinistra[k - 1][1]),
          Math.hypot(destra[k][0] - destra[k - 1][0], destra[k][1] - destra[k - 1][1]),
        );
        // Un tratto lungo a pezzi: nella griglia ognuno sta in poche celle.
        const pezzi = Math.max(1, Math.ceil(((t1 - t0) * lungo) / cella));
        const lerp = (p, q, t) => [p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t];
        for (let j = 0; j < pezzi; j++) {
          const u0 = t0 + ((t1 - t0) * j) / pezzi;
          const u1 = t0 + ((t1 - t0) * (j + 1)) / pezzi;
          const q = {
            a0: lerp(sinistra[k - 1], sinistra[k], u0),
            a1: lerp(sinistra[k - 1], sinistra[k], u1),
            b0: lerp(destra[k - 1], destra[k], u0),
            b1: lerp(destra[k - 1], destra[k], u1),
            nastro: id,
            servizio,
            capo0: false,
            capo1: false,
          };
          if (metti(q)) fila(q, k, u0, u1);
        }
      }
      if (prima) prima.q.capo1 = true;
    },
    /** I pezzi d'asfalto che toccano il rettangolo. */
    vicini(minx, miny, maxx, maxy) {
      giro++;
      const out = [];
      for (let cx = Math.floor(minx / cella); cx <= Math.floor(maxx / cella); cx++) {
        for (let cy = Math.floor(miny / cella); cy <= Math.floor(maxy / cella); cy++) {
          for (const q of griglia.get(cx + ',' + cy) ?? []) {
            if (q.visto === giro) continue;
            q.visto = giro;
            if (q.maxx < minx || q.minx > maxx || q.maxy < miny || q.miny > maxy) continue;
            out.push(q);
          }
        }
      }
      return out;
    },
  };
}

// ── Geometria di un pezzo d'asfalto ─────────────────────────────────────

function dentroQuadro(q, x, y) {
  const P = [q.a0, q.a1, q.b1, q.b0];
  let dentro = false;
  for (let i = 0, j = 3; i < 4; j = i++) {
    const [xi, yi] = P[i];
    const [xj, yj] = P[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) dentro = !dentro;
  }
  return dentro;
}

const daA = (q, x, y) => distanzaSegmento(x, y, q.a0[0], q.a0[1], q.a1[0], q.a1[1]);
const daB = (q, x, y) => distanzaSegmento(x, y, q.b0[0], q.b0[1], q.b1[0], q.b1[1]);
/** Dal capo (se il pezzo ne ha uno lì: se no fra due pezzi non c'è un bordo). */
const daC0 = (q, x, y) => (q.capo0 ? distanzaSegmento(x, y, q.a0[0], q.a0[1], q.b0[0], q.b0[1]) : Infinity);
const daC1 = (q, x, y) => (q.capo1 ? distanzaSegmento(x, y, q.a1[0], q.a1[1], q.b1[0], q.b1[1]) : Infinity);

/** Ben dentro l'asfalto (più di [DENTRO_M] dai bordi). */
const sopra = (q, x, y) =>
  x >= q.minx && x <= q.maxx && y >= q.miny && y <= q.maxy && dentroQuadro(q, x, y) && Math.min(daA(q, x, y), daB(q, x, y), daC0(q, x, y), daC1(q, x, y)) > DENTRO_M;
/** Sull'asfalto o a meno di [VICINO_M] dal bordo: da spingere fuori. */
const tocca = (q, x, y) => x >= q.minx && x <= q.maxx && y >= q.miny && y <= q.maxy && (dentroQuadro(q, x, y) || daA(q, x, y) < VICINO_M || daB(q, x, y) < VICINO_M);

/** Da che parte della strada di [q] sta il punto: `true` dalla parte del bordo a sinistra (a). */
function aSinistra(q, x, y) {
  const m0x = (q.a0[0] + q.b0[0]) / 2;
  const m0y = (q.a0[1] + q.b0[1]) / 2;
  let dx = (q.a1[0] + q.b1[0]) / 2 - m0x;
  let dy = (q.a1[1] + q.b1[1]) / 2 - m0y;
  // (Un pezzo lungo zero: la direzione dal bordo a destra a quello a sinistra, girata.)
  if (Math.hypot(dx, dy) < 1e-9) [dx, dy] = [q.a0[1] - q.b0[1], -(q.a0[0] - q.b0[0])];
  const lato = dx * (q.a0[1] - m0y) - dy * (q.a0[0] - m0x);
  return (dx * (y - m0y) - dy * (x - m0x)) * lato >= 0;
}

/** I bordi di un pezzo: quello a sinistra, a destra, i due capi; ognuno col suo di fronte. */
const BORDI = {
  a: (q) => [q.a0, q.a1, q.b0, q.b1],
  b: (q) => [q.b0, q.b1, q.a0, q.a1],
  c0: (q) => [q.a0, q.b0, q.a1, q.b1],
  c1: (q) => [q.a1, q.b1, q.a0, q.b0],
};

/**
 * Il punto spinto fuori da [q], oltre il bordo a sinistra ([sinistra]) o a
 * destra. Con [capi] (il muro va da una parte all'altra della strada) anche
 * oltre il capo, se la strada lì finisce e il capo è più vicino: dove una
 * strada arriva fino al muro, la facciata le gira attorno.
 */
function spingi(q, x, y, sinistra, capi = false) {
  let bordo = sinistra ? 'a' : 'b';
  let d = sinistra ? daA(q, x, y) : daB(q, x, y);
  for (const [c, dc] of capi
    ? [
        ['c0', daC0(q, x, y)],
        ['c1', daC1(q, x, y)],
      ]
    : []) {
    if (dc < d) [bordo, d] = [c, dc];
  }
  const [e0, e1, o0, o1] = BORDI[bordo](q);
  const ex = e1[0] - e0[0];
  const ey = e1[1] - e0[1];
  const l2 = ex * ex + ey * ey;
  const t = l2 > 1e-12 ? Math.max(0, Math.min(1, ((x - e0[0]) * ex + (y - e0[1]) * ey) / l2)) : 0;
  const cx = e0[0] + ex * t;
  const cy = e0[1] + ey * t;
  // Fuori: lontano dal bordo di fronte.
  const fx = (e0[0] + e1[0] - o0[0] - o1[0]) / 2;
  const fy = (e0[1] + e1[1] - o0[1] - o1[1]) / 2;
  let nx;
  let ny;
  if (l2 > 1e-12) {
    const l = Math.sqrt(l2);
    nx = -ey / l;
    ny = ex / l;
    if (nx * fx + ny * fy < 0) {
      nx = -nx;
      ny = -ny;
    }
  } else {
    const l = Math.hypot(fx, fy) || 1;
    nx = fx / l;
    ny = fy / l;
  }
  return [cx + nx * ARIA_DAL_BORDO_M, cy + ny * ARIA_DAL_BORDO_M];
}

/** Se i segmenti p-q e r-s si incrociano davvero (non solo si toccano). */
function siIncrociano(p, q, r, s) {
  const o = (a, b, c) => (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
  const d1 = o(p, q, r);
  const d2 = o(p, q, s);
  const d3 = o(r, s, p);
  const d4 = o(r, s, q);
  const e = 1e-9;
  return ((d1 > e && d2 < -e) || (d1 < -e && d2 > e)) && ((d3 > e && d4 < -e) || (d3 < -e && d4 > e));
}

/**
 * Se gli anelli (`[[x, y], …]`, il contorno e i cortili) stanno fuori
 * dall'asfalto [cand]: nessun punto sopra, nessun muro che lo attraversa,
 * nessun pezzo d'asfalto chiuso dentro l'edificio.
 */
function fuoriDallAsfalto(anelli, cand) {
  for (const r of anelli) {
    for (const [x, y] of r) for (const q of cand) if (sopra(q, x, y)) return false;
  }
  for (const r of anelli) {
    for (let i = 0; i < r.length; i++) {
      const p = r[i];
      const s = r[(i + 1) % r.length];
      const minx = Math.min(p[0], s[0]);
      const maxx = Math.max(p[0], s[0]);
      const miny = Math.min(p[1], s[1]);
      const maxy = Math.max(p[1], s[1]);
      for (const q of cand) {
        if (q.maxx < minx || q.minx > maxx || q.maxy < miny || q.miny > maxy) continue;
        if (siIncrociano(p, s, q.a0, q.a1) || siIncrociano(p, s, q.b0, q.b1) || siIncrociano(p, s, q.a0, q.b0) || siIncrociano(p, s, q.a1, q.b1)) return false;
      }
    }
  }
  for (const q of cand) {
    for (const v of [q.a0, q.a1, q.b0, q.b1]) if (puntoDentroPoligono(v[0], v[1], anelli)) return false;
  }
  return true;
}

/** Se l'anello si incrocia con sé stesso. */
function siAttorciglia(p) {
  const n = p.length;
  for (let i = 0; i < n; i++) {
    const a = p[i];
    const b = p[(i + 1) % n];
    for (let j = i + 2; j < n; j++) {
      if (i === 0 && j === n - 1) continue;
      if (siIncrociano(a, b, p[j], p[(j + 1) % n])) return true;
    }
  }
  return false;
}

/**
 * Un anello coi punti sull'asfalto spinti fuori: `{pts, muro}`, lo stesso
 * [anello] se non ne ha, `null` se non si può (tutto sull'asfalto, o un
 * punto che non trova una via d'uscita).
 */
function sgomberaAnello(anello, cand) {
  const { pts, muro } = anello;
  // Un punto ogni [PASSO_MURO_M] lungo i muri: `e` è il muro da cui viene.
  const P = [];
  pts.forEach(([x, y], i) => {
    P.push({ x, y, e: i, vero: true });
    const [x1, y1] = pts[(i + 1) % pts.length];
    const n = Math.floor(Math.hypot(x1 - x, y1 - y) / PASSO_MURO_M);
    for (let j = 1; j < n; j++) P.push({ x: x + ((x1 - x) * j) / n, y: y + ((y1 - y) * j) / n, e: i, vero: false });
  });
  const n = P.length;
  const sulla = P.map((p) => cand.some((q) => tocca(q, p.x, p.y)));
  if (!sulla.includes(false)) return null;
  // Per ogni punto sull'asfalto, i primi punti fuori prima e dopo, lungo il
  // muro: dove l'edificio esce dalla strada. Da che parte stanno dice da che
  // parte spingere.
  const prima = new Array(n);
  const dopo = new Array(n);
  let ultimo = sulla.lastIndexOf(false);
  for (let i = 0; i < n; i++) {
    if (!sulla[i]) ultimo = i;
    prima[i] = ultimo;
  }
  ultimo = sulla.indexOf(false);
  for (let i = n - 1; i >= 0; i--) {
    if (!sulla[i]) ultimo = i;
    dopo[i] = ultimo;
  }
  /** Da che parte della strada [nastro] sta il punto [p]: guardando il suo pezzo più vicino. */
  const parte = (nastro, p) => {
    let meglio = null;
    let d = Infinity;
    for (const q of cand) {
      if (q.nastro !== nastro) continue;
      const dd = distanzaSegmento(p.x, p.y, (q.a0[0] + q.b0[0]) / 2, (q.a0[1] + q.b0[1]) / 2, (q.a1[0] + q.b1[0]) / 2, (q.a1[1] + q.b1[1]) / 2);
      if (dd < d) [d, meglio] = [dd, q];
    }
    return aSinistra(meglio, p.x, p.y);
  };
  /**
   * [x, y] spinto fuori da tutto l'asfalto, `null` se non esce. Da che parte
   * della strada di ogni pezzo lo dicono i due punti [pa] e [pd] (fuori):
   * se stanno dalla stessa parte lì; se no (il muro attraversa la strada)
   * dalla parte del più vicino, o oltre il capo della strada.
   */
  const fuoriDa = (x, y, pa, pd) => {
    const x0 = x;
    const y0 = y;
    for (let g = 0; g < GIRI; g++) {
      const q = cand.find((c) => tocca(c, x, y));
      if (!q) return [x, y];
      const sa = parte(q.nastro, pa);
      const sd = parte(q.nastro, pd);
      const sinistra = sa === sd ? sa : Math.hypot(pa.x - x0, pa.y - y0) <= Math.hypot(pd.x - x0, pd.y - y0) ? sa : sd;
      [x, y] = spingi(q, x, y, sinistra, sa !== sd);
    }
    return null;
  };
  const mosso = new Array(n).fill(false);
  for (let i = 0; i < n; i++) {
    if (!sulla[i]) continue;
    const pa = P[prima[i]];
    const pd = P[dopo[i]];
    const xy = fuoriDa(P[i].x, P[i].y, pa, pd);
    if (!xy) return null;
    [P[i].x, P[i].y] = xy;
    mosso[i] = true;
  }
  // Si tengono i punti veri, quelli spinti e i loro vicini; poi, lungo i
  // muri spinti, solo quelli che servono a seguire la curva.
  let tenuti = [];
  for (let i = 0; i < n; i++) {
    if (P[i].vero || mosso[i] || mosso[(i + n - 1) % n] || mosso[(i + 1) % n]) tenuti.push({ ...P[i], mosso: mosso[i] });
  }
  const sfoltiti = [];
  for (let i = 0; i < tenuti.length; ) {
    const a = tenuti[i];
    sfoltiti.push(a);
    // Fin dove si arriva dritti da [a], togliendo solo punti spinti (non quelli veri).
    let j = i + 1;
    while (j + 1 < tenuti.length && tenuti[j].mosso && !tenuti[j].vero && tenuti[j].e === a.e) {
      const b = tenuti[j + 1];
      let dritto = true;
      for (let k = i + 1; k <= j && dritto; k++) dritto = distanzaSegmento(tenuti[k].x, tenuti[k].y, a.x, a.y, b.x, b.y) < TOLLERANZA_M;
      if (!dritto) break;
      j++;
    }
    i = j;
  }
  tenuti = sfoltiti;
  /* Fra due punti fuori il muro può ancora tagliare l'asfalto: lo spigolo
   * di una strada che piega verso il palazzo, fra due punti a un metro e
   * mezzo. Lì si mettono dei punti in più, spinti fuori anche loro, dalla
   * parte dei due capi. */
  let toccato = sulla.includes(true);
  for (let giro = 0; giro < 3; giro++) {
    const altri = [];
    let aggiunti = false;
    for (let i = 0; i < tenuti.length; i++) {
      const a = tenuti[i];
      const b = tenuti[(i + 1) % tenuti.length];
      altri.push(a);
      const m = Math.ceil(Math.hypot(b.x - a.x, b.y - a.y) / PASSO_FINE_M);
      for (let j = 1; j < m; j++) {
        const x = a.x + ((b.x - a.x) * j) / m;
        const y = a.y + ((b.y - a.y) * j) / m;
        if (!cand.some((q) => tocca(q, x, y))) continue;
        const xy = fuoriDa(x, y, a, b);
        if (!xy) return null;
        altri.push({ x: xy[0], y: xy[1], e: a.e, vero: false, mosso: true });
        aggiunti = true;
      }
    }
    tenuti = altri;
    if (!aggiunti) break;
    toccato = true;
  }
  if (!toccato) return anello;
  tenuti = senzaNodi(tenuti);
  if (!tenuti || tenuti.length < 3) return null;
  return { pts: tenuti.map((p) => [p.x, p.y]), muro: tenuti.map((p) => muro[p.e]) };
}

/**
 * L'anello [p] (`{x, y, e}`) senza i piccoli nodi che lasciano i punti
 * spinti attorno a uno spigolo (due tratti che si incrociano a pochi punti
 * di distanza: resta il punto d'incrocio), né punti uno sull'altro; `null`
 * se il nodo è grande (allora l'edificio è proprio di traverso).
 */
function senzaNodi(p) {
  const vicini = (q) => q.filter((a, i) => {
    const b = q[(i + 1) % q.length];
    return q.length < 4 || Math.hypot(a.x - b.x, a.y - b.y) > UNO_SULL_ALTRO_M;
  });
  p = vicini(p);
  for (let giro = 0; giro < 40; giro++) {
    const n = p.length;
    let trovato = null;
    for (let i = 0; i < n && !trovato; i++) {
      const a = [p[i].x, p[i].y];
      const b = [p[(i + 1) % n].x, p[(i + 1) % n].y];
      for (let j = i + 2; j < n; j++) {
        if (i === 0 && j === n - 1) continue;
        if (siIncrociano(a, b, [p[j].x, p[j].y], [p[(j + 1) % n].x, p[(j + 1) % n].y])) {
          trovato = [i, j];
          break;
        }
      }
    }
    if (!trovato) return p;
    const [i, j] = trovato;
    const dentro = j - i;
    if (Math.min(dentro, n - dentro) > NODO_MAX_PUNTI) return null;
    // Il punto d'incrocio.
    const a = p[i];
    const b = p[(i + 1) % n];
    const c = p[j];
    const d = p[(j + 1) % n];
    const den = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x);
    const t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / den;
    const X = { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, vero: false, mosso: true };
    // Si toglie il giro più corto: da i+1 a j, o il resto.
    p = dentro <= n - dentro ? [...p.slice(0, i + 1), { ...X, e: c.e }, ...p.slice(j + 1)] : [{ ...X, e: a.e }, ...p.slice(i + 1, j + 1)];
    p = vicini(p);
    if (p.length < 3) return null;
  }
  return null;
}

/**
 * Come [fuoriDallAsfalto], ma senza badare ai centimetri: nessun punto dei
 * muri (uno ogni [PASSO_FINE_M]) più di [DENTRO_M] dentro l'asfalto, e
 * nessuno spigolo d'asfalto più di [SPIGOLO_DENTRO_M] dentro l'edificio.
 */
function benFuoriDallAsfalto(anelli, cand) {
  for (const r of anelli) {
    for (let i = 0; i < r.length; i++) {
      const [ax, ay] = r[i];
      const [bx, by] = r[(i + 1) % r.length];
      const m = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / PASSO_FINE_M));
      for (let j = 0; j < m; j++) {
        const x = ax + ((bx - ax) * j) / m;
        const y = ay + ((by - ay) * j) / m;
        for (const q of cand) if (sopra(q, x, y)) return false;
      }
    }
  }
  for (const q of cand) {
    for (const [x, y] of [q.a0, q.a1, q.b0, q.b1]) {
      if (!puntoDentroPoligono(x, y, anelli)) continue;
      let d = Infinity;
      for (const r of anelli) for (let i = 0; i < r.length; i++) d = Math.min(d, distanzaSegmento(x, y, r[i][0], r[i][1], r[(i + 1) % r.length][0], r[(i + 1) % r.length][1]));
      if (d > SPIGOLO_DENTRO_M) return false;
    }
  }
  return true;
}

/**
 * L'edificio [anelli] (`[{pts, muro}]`: il contorno, poi i cortili; i
 * punti in metri della tessera, `muro[i]` se il lato dal punto i al dopo si
 * disegna) fuori dall'asfalto [asfalto] (vedi [nuovoAsfalto]): gli stessi
 * [anelli] se non ci entra, degli anelli nuovi ritagliati al bordo della
 * strada, o `null` se non si deve fare.
 *
 * Le strade di servizio contano meno: un capannone che una di loro
 * attraversa (un passo carraio, un piazzale disegnato sotto la tettoia)
 * resta com'è; se basta, lo si ritaglia al bordo come per le altre.
 */
export function sgomberaEdificio(anelli, asfalto) {
  const fuori = anelli[0]?.pts;
  if (!fuori?.length) return anelli;
  let minx = Infinity;
  let miny = Infinity;
  let maxx = -Infinity;
  let maxy = -Infinity;
  for (const [x, y] of fuori) {
    minx = Math.min(minx, x);
    maxx = Math.max(maxx, x);
    miny = Math.min(miny, y);
    maxy = Math.max(maxy, y);
  }
  const cand = asfalto.vicini(minx, miny, maxx, maxy);
  if (!cand.length || fuoriDallAsfalto(anelli.map((a) => a.pts), cand)) return anelli;
  // Spinto fuori un punto può finire sull'asfalto di un'altra strada lì
  // accanto: anche quello conta.
  const largo = Math.max(12, Math.min(40, Math.max(maxx - minx, maxy - miny) / 4));
  const attorno = asfalto.vicini(minx - largo, miny - largo, maxx + largo, maxy + largo);
  const fatto = ritaglia(anelli, attorno);
  if (fatto || !attorno.some((q) => q.servizio)) return fatto;
  // Senza le strade di servizio: ritagliato dalle altre, o com'era.
  const vere = attorno.filter((q) => !q.servizio);
  if (fuoriDallAsfalto(anelli.map((a) => a.pts), vere)) return anelli;
  return ritaglia(anelli, vere);
}

/** Gli [anelli] ritagliati fuori dall'asfalto [attorno], o `null`. */
function ritaglia(anelli, attorno) {
  const fuori = anelli[0].pts;
  const nuovi = [];
  for (const [k, a] of anelli.entries()) {
    const r = sgomberaAnello(a, attorno);
    if (r) nuovi.push(r);
    // Un cortile tutto sulla strada non c'è più; il contorno sì che serve.
    else if (!k) return null;
  }
  const prima = Math.abs(area(fuori));
  const dopo = Math.abs(area(nuovi[0].pts));
  if (dopo < RESTA_ALMENO * prima || dopo < RESTA_ALMENO_M2) return null;
  if (nuovi.some((a) => !anelli.includes(a) && siAttorciglia(a.pts))) return null;
  if (!benFuoriDallAsfalto(nuovi.map((a) => a.pts), attorno)) return null;
  return nuovi;
}
