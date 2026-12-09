// L'altezza delle strade: i ponti al loro livello, le rampe in salita.
//
// Le tessere vettoriali non hanno quote: dicono solo che una strada è un
// ponte (`brunnel=bridge`) e a che livello sta (`layer`). Qui si fa il grafo
// delle strade, si fissano i ponti a [ALTEZZA_LIVELLO] metri per livello e
// la terra a zero, e le rampe in mezzo si trovano da sole: ogni nodo libero
// è la media dei vicini (rilassamento armonico), entro la distanza che una
// pendenza del [PENDENZA] serve per arrivare in quota. È il prototipo
// approvato (`build.mjs`), fatto una tessera alla volta.

// Otto metri per livello: con l'impalcato spesso [SPESSORE_IMPALCATO] restano
// quasi sei metri di luce, e da dietro l'auto il vuoto sotto il ponte si vede.
export const ALTEZZA_LIVELLO = 8.0;
export const PENDENZA = 0.055;
/** Al più così ripida, la salita che arriva a un punto che sta a terra (una rotonda). */
export const PENDENZA_MAX = 0.1;
/** Fin dove una carreggiata che diventa un ponte non resta a terra allo svincolo. */
const PONTE_VICINO_M = 150;
/** Al più così lungo, il tratto a terra fra due ponti della stessa superstrada che resta in quota (un rilevato). */
export const RILEVATO_M = 450;
/** Due strade attaccate entro tanti metri, se si incrociano in pianta, si stanno unendo. */
const ATTACCATE_M = 50;
/** Lo spessore dell'impalcato di un ponte, dall'asfalto al ventre. */
export const SPESSORE_IMPALCATO = 1.9;
/** Dove un ponte scavalca una strada, quanto sta sopra di lei: cinque metri di luce e l'impalcato. */
export const SCAVALCO_M = 5.1 + SPESSORE_IMPALCATO;
const PASSO_FITTO = 6; // metri fra due nodi lungo le strade grandi
const PASSO_RADO = 12; // e lungo le piccole

export const CLASSI_STRADE = new Set(['motorway', 'trunk', 'primary', 'secondary', 'tertiary', 'minor', 'service', 'rail']);

/** Quanto è larga una strada (in metri), dalla classe e da come è fatta. */
export function larghezzaStrada(p) {
  const larghe = { motorway: 11.5, trunk: 10.5, primary: 9, secondary: 8, tertiary: 7, minor: 5.5, service: 4, rail: 4.2 };
  const rampa = p.ramp === 1 || p.ramp === '1' || p.ramp === true;
  let w = larghe[p.class] ?? 5;
  if (rampa) w = p.class === 'motorway' || p.class === 'trunk' ? 6.5 : 6;
  else if ((p.class === 'primary' || p.class === 'secondary') && p.oneway) w *= 0.75;
  else if ((p.class === 'motorway' || p.class === 'trunk') && !p.oneway) w *= 1.8;
  if (p.class === 'service' && p.service === 'parking_aisle') w = 3.5;
  return w;
}

/** Il livello di una strada: almeno 1 per un ponte, 0 per una galleria. */
export function livelloStrada(p) {
  // Un ponte senza layer (o con un layer storto: 0, negativo, non un numero)
  // sta al primo livello; più di cinque livelli non ce ne sono.
  if (p.brunnel === 'bridge') return Math.min(5, Math.max(1, Math.round(+(p.layer ?? 1)) || 1));
  if (p.brunnel === 'tunnel') return 0;
  // Fuori dai ponti un layer positivo è quasi sempre un rilevato o un errore:
  // a terra (le rampe salgono da sole verso il ponte a cui si attaccano).
  return 0;
}

/**
 * Quanto è alto sulla valle un viadotto lungo [metri] (da un capo all'altro):
 * 4,5 m ogni cento, fra 10 e 60; 0 sotto i 200 m (lì vale il livello).
 */
export function altezzaViadotto(metri) {
  if (!(metri >= 200)) return 0;
  return Math.max(10, Math.min(60, metri * 0.045));
}

/** L'altezza di un ponte di quel livello. */
export const altezzaLivello = (livello) => (livello > 0 ? livello * ALTEZZA_LIVELLO : 0);

/**
 * Le estremità tagliate sui bordi delle tessere si uniscono: due strade che
 * escono da tessere vicine nello stesso punto (entro 4 pixel) diventano una.
 * [strade]: `{p, g}` con `g` in pixel globali (tx*4096+px).
 *
 * Solo strade dello stesso genere (livello, ponte, galleria): sono i due
 * pezzi della stessa via. Allo svincolo di una tangenziale il bordo passava
 * dove un viadotto al terzo livello corre proprio sopra una rampa a terra, a
 * un metro in pianta: i quattro capi diventavano un nodo solo, e la rampa
 * saliva a ventiquattro metri («una salita con strade in mezzo»).
 */
export function uniscIBordi(strade, estensione = 4096) {
  const pts = [];
  for (const r of strade) {
    const genere = `${livelloStrada(r.p)}${r.p.brunnel === 'tunnel' ? 'g' : ''}${r.p.class === 'rail' ? 'f' : ''}|`;
    for (const fine of [r.g[0], r.g[r.g.length - 1]]) {
      if (Math.abs(fine[0] / estensione - Math.round(fine[0] / estensione)) < 1e-9) {
        pts.push({ riga: genere + 'x' + fine[0], lungo: fine[1], pt: fine });
      } else if (Math.abs(fine[1] / estensione - Math.round(fine[1] / estensione)) < 1e-9) {
        pts.push({ riga: genere + 'y' + fine[1], lungo: fine[0], pt: fine });
      }
    }
  }
  pts.sort((a, b) => (a.riga < b.riga ? -1 : a.riga > b.riga ? 1 : a.lungo - b.lungo));
  let i = 0;
  let unite = 0;
  while (i < pts.length) {
    let j = i + 1;
    while (j < pts.length && pts[j].riga === pts[i].riga && pts[j].lungo - pts[j - 1].lungo < 4) j++;
    if (j - i > 1) {
      const m = pts.slice(i, j).reduce((s, q) => s + q.lungo, 0) / (j - i);
      for (let k = i; k < j; k++) {
        if (pts[k].riga.split('|')[1][0] === 'x') pts[k].pt[1] = m;
        else pts[k].pt[0] = m;
      }
      unite++;
    }
    i = j;
  }
  return unite;
}

/** Un mucchio (max-heap o min-heap) per le visite del grafo. */
class Mucchio {
  constructor(massimo) {
    this.a = [];
    this.meglio = massimo ? (x, y) => x > y : (x, y) => x < y;
  }
  get length() {
    return this.a.length;
  }
  push(v, i) {
    const a = this.a;
    a.push([v, i]);
    let c = a.length - 1;
    while (c > 0) {
      const p = (c - 1) >> 1;
      if (!this.meglio(a[c][0], a[p][0])) break;
      [a[p], a[c]] = [a[c], a[p]];
      c = p;
    }
  }
  pop() {
    const a = this.a;
    const top = a[0];
    const last = a.pop();
    if (a.length) {
      a[0] = last;
      let c = 0;
      for (;;) {
        const l = 2 * c + 1;
        const r = l + 1;
        let m = c;
        if (l < a.length && this.meglio(a[l][0], a[m][0])) m = l;
        if (r < a.length && this.meglio(a[r][0], a[m][0])) m = r;
        if (m === c) break;
        [a[m], a[c]] = [a[c], a[m]];
        c = m;
      }
    }
    return top;
  }
}

/**
 * Il grafo delle strade con le altezze.
 *
 * [strade]: `{p, g}` (proprietà OpenMapTiles, punti in pixel globali);
 * [metri]: dai pixel globali ai metri locali. Restituisce i nodi (`x`, `y`,
 * `h`) e le strade (`nodi`, `cls`, `w`, `ponte`, `livello`, …).
 */
/** Il raggio delle curve di una strada (m): quanto si arrotondano gli angoli delle tessere. */
const RAGGIO_CURVE = { motorway: 150, trunk: 100, primary: 50, secondary: 35, tertiary: 25, minor: 12, service: 8, rail: 150 };

/**
 * Le curve arrotondate. Le tessere danno le strade semplificate, pochi
 * tratti dritti: ogni vertice era uno spigolo («le strade sulle curve a
 * volte sono spigolose»). Qui ogni vertice in mezzo a una strada (non un
 * incrocio, non un capo: [fermi]) diventa un arco col raggio della sua
 * classe ([RAGGIO_CURVE], in metri; [pxm]: pixel per metro), al più fino a
 * metà dei due tratti accanto; un punto ogni dieci gradi. [g]: i punti in
 * pixel. Restituisce i punti nuovi.
 */
export function arrotonda(g, raggio, pxm, fermi = () => false) {
  // Prima le linee che tornano indietro su sé stesse (vertici sbagliati nei
  // dati, a volte più d'uno di fila): via, finché ce ne sono.
  for (let pulita = false; !pulita && g.length >= 3; ) {
    pulita = true;
    for (let k = 1; k < g.length - 1; k++) {
      const [A, B, C] = [g[k - 1], g[k], g[k + 1]];
      const t1 = Math.atan2(B[1] - A[1], B[0] - A[0]);
      const t2 = Math.atan2(C[1] - B[1], C[0] - B[0]);
      const giro = Math.abs(Math.atan2(Math.sin(t2 - t1), Math.cos(t2 - t1)));
      const corto = Math.hypot(B[0] - A[0], B[1] - A[1]) < 1e-9 || Math.hypot(C[0] - B[0], C[1] - B[1]) < 1e-9;
      if ((giro > (140 * Math.PI) / 180 || corto) && !fermi(B)) {
        g = [...g.slice(0, k), ...g.slice(k + 1)];
        pulita = false;
        break;
      }
    }
  }
  if (g.length < 3) return g;
  const out = [g[0]];
  // Quanto di ogni tratto è già usato dall'arco del vertice prima.
  let usato = 0;
  for (let k = 1; k < g.length - 1; k++) {
    const [A, B, C] = [g[k - 1], g[k], g[k + 1]];
    const ab = Math.hypot(B[0] - A[0], B[1] - A[1]);
    const bc = Math.hypot(C[0] - B[0], C[1] - B[1]);
    const u1 = ab ? [(A[0] - B[0]) / ab, (A[1] - B[1]) / ab] : [0, 0];
    const u2 = bc ? [(C[0] - B[0]) / bc, (C[1] - B[1]) / bc] : [0, 0];
    const cos = -(u1[0] * u2[0] + u1[1] * u2[1]);
    const giro = Math.acos(Math.max(-1, Math.min(1, cos)));
    if (fermi(B) || !ab || !bc || giro < (3 * Math.PI) / 180 || giro > (150 * Math.PI) / 180) {
      out.push(B);
      usato = 0;
      continue;
    }
    const tMax = Math.min(ab - usato, bc / 2);
    let t = raggio * pxm * Math.tan(giro / 2);
    if (t > tMax) t = Math.max(0, tMax);
    if (t < 0.3 * pxm) {
      out.push(B);
      usato = 0;
      continue;
    }
    const r = t / Math.tan(giro / 2);
    const P1 = [B[0] + u1[0] * t, B[1] + u1[1] * t];
    const P2 = [B[0] + u2[0] * t, B[1] + u2[1] * t];
    // Il centro, sulla bisettrice dentro la curva.
    const bx = u1[0] + u2[0];
    const by = u1[1] + u2[1];
    const bl = Math.hypot(bx, by) || 1;
    const dc = Math.hypot(t, r);
    const O = [B[0] + (bx / bl) * dc, B[1] + (by / bl) * dc];
    const a1 = Math.atan2(P1[1] - O[1], P1[0] - O[0]);
    let a2 = Math.atan2(P2[1] - O[1], P2[0] - O[0]);
    let da = a2 - a1;
    while (da > Math.PI) da -= 2 * Math.PI;
    while (da < -Math.PI) da += 2 * Math.PI;
    const n = Math.max(2, Math.ceil(Math.abs(da) / ((10 * Math.PI) / 180)));
    for (let j = 0; j <= n; j++) {
      const a = a1 + (da * j) / n;
      out.push([O[0] + Math.cos(a) * r, O[1] + Math.sin(a) * r]);
    }
    usato = t;
  }
  out.push(g[g.length - 1]);
  return out;
}

export function grafoStrade(strade, metri) {
  // Le curve arrotondate (vedi [arrotonda]), ma non dove le strade si
  // toccano: un vertice che sta su due strade (o al capo di una) resta.
  {
    const conta = new Map();
    const k = (q) => Math.round(q[0] * 4) + ',' + Math.round(q[1] * 4);
    for (const r of strade) for (const q of r.g) conta.set(k(q), (conta.get(k(q)) ?? 0) + 1);
    const [x0, y0] = metri(0, 0);
    const [x1, y1] = metri(1000, 0);
    const pxm = 1000 / (Math.hypot(x1 - x0, y1 - y0) || 1);
    const giroIn = (A, B, C) => {
      const t1 = Math.atan2(B[1] - A[1], B[0] - A[0]);
      const t2 = Math.atan2(C[1] - B[1], C[0] - B[0]);
      return Math.abs(Math.atan2(Math.sin(t2 - t1), Math.cos(t2 - t1)));
    };
    // Una linea che passa due volte per lo stesso punto (i binari di un
    // bivio e un tronchino uniti in una linea sola nella tessera: va,
    // torna indietro sullo stesso binario e riparte dal bivio) si divide
    // lì: il ramo prima, il giro, il ramo dopo. Del giro, se va e torna
    // sulla stessa strada, resta l'andata. Intera, al bivio si ripiegava
    // su sé stessa: una punta di 176 gradi.
    for (let i = 0; i < strade.length; i++) {
      const g = strade[i].g;
      const visti = new Map();
      let j = -1;
      let l = -1;
      for (let q = 0; q < g.length; q++) {
        const kq = k(g[q]);
        if (visti.has(kq) && q - visti.get(kq) > 1 && !(visti.get(kq) === 0 && q === g.length - 1)) {
          j = visti.get(kq);
          l = q;
          break;
        }
        if (!visti.has(kq)) visti.set(kq, q);
      }
      if (j < 0) continue;
      let giro = g.slice(j, l + 1);
      let piega = -1;
      let massimo = (140 * Math.PI) / 180;
      for (let q = 1; q < giro.length - 1; q++) {
        const gq = giroIn(giro[q - 1], giro[q], giro[q + 1]);
        if (gq > massimo) {
          massimo = gq;
          piega = q;
        }
      }
      if (piega > 0) giro = giro.slice(0, piega + 1);
      const pezzi = [g.slice(0, j + 1), giro, g.slice(l)].filter((p) => p.length >= 2);
      strade[i] = { ...strade[i], g: pezzi[0] };
      for (const p of pezzi.slice(1)) strade.push({ ...strade[i], g: p });
      // Il bivio tocca più pezzi: resta fermo.
      conta.set(k(g[j]), (conta.get(k(g[j])) ?? 0) + 2);
      i--;
    }
    // Una linea che torna indietro su sé stessa in un punto che tocca
    // un'altra (due binari di uno scambio uniti in una linea sola nella
    // tessera) non si può pulire: lì si divide in due, ognuna col suo capo.
    for (let i = 0; i < strade.length; i++) {
      const g = strade[i].g;
      for (let j = 1; j < g.length - 1; j++) {
        const B = g[j];
        if (giroIn(g[j - 1], B, g[j + 1]) <= (140 * Math.PI) / 180 || (conta.get(k(B)) ?? 0) < 2) continue;
        strade[i] = { ...strade[i], g: g.slice(0, j + 1) };
        strade.push({ ...strade[i], g: g.slice(j) });
        conta.set(k(B), (conta.get(k(B)) ?? 0) + 1);
        break;
      }
    }
    for (const r of strade) {
      const raggio = RAGGIO_CURVE[r.p.class] ?? 12;
      r.g = arrotonda(r.g, raggio, pxm, (q) => (conta.get(k(q)) ?? 0) > 1);
    }
  }
  const nodi = [];
  const indice = new Map();
  const nodoPer = (gx, gy) => {
    const k = Math.round(gx * 4) + ',' + Math.round(gy * 4);
    let i = indice.get(k);
    if (i === undefined) {
      i = nodi.length;
      const [x, y] = metri(gx, gy);
      nodi.push({ x, y, adj: [], feats: [], fisso: null, h: 0 });
      indice.set(k, i);
    }
    return i;
  };
  const nuovo = (x, y) => {
    nodi.push({ x, y, adj: [], feats: [], fisso: null, h: 0 });
    return nodi.length - 1;
  };
  const collega = (a, b, f) => {
    if (a === b) return;
    const d = Math.hypot(nodi[a].x - nodi[b].x, nodi[a].y - nodi[b].y);
    nodi[a].adj.push({ to: b, d, f, avanti: true });
    nodi[b].adj.push({ to: a, d, f, avanti: false });
  };
  const aggiungiFeat = (i, fi) => {
    const fs = nodi[i].feats;
    if (fs[fs.length - 1] !== fi && !fs.includes(fi)) fs.push(fi);
  };
  const feats = [];
  for (const r of strade) {
    const p = r.p;
    const grandi = p.class !== 'minor' && p.class !== 'service';
    const passo = grandi ? PASSO_FITTO : PASSO_RADO;
    /* Mai due volte di fila lo stesso nodo. Due archi di [arrotonda] uno dopo
     * l'altro si toccano a metà del tratto, e quel punto arrivava doppio: un
     * tratto lungo zero, senza direzione, dove il bordo della strada usciva
     * del doppio («lame» e spuntoni di parapetto, di muro e d'impalcato a
     * ogni curva stretta delle rampe). */
    const idx = r.g.map(([x, y]) => nodoPer(x, y)).filter((i, k, tutti) => k === 0 || i !== tutti[k - 1]);
    const pieno = [idx[0]];
    for (let k = 1; k < idx.length; k++) {
      const a = nodi[idx[k - 1]];
      const b = nodi[idx[k]];
      const n = Math.floor(Math.hypot(b.x - a.x, b.y - a.y) / passo);
      for (let j = 1; j < n; j++) {
        const t = j / n;
        pieno.push(nuovo(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
      }
      pieno.push(idx[k]);
    }
    const fi = feats.length;
    feats.push({
      cls: p.class,
      sv: p.service,
      sub: p.subclass,
      galleria: p.brunnel === 'tunnel',
      rampa: p.ramp === 1 || p.ramp === '1' || p.ramp === true,
      ponte: p.brunnel === 'bridge',
      livello: livelloStrada(p),
      // Un viadotto alto (vedi `segnaViadotti` in tessera.js): più del livello.
      altezza: p.brunnel === 'bridge' && +p.altezza > 0 ? +p.altezza : null,
      senso: +(p.oneway ?? 0) || 0,
      // A pagamento: sopra, ai caselli, c'è una pensilina (vedi `tessera.js`).
      pedaggio: p.toll === 1 || p.toll === '1' || p.toll === true,
      // Ancora in costruzione per la mappa (vedi `stradaVera` in tessera.js).
      cantiere: !!p.cantiere,
      w: larghezzaStrada(p),
      nodi: pieno,
      nome: p.name,
      cucita: false,
    });
    for (let k = 0; k < pieno.length; k++) {
      aggiungiFeat(pieno[k], fi);
      if (k > 0) collega(pieno[k - 1], pieno[k], fi);
    }
  }

  // Le estremità penzolanti delle strade grandi (le tessere semplificate
  // perdono il vertice in comune): si cuciono alla strada che continuano.
  {
    const GRANDI = new Set(['motorway', 'trunk', 'primary', 'secondary']);
    const griglia = new Map();
    const gk = (x, y) => Math.floor(x / 25) + ',' + Math.floor(y / 25);
    feats.forEach((f, fi) => {
      if (!GRANDI.has(f.cls) || f.galleria) return;
      for (const i of f.nodi) {
        const k = gk(nodi[i].x, nodi[i].y);
        let l = griglia.get(k);
        if (!l) griglia.set(k, (l = []));
        l.push([i, fi]);
      }
    });
    const nf = feats.length;
    for (let fi = 0; fi < nf; fi++) {
      const f = feats[fi];
      if (!GRANDI.has(f.cls) || f.galleria || f.nodi.length < 2) continue;
      for (const allaFine of [false, true]) {
        const ni = allaFine ? f.nodi[f.nodi.length - 1] : f.nodi[0];
        const n = nodi[ni];
        if (n.adj.length !== 1) continue;
        const prima = nodi[allaFine ? f.nodi[f.nodi.length - 2] : f.nodi[1]];
        let dx = n.x - prima.x;
        let dy = n.y - prima.y;
        const dl = Math.hypot(dx, dy) || 1;
        dx /= dl;
        dy /= dl;
        let meglio = null;
        let punti = 1e9;
        let bd = 0;
        const cx = Math.floor(n.x / 25);
        const cy = Math.floor(n.y / 25);
        for (let ax = -3; ax <= 3; ax++) {
          for (let ay = -3; ay <= 3; ay++) {
            for (const [j, fj] of griglia.get(cx + ax + ',' + (cy + ay)) || []) {
              if (fj === fi) continue;
              const m = nodi[j];
              const d = Math.hypot(m.x - n.x, m.y - n.y);
              if (d < 0.5 || d > 70) continue;
              const lungo = ((m.x - n.x) * dx + (m.y - n.y) * dy) / d;
              if (d < 4) {
                if (lungo < 0.2) continue;
              } else {
                if (lungo < 0.8) continue;
                const tf = feats[fj];
                const k = tf.nodi.indexOf(j);
                const a = nodi[tf.nodi[Math.max(0, k - 1)]];
                const b = nodi[tf.nodi[Math.min(tf.nodi.length - 1, k + 1)]];
                const tl = Math.hypot(b.x - a.x, b.y - a.y) || 1;
                if (Math.abs(((b.x - a.x) * dx + (b.y - a.y) * dy) / tl) < 0.85) continue;
              }
              const s = d * (1 + 4 * (1 - lungo));
              if (s < punti) {
                punti = s;
                meglio = j;
                bd = d;
              }
            }
          }
        }
        if (meglio === null) continue;
        const catena = [ni];
        const m = nodi[meglio];
        const passi = Math.floor(bd / PASSO_FITTO);
        for (let q = 1; q < passi; q++) {
          const t = q / passi;
          catena.push(nuovo(n.x + (m.x - n.x) * t, n.y + (m.y - n.y) * t));
        }
        catena.push(meglio);
        const fn = { ...f, nodi: allaFine ? catena : catena.slice().reverse(), cucita: true };
        const id = feats.length;
        feats.push(fn);
        for (let q = 0; q < fn.nodi.length; q++) {
          aggiungiFeat(fn.nodi[q], id);
          if (q) collega(fn.nodi[q - 1], fn.nodi[q], id);
        }
      }
    }
  }

  segnaRotonde(nodi, feats);
  altezze(nodi, feats);
  return { nodi, feats };
}

/** Quanto può essere grande (raggio, in metri) una rotonda. */
const ROTONDA_RAGGIO_MAX = 45;
/** Di quanto può girare l'anello a ogni nodo (gradi): agli spigoli di un isolato sono 90. */
const ROTONDA_SVOLTA_MAX = 75;

/**
 * Le rotonde a terra.
 *
 * «Mi è capitato in due rotonde che erano a livello strada ma le faceva
 * vedere sopraelevate.» Le tessere non dicono che una strada è una rotonda,
 * e una rotonda a qualche decina di metri dal capo di un cavalcavia stava
 * tutta dentro la salita: ogni nodo libero è la media dei vicini, e in un
 * anello con quattro, cinque bracci la terra (a 145 m dal ponte) è lontana
 * da tutti; l'anello finiva a sei, sette metri. Un anello piccolo e tondo di
 * strade che non sono ponti (girando sempre dalla stessa parte, niente
 * spigoli da isolato) è una rotonda, e senza un ponte suo sta a terra: la
 * salita è nei bracci, fra la rotonda e il ponte. Una rotonda sopraelevata
 * vera passa sopra le strade coi suoi pezzi di ponte, e resta com'è.
 * Segna `rotonda` sui nodi; restituisce quante ne ha trovate.
 */
export function segnaRotonde(nodi, feats) {
  // Anche coi pezzi di ponte: una rotonda in quota si riconosce, e resta in piano.
  const buona = (f) => !f.galleria && !f.rampa && f.cls !== 'rail';
  const sMax = (ROTONDA_SVOLTA_MAX * Math.PI) / 180;
  const sMin = (-8 * Math.PI) / 180;
  const lunghezzaMax = 2 * Math.PI * ROTONDA_RAGGIO_MAX * 1.15;
  const svolta = (a, b, c) => {
    const t = Math.atan2(c.y - b.y, c.x - b.x) - Math.atan2(b.y - a.y, b.x - a.x);
    return Math.atan2(Math.sin(t), Math.cos(t));
  };
  const tonda = (giro) => {
    let cx = 0;
    let cy = 0;
    for (const i of giro) {
      cx += nodi[i].x / giro.length;
      cy += nodi[i].y / giro.length;
    }
    let rMin = Infinity;
    let rMax = 0;
    for (const i of giro) {
      const r = Math.hypot(nodi[i].x - cx, nodi[i].y - cy);
      rMin = Math.min(rMin, r);
      rMax = Math.max(rMax, r);
    }
    return rMax <= ROTONDA_RAGGIO_MAX && rMax > 3 && rMin >= 0.55 * rMax;
  };
  // Se la strada da [a] a [b] (due nodi di fila dell'anello) è un ponte.
  const pezzoDiPonte = (a, b) => nodi[a].adj.some((e) => e.to === b && feats[e.f].livello > 0);
  let trovate = 0;
  // Si parte dai nodi dove la strada gira (in mezzo a un rettilineo no):
  // il giro, dalla parte dove gira.
  const cerca = (a, b, verso) => {
    const pila = [[a, b, Math.hypot(nodi[b].x - nodi[a].x, nodi[b].y - nodi[a].y), 0, [a, b]]];
    let passi = 0;
    while (pila.length && passi++ < 2000) {
      const [p, c, l, giro, cam] = pila.pop();
      for (const e of nodi[c].adj) {
        if (e.to === p || !buona(feats[e.f])) continue;
        const t = verso * svolta(nodi[p], nodi[c], nodi[e.to]);
        if (t < sMin || t > sMax) continue;
        const nl = l + e.d;
        const ng = giro + t;
        if (e.to === a) {
          const chiusa = verso * svolta(nodi[c], nodi[a], nodi[b]);
          const tutto = ((ng + chiusa) * 180) / Math.PI;
          if (chiusa >= sMin && chiusa <= sMax && Math.abs(tutto - 360) < 45 && nl > 20 && cam.length >= 4 && tonda(cam)) return cam;
          continue;
        }
        // Un anello di [ROTONDA_RAGGIO_MAX] metri gira almeno di un radiante ogni tanti metri.
        if (nl > lunghezzaMax || ng > 2.3 * Math.PI || ng < (nl - 25) / (1.3 * ROTONDA_RAGGIO_MAX) || cam.includes(e.to)) continue;
        pila.push([c, e.to, nl, ng, [...cam, e.to]]);
      }
    }
    return null;
  };
  for (const f of feats) {
    if (!buona(f) || f.nodi.length < 3) continue;
    for (let k = 1; k < f.nodi.length - 1; k++) {
      const a = f.nodi[k];
      if (nodi[a].rotonda) continue;
      const t = svolta(nodi[f.nodi[k - 1]], nodi[a], nodi[f.nodi[k + 1]]);
      if (Math.abs(t) < 0.05 || Math.abs(t) > sMax) continue;
      const anello = cerca(a, f.nodi[k + 1], Math.sign(t));
      if (!anello) continue;
      /* Con un pezzo di ponte suo la rotonda è in quota: un pezzo dell'anello,
       * non un braccio. «Su un'altra rotonda me l'ha data come se fosse
       * sopraelevata ma non lo era»: il cavalcavia del braccio cominciava
       * proprio su un nodo dell'anello (nelle tessere il pezzo a terra fra la
       * spalla e la rotonda a volte non c'è), e bastava un nodo in comune con
       * un ponte: tutta la rotonda saliva alla quota del cavalcavia. */
      if (anello.some((i, k) => pezzoDiPonte(i, anello[(k + 1) % anello.length]))) {
        // Ed è tutta in piano, alla quota del suo ponte (vedi `altezze`).
        for (const i of anello) nodi[i].anelloInQuota = anello;
        continue;
      }
      // Il centro e il raggio, per chi la disegna: in una rotonda piccola la
      // carreggiata non deve entrare nell'isola (vedi `isolaDelleRotonde`).
      let cx = 0;
      let cy = 0;
      for (const i of anello) {
        cx += nodi[i].x / anello.length;
        cy += nodi[i].y / anello.length;
      }
      const r = anello.reduce((t, i) => t + Math.hypot(nodi[i].x - cx, nodi[i].y - cy), 0) / anello.length;
      for (const i of anello) {
        nodi[i].rotonda = true;
        nodi[i].centroRotonda = { x: cx, y: cy, r };
      }
      trovate++;
    }
  }
  return trovate;
}

/**
 * Le altezze dei nodi del grafo.
 *
 * Il `layer` delle tessere dice solo chi passa sopra chi, non quanto in
 * alto: un ponte al terzo livello sta otto metri sopra quello che scavalca,
 * non a ventiquattro. Prima ogni ponte stava a otto metri per livello e
 * certi incroci erano inchiodati a terra: dove un viadotto «di terzo
 * livello» finiva su una carreggiata a terra scendeva di ventiquattro metri
 * in venticinque («una salita con strade in mezzo»), e le rampe fra due
 * ponti facevano scalini.
 *
 * Adesso, un livello alla volta dal basso, due specie di quote:
 * - quelle che servono: dove un ponte scavalca un'altra strada (o un ponte
 *   più basso), [ALTEZZA_LIVELLO] metri sopra di lei;
 * - quelle che si vorrebbero: un ponte almeno a [ALTEZZA_LIVELLO] metri, un
 *   viadotto sulle valli più in alto (vedi `segnaViadotti` in tessera.js)
 *   man mano che si allontana dai capi, un ponte in piano fra due punti alti,
 *   una rotonda con un pezzo di ponte tutta in piano.
 * Da quei punti la strada scende al più del [PENDENZA], per tutte le strade
 * attaccate, ponti o no. Le seconde però cedono ai punti che stanno a terra
 * (le rotonde, la carreggiata dove si stacca una rampa, i sottopassi): lì la
 * salita arriva al più del [PENDENZA_MAX]. Le gallerie lunghe (in montagna)
 * vanno alla quota della strada che ci entra: senza il terreno, una galleria
 * a terra accanto a un viadotto era un muro.
 */
export function altezze(nodi, feats) {
  const N = nodi.length;
  const tuttaGalleria = (n) => n.feats.length > 0 && n.feats.every((fi) => feats[fi].galleria);
  // I tratti di ogni strada, e dove un ponte ne scavalca un altro più basso.
  const tratti = [];
  feats.forEach((f, fi) => {
    for (let k = 1; k < f.nodi.length; k++) tratti.push([f.nodi[k - 1], f.nodi[k], fi]);
  });
  const G = 30;
  const griglia = new Map();
  const celle = (A, B, fn) => {
    for (let gx = Math.floor(Math.min(A.x, B.x) / G); gx <= Math.floor(Math.max(A.x, B.x) / G); gx++) {
      for (let gy = Math.floor(Math.min(A.y, B.y) / G); gy <= Math.floor(Math.max(A.y, B.y) / G); gy++) fn(gx + ',' + gy);
    }
  };
  tratti.forEach(([a, b], ti) =>
    celle(nodi[a], nodi[b], (k) => {
      if (!griglia.has(k)) griglia.set(k, []);
      griglia.get(k).push(ti);
    }),
  );
  // I sottopassi: le gallerie dove passano sotto un'altra strada restano a
  // terra; le altre (in collina, in montagna) vanno con la strada.
  const sottopasso = new Uint8Array(N);
  // I pezzi in galleria che passano sotto un'altra strada (per la trincea, in fondo).
  const galleriaSotto = new Uint8Array(feats.length);
  const incrocia = (A, B, C, D) => {
    const rx = B.x - A.x;
    const ry = B.y - A.y;
    const sx = D.x - C.x;
    const sy = D.y - C.y;
    const den = rx * sy - ry * sx;
    if (Math.abs(den) < 1e-9) return null;
    const t = ((C.x - A.x) * sy - (C.y - A.y) * sx) / den;
    const u = ((C.x - A.x) * ry - (C.y - A.y) * rx) / den;
    return t < 0 || t > 1 || u < 0 || u > 1 ? null : u;
  };
  {
    const vista = new Uint8Array(feats.length);
    for (let i = 0; i < feats.length; i++) {
      if (!feats[i].galleria || vista[i]) continue;
      const catena = [];
      const coda = [i];
      vista[i] = 1;
      while (coda.length) {
        const j = coda.pop();
        const f = feats[j];
        catena.push(j);
        for (const e of [f.nodi[0], f.nodi[f.nodi.length - 1]]) {
          for (const q of nodi[e].feats) {
            if (vista[q] || !feats[q].galleria) continue;
            vista[q] = 1;
            coda.push(q);
          }
        }
      }
      // A terra solo dove passa sotto: il resto scende dentro, dall'imbocco.
      for (const j of catena) {
        const f = feats[j];
        for (let k = 1; k < f.nodi.length; k++) {
          const [a, b] = [f.nodi[k - 1], f.nodi[k]];
          celle(nodi[a], nodi[b], (cella) => {
            for (const tj of griglia.get(cella) || []) {
              const [c, d, fj] = tratti[tj];
              if (feats[fj].galleria || c === a || c === b || d === a || d === b) continue;
              if (incrocia(nodi[a], nodi[b], nodi[c], nodi[d]) !== null) {
                galleriaSotto[j] = 1;
                if (tuttaGalleria(nodi[a])) sottopasso[a] = 1;
                if (tuttaGalleria(nodi[b])) sottopasso[b] = 1;
              }
            }
          });
        }
      }
    }
  }
  /* La strada sopra la ferrovia: «il ponte che vedi in realtà è a livello
   * strada, è la ferrovia che è sotto in basso». OpenStreetMap segna il
   * ponte, e la strada saliva con le sue rampe fino alle rotonde. Un ponte
   * corto che scavalca solo binari resta a terra; i binari scendono in
   * trincea sotto di lui (vedi in fondo, [TRINCEA_M]). Ai passaggi a livello
   * niente cambia: lì non c'è ponte e le due stanno alla stessa quota. */
  const sottoLaStrada = [];
  {
    const visto = new Uint8Array(feats.length);
    const lunghezza = (f) => {
      let l = 0;
      for (let k = 1; k < f.nodi.length; k++) l += Math.hypot(nodi[f.nodi[k]].x - nodi[f.nodi[k - 1]].x, nodi[f.nodi[k]].y - nodi[f.nodi[k - 1]].y);
      return l;
    };
    for (let i = 0; i < feats.length; i++) {
      const f0 = feats[i];
      if (visto[i] || !f0.ponte || f0.galleria || f0.cls === 'rail') continue;
      // Il ponte intero: i pezzi attaccati, allo stesso livello.
      const gruppo = [];
      const coda = [i];
      visto[i] = 1;
      while (coda.length) {
        const j = coda.pop();
        gruppo.push(j);
        const f = feats[j];
        for (const e of [f.nodi[0], f.nodi[f.nodi.length - 1]]) {
          for (const q of nodi[e].feats) {
            const g = feats[q];
            if (visto[q] || !g.ponte || g.galleria || g.cls === 'rail' || g.livello !== f0.livello) continue;
            visto[q] = 1;
            coda.push(q);
          }
        }
      }
      if (gruppo.reduce((s, j) => s + lunghezza(feats[j]), 0) > PONTE_SUI_BINARI_M) continue;
      const nelGruppo = new Set(gruppo);
      const binari = [];
      let altro = false;
      for (const j of gruppo) {
        const f = feats[j];
        for (let k = 1; k < f.nodi.length && !altro; k++) {
          const [a, b] = [f.nodi[k - 1], f.nodi[k]];
          celle(nodi[a], nodi[b], (cella) => {
            for (const tj of griglia.get(cella) || []) {
              const [c, d, fj] = tratti[tj];
              const g = feats[fj];
              if (nelGruppo.has(fj) || g.livello >= f.livello || g.galleria || c === a || c === b || d === a || d === b) continue;
              if (incrocia(nodi[a], nodi[b], nodi[c], nodi[d]) === null) continue;
              if (g.cls === 'rail') binari.push([c, d]);
              else altro = true;
            }
          });
        }
      }
      if (altro || !binari.length) continue;
      for (const j of gruppo) Object.assign(feats[j], { ponte: false, livello: 0, sopraIBinari: true });
      sottoLaStrada.push(...binari);
    }
  }
  // Due strade attaccate a pochi metri si incrociano in pianta dove si
  // uniscono (le rampe di uno svincolo): non è uno scavalco.
  const vicine = (da, a, b) => {
    const visti = new Map([[da, 0]]);
    const coda = [da];
    while (coda.length) {
      const i = coda.shift();
      if (i === a || i === b) return true;
      for (const e of nodi[i].adj) {
        const d = visti.get(i) + e.d;
        if (d > ATTACCATE_M || (visti.has(e.to) && visti.get(e.to) <= d)) continue;
        visti.set(e.to, d);
        coda.push(e.to);
      }
    }
    return false;
  };
  // Il punto di CD (0..1) sotto AB, se le due carreggiate si sovrappongono (più vicine di [entro]).
  const sovrapposte = (A, B, C, D, entro) => {
    const sul = (P, Q, R) => {
      const ex = R.x - Q.x;
      const ey = R.y - Q.y;
      const l2 = ex * ex + ey * ey;
      const t = l2 ? Math.max(0, Math.min(1, ((P.x - Q.x) * ex + (P.y - Q.y) * ey) / l2)) : 0;
      return [Math.hypot(P.x - Q.x - ex * t, P.y - Q.y - ey * t), t];
    };
    // Tutto un tratto sopra l'altro, non solo un capo che sfiora.
    const [da, ta] = sul(A, C, D);
    const [db, tb] = sul(B, C, D);
    if (da < entro && db < entro) return (ta + tb) / 2;
    const [dc] = sul(C, A, B);
    const [dd] = sul(D, A, B);
    if (dc < entro && dd < entro) return 0.5;
    return null;
  };
  const scavalchi = [];
  for (const [a, b, fi] of tratti) {
    const f = feats[fi];
    if (!f.ponte) continue;
    const A = nodi[a];
    const B = nodi[b];
    const visti = new Set();
    celle(A, B, (k) => {
      for (const tj of griglia.get(k) || []) {
        if (visti.has(tj)) continue;
        visti.add(tj);
        const [c, d, fj] = tratti[tj];
        const g = feats[fj];
        // (Una galleria sta sotto terra: passarci sopra non chiede quota.)
        if (fj === fi || g.livello >= f.livello || g.galleria || c === a || c === b || d === a || d === b) continue;
        // Anche senza incrociarsi: le due carreggiate una sopra l'altra
        // (allo svincolo il viadotto correva sopra la rampa, quasi parallelo,
        // e restava tre metri sopra di lei).
        let u = incrocia(A, B, nodi[c], nodi[d]);
        if (u === null) {
          const sopraVicine = sovrapposte(A, B, nodi[c], nodi[d], ((f.w + g.w) / 2) * 0.5);
          if (sopraVicine === null) continue;
          u = sopraVicine;
        }
        if (vicine(a, c, d)) continue;
        scavalchi.push({ a, b, c, d, u, livello: f.livello });
      }
    });
  }
  /* Le strade affiancate che si uniscono (o si dividono): le due linee
   * corrono sovrapposte per qualche decina di metri prima del nodo, e una
   * rampa che sale stava lì quattro metri sotto la carreggiata in cui
   * entrava, una dentro l'altra. Dove si sovrappongono stanno alla stessa
   * quota (vedi `affianca`). */
  const affiancate = [];
  for (const [a, b, fi] of tratti) {
    const f = feats[fi];
    if (f.galleria) continue;
    const visti = new Set();
    celle(nodi[a], nodi[b], (k) => {
      for (const tj of griglia.get(k) || []) {
        if (visti.has(tj)) continue;
        visti.add(tj);
        const [c, d, fj] = tratti[tj];
        const g = feats[fj];
        if (fj === fi || g.galleria || (g.cls === 'rail') !== (f.cls === 'rail') || c === a || c === b || d === a || d === b) continue;
        // Collegate lì vicino (si uniscono): affiancate quasi parallele. Tutte e
        // due a terra (le due carreggiate di un viale, o un incrocio dove le
        // tessere hanno perso il nodo in comune): anche se si incrociano.
        const [A, B, C, D] = [nodi[a], nodi[b], nodi[c], nodi[d]];
        const aTerraTutte = !f.ponte && !g.ponte;
        const coseno = ((B.x - A.x) * (D.x - C.x) + (B.y - A.y) * (D.y - C.y)) / (Math.hypot(B.x - A.x, B.y - A.y) * Math.hypot(D.x - C.x, D.y - C.y) || 1);
        let u = Math.abs(coseno) < 0.75 ? null : sovrapposte(A, B, C, D, ((f.w + g.w) / 2) * 0.6);
        if (u === null && aTerraTutte) u = incrocia(A, B, C, D);
        if (u === null) continue;
        if (!aTerraTutte && !vicine(a, c, d)) continue;
        affiancate.push({ a, b, c, d, u, aTerraTutte });
      }
    });
  }
  /* I punti a terra: le rotonde (vedi `segnaRotonde`), i sottopassi e la
   * carreggiata principale dove se ne stacca una rampa (ma non se, poco più
   * in là, diventa lei un ponte: lì è la salita del viadotto). */
  const principale = (f) => (f.cls === 'motorway' || f.cls === 'trunk') && !f.rampa;
  const ponteVicino = (da) => {
    const visti = new Map([[da, 0]]);
    const coda = [da];
    while (coda.length) {
      const i = coda.shift();
      for (const e of nodi[i].adj) {
        const f = feats[e.f];
        if (!principale(f)) continue;
        if (f.ponte) return true;
        const d = visti.get(i) + e.d;
        if (d > PONTE_VICINO_M || (visti.has(e.to) && visti.get(e.to) <= d)) continue;
        visti.set(e.to, d);
        coda.push(e.to);
      }
    }
    return false;
  };
  /* Il rilevato fra due ponti: «non esiste questa gobba». Una superstrada
   * che passa da un viadotto a un ponte poco più in là non scende a terra
   * per poi risalire: in mezzo sta su un rilevato, alla quota dei ponti, e
   * sono le rampe accanto a scendere. Nei dati quel tratto non è un ponte,
   * e le rampe che gli corrono accanto a terra (a pochi metri, «affiancate»)
   * lo tiravano giù fino a zero: otto metri giù e otto su in trecento metri.
   * Vale per un pezzo solo della carreggiata principale, con un ponte della
   * carreggiata principale a tutti e due i capi, e corto ([RILEVATO_M]). */
  {
    const lunghezza = (f) => {
      let l = 0;
      for (let k = 1; k < f.nodi.length; k++) l += Math.hypot(nodi[f.nodi[k]].x - nodi[f.nodi[k - 1]].x, nodi[f.nodi[k]].y - nodi[f.nodi[k - 1]].y);
      return l;
    };
    const ponteAlCapo = (f, i) => {
      let livello = 0;
      for (const q of nodi[i].feats) {
        const g = feats[q];
        if (g !== f && principale(g) && g.ponte && !g.galleria) livello = Math.max(livello, g.livello);
      }
      return livello;
    };
    for (const f of feats) {
      if (!principale(f) || f.ponte || f.galleria || f.cucita || f.nodi.length < 2) continue;
      const da = ponteAlCapo(f, f.nodi[0]);
      const a = ponteAlCapo(f, f.nodi[f.nodi.length - 1]);
      if (!da || !a || lunghezza(f) > RILEVATO_M) continue;
      f.rilevato = Math.min(da, a);
      for (const i of f.nodi) nodi[i].suRilevato = true;
    }
  }
  const aTerra = nodi.map((n, i) => {
    if (sottopasso[i]) return true;
    // Sul rilevato fra due ponti non si scende a terra, nemmeno dove si stacca una rampa.
    if (n.suRilevato && !n.rotonda) return false;
    // Una rotonda a terra sta a terra, anche dove le si attacca un ponte (il
    // ponte comincia lì, e sale dal braccio).
    if (n.rotonda) return true;
    // Un nodo di un ponte non sta a terra (dove nei dati un ponte comincia
    // proprio dove si stacca una rampa, il ponte partiva da zero).
    if (n.feats.some((fi) => feats[fi].ponte)) return false;
    if (n.adj.length < 3 || !n.feats.some((fi) => feats[fi].rampa)) return false;
    if (!n.feats.some((fi) => principale(feats[fi]) && !feats[fi].ponte)) return false;
    return !ponteVicino(i);
  });
  // Il tetto che i punti a terra mettono alle quote che si vorrebbero.
  const tetto = new Float64Array(N).fill(Infinity);
  {
    const mucchio = new Mucchio(false);
    for (let i = 0; i < N; i++) {
      if (aTerra[i]) {
        tetto[i] = 0;
        mucchio.push(0, i);
      }
    }
    while (mucchio.length) {
      const [x, i] = mucchio.pop();
      if (x > tetto[i]) continue;
      for (const e of nodi[i].adj) {
        const nx = x + PENDENZA_MAX * e.d;
        if (nx < tetto[e.to]) {
          tetto[e.to] = nx;
          mucchio.push(nx, e.to);
        }
      }
    }
  }
  // Quanto è lontano ogni nodo di un ponte dal capo del ponte (per i viadotti alti).
  const dalCapo = new Float64Array(N).fill(Infinity);
  {
    const mucchio = new Mucchio(false);
    for (let i = 0; i < N; i++) {
      const n = nodi[i];
      if (!n.feats.some((fi) => feats[fi].ponte)) continue;
      if (n.adj.length < 2 || n.adj.some((e) => !feats[e.f].ponte)) {
        dalCapo[i] = 0;
        mucchio.push(0, i);
      }
    }
    while (mucchio.length) {
      const [x, i] = mucchio.pop();
      if (x > dalCapo[i]) continue;
      for (const e of nodi[i].adj) {
        if (!feats[e.f].ponte) continue;
        const nx = x + e.d;
        if (nx < dalCapo[e.to]) {
          dalCapo[e.to] = nx;
          mucchio.push(nx, e.to);
        }
      }
    }
  }
  // Dove una strada è scavalcata, il ponte di sopra non la tira su (la sua
  // salita la scavalca, non ci passa): la quota che aveva prima di lui.
  const sottoAl = new Float64Array(N).fill(Infinity);
  const serve = new Float64Array(N).fill(-Infinity);
  const vorrei = new Float64Array(N).fill(-Infinity);
  const h = new Float64Array(N);
  // Le ferrovie salgono per conto loro: la salita di un ponte della ferrovia
  // non passa alle strade dal passaggio a livello (e viceversa).
  const binari = nodi.map((n) => n.feats.length > 0 && n.feats.every((fi) => feats[fi].cls === 'rail'));
  const spandi = (sorgente, pendenza, fermaATerra, rotaie) => {
    const v = new Float64Array(N).fill(-Infinity);
    const mucchio = new Mucchio(true);
    for (let i = 0; i < N; i++) {
      if (sorgente[i] > 0 && nodi[i].feats.some((fi) => (feats[fi].cls === 'rail') === rotaie)) {
        v[i] = sorgente[i];
        mucchio.push(v[i], i);
      }
    }
    while (mucchio.length) {
      const [x, i] = mucchio.pop();
      if (x < v[i]) continue;
      if (fermaATerra && aTerra[i] && !(serve[i] > 0)) continue;
      for (const e of nodi[i].adj) {
        if (sottopasso[e.to] || (feats[e.f].cls === 'rail') !== rotaie) continue;
        const nx = Math.min(x - pendenza * e.d, sottoAl[e.to]);
        if (nx > v[e.to] && nx > 0) {
          v[e.to] = nx;
          mucchio.push(nx, e.to);
        }
      }
    }
    return v;
  };
  // Il tetto in più delle strade affiancate (vedi sotto), e le sue sorgenti.
  const tettoAffiancate = new Float64Array(N).fill(Infinity);
  // La parte della quota che serve (la salita verso uno scavalco): non scende.
  const obbligata = new Float64Array(N);
  const calcola = () => {
    // Quelle che servono scendono anche più ripide (come le rampe vere),
    // quando un punto a terra non lascia spazio per la salita dolce.
    const tutte = new Float64Array(N);
    for (let i = 0; i < N; i++) tutte[i] = Math.max(serve[i], vorrei[i]);
    for (const rotaie of [false, true]) {
      const vs = spandi(serve, PENDENZA_MAX, false, rotaie);
      const vv = spandi(tutte, PENDENZA, true, rotaie);
      // Un nodo con una strada sta alla quota della strada (il passaggio a livello).
      for (let i = 0; i < N; i++) {
        if (binari[i] !== rotaie) continue;
        h[i] = sottopasso[i] ? 0 : Math.max(0, vs[i], Math.min(vv[i], tetto[i], tettoAffiancate[i]));
        obbligata[i] = sottopasso[i] ? 0 : Math.max(0, vs[i]);
      }
    }
  };
  /* Le affiancate alla stessa quota: prima si alza quella più bassa (se
   * niente la tiene a terra); se non si può, quella più alta scende verso
   * di lei (al più del PENDENZA_MAX), se la sua quota non serve. */
  const affianca = () => {
    let cambiate = 0;
    const altra = (p, i) => (i === p.a || i === p.b ? h[p.c] + (h[p.d] - h[p.c]) * p.u : h[p.a] + (h[p.b] - h[p.a]) * (p.t ?? 0.5));
    for (const p of affiancate) {
      // Due strade a terra: non si alza quella bassa (il viale salirebbe
      // tutto); scende quella che la salita di un ponte ha tirato su. Ma se
      // quella in alto ci deve stare (sale verso un ponte che scavalca),
      // sale l'altra: la rampa si stacca alla quota della carreggiata.
      if (p.aTerraTutte) {
        const ha = h[p.a] + (h[p.b] - h[p.a]) * (p.t ?? 0.5);
        const hb = h[p.c] + (h[p.d] - h[p.c]) * p.u;
        const [alti, bassi] = ha > hb ? [[p.a, p.b], [p.c, p.d]] : [[p.c, p.d], [p.a, p.b]];
        if (!alti.every((i) => obbligata[i] > h[i] - 0.3)) continue;
        for (const i of bassi) {
          const q = Math.max(ha, hb);
          if (q > h[i] + 0.3 && q <= tetto[i] && q > vorrei[i] + 0.01) {
            vorrei[i] = q;
            cambiate++;
          }
        }
        continue;
      }
      const qui = altra(p, p.a);
      for (const i of [p.a, p.b]) {
        if (qui > h[i] + 0.3 && qui <= tetto[i] && qui > vorrei[i] + 0.01) {
          vorrei[i] = qui;
          cambiate++;
        }
      }
      const la = altra(p, p.c);
      for (const i of [p.c, p.d]) {
        if (la > h[i] + 0.3 && la <= tetto[i] && la > vorrei[i] + 0.01) {
          vorrei[i] = la;
          cambiate++;
        }
      }
    }
    if (cambiate) calcola();
    // Dove la più bassa non è potuta salire, scende la più alta.
    const sorgenti = new Float64Array(N).fill(Infinity);
    let scese = 0;
    for (const p of affiancate) {
      const hb = h[p.c] + (h[p.d] - h[p.c]) * p.u;
      const ha = h[p.a] + (h[p.b] - h[p.a]) * (p.t ?? 0.5);
      const [alti, basso] = ha > hb ? [[p.a, p.b], hb] : [[p.c, p.d], ha];
      if (Math.abs(ha - hb) < 0.5) continue;
      for (const i of alti) {
        if (nodi[i].anelloInQuota || nodi[i].suRilevato) continue;
        if (serve[i] < basso + 0.5 && basso < sorgenti[i]) {
          sorgenti[i] = basso;
          scese++;
        }
      }
    }
    if (!scese) return cambiate;
    const mucchio = new Mucchio(false);
    for (let i = 0; i < N; i++) {
      if (sorgenti[i] < tettoAffiancate[i]) {
        tettoAffiancate[i] = sorgenti[i];
        mucchio.push(sorgenti[i], i);
      }
    }
    while (mucchio.length) {
      const [x, i] = mucchio.pop();
      if (x > tettoAffiancate[i]) continue;
      for (const e of nodi[i].adj) {
        // Il rilevato fra due ponti non lo tira giù una rampa che scende.
        if (nodi[e.to].suRilevato) continue;
        const nx = x + PENDENZA_MAX * e.d;
        if (nx < tettoAffiancate[e.to]) {
          tettoAffiancate[e.to] = nx;
          mucchio.push(nx, e.to);
        }
      }
    }
    calcola();
    return cambiate + scese;
  };
  // Fra due punti alti un ponte non scende; una rotonda con un pezzo di ponte resta in piano.
  const inPiano = () => {
    let alzati = 0;
    const alza = (i, p) => {
      if (p > vorrei[i] + 0.01 && p > h[i] + 0.01) {
        vorrei[i] = p;
        alzati++;
      }
    };
    for (const f of feats) {
      if (!f.ponte && !f.rilevato) continue;
      const n = f.nodi.length;
      const prima = new Float64Array(n);
      const dopo = new Float64Array(n);
      for (let k = 0; k < n; k++) prima[k] = Math.max(k ? prima[k - 1] : 0, h[f.nodi[k]]);
      for (let k = n - 1; k >= 0; k--) dopo[k] = Math.max(k < n - 1 ? dopo[k + 1] : 0, h[f.nodi[k]]);
      for (let k = 0; k < n; k++) alza(f.nodi[k], Math.min(prima[k], dopo[k]));
    }
    for (let i = 0; i < N; i++) {
      const anello = nodi[i].anelloInQuota;
      if (!anello || i !== anello[0]) continue;
      const p = Math.max(...anello.map((j) => h[j]));
      for (const j of anello) alza(j, p);
    }
    return alzati;
  };
  const livelloMax = feats.reduce((m, f) => Math.max(m, f.livello), 0);
  for (let giro = 0; giro < 3; giro++) {
    let cambiati = 0;
    for (let L = 1; L <= livelloMax; L++) {
      for (const f of feats) {
        if (f.livello !== L) continue;
        for (const i of f.nodi) {
          if (tuttaGalleria(nodi[i])) continue;
          const alta = f.altezza ? Math.min(f.altezza, ALTEZZA_LIVELLO + PENDENZA * dalCapo[i]) : 0;
          vorrei[i] = Math.max(vorrei[i], ALTEZZA_LIVELLO, alta);
        }
      }
      if (giro === 0) {
        // (Con le quote che il livello vuole già messe: la rampa che parte dal
        // ponte accanto sale con lui; quello che si ferma è la rincorsa.)
        calcola();
        for (const s of scavalchi) {
          if (s.livello !== L) continue;
          sottoAl[s.c] = Math.min(sottoAl[s.c], Math.max(h[s.c], serve[s.c]));
          sottoAl[s.d] = Math.min(sottoAl[s.d], Math.max(h[s.d], serve[s.d]));
        }
      }
      for (const s of scavalchi) {
        if (s.livello !== L) continue;
        const sopra = h[s.c] + (h[s.d] - h[s.c]) * s.u + SCAVALCO_M;
        for (const i of [s.a, s.b]) {
          if (sopra > serve[i] + 0.05) {
            serve[i] = sopra;
            cambiati++;
          }
        }
      }
      calcola();
      if (inPiano()) calcola();
    }
    if (!cambiati) break;
  }
  for (let k = 0; k < 2; k++) if (!affianca()) break;
  // Un poco di levigatura per raccordi più morbidi (non dove la quota serve).
  for (let it = 0; it < 6; it++) {
    const nh = Float64Array.from(h);
    for (let i = 0; i < N; i++) {
      const n = nodi[i];
      if (n.adj.length !== 2 || h[i] < 0.05 || sottopasso[i] || h[i] <= Math.max(serve[i], Math.min(vorrei[i], tetto[i])) + 0.01) continue;
      nh[i] = (h[i] * 2 + h[n.adj[0].to] + h[n.adj[1].to]) / 4;
    }
    h.set(nh);
  }
  /* Ultima rifinitura: nessun tratto più ripido del PENDENZA_MAX. Dove
   * resta uno scalino (due quote che si vogliono vicine), i due capi si
   * vengono incontro; senza scendere sotto la quota che serve, né salire
   * sopra quella di una strada scavalcata, né muovere i sottopassi. */
  // Le quote decise per ultime (vedi sotto): non si muovono più.
  const ferme = new Uint8Array(N);
  const limita = (forte = false, da = null, quanti = 4) => {
    // Solo i tratti da sistemare: una lista di lavoro, che si riempie coi
    // tratti attorno ai nodi che si sono mossi (girare tutto il grafo
    // centinaia di volte costava secondi per tessera). [da]: i nodi da cui
    // partire (tutti, se null).
    const inLista = new Uint8Array(N);
    const lista = [];
    for (const i of da ?? nodi.keys()) {
      if (inLista[i]) continue;
      inLista[i] = 1;
      lista.push(i);
    }
    let passi = 0;
    const toccati = new Set();
    while (lista.length && passi++ < quanti * N) {
      const i = lista.pop();
      inLista[i] = 0;
      for (const e of nodi[i].adj) {
        const j = e.to;
        const eccesso = Math.abs(h[i] - h[j]) - PENDENZA_MAX * e.d;
        if (eccesso <= 0.01) continue;
        const [alto, basso] = h[i] > h[j] ? [i, j] : [j, i];
        // Quanto può scendere quello alto e salire quello basso.
        // (Forte: l'ultima volta, se lo scalino resta, cedono anche le quote che servono.)
        const giu = sottopasso[alto] || ferme[alto] ? 0 : Math.max(0, h[alto] - (forte ? 0 : Math.max(0, serve[alto])));
        const su = sottopasso[basso] || ferme[basso] ? 0 : forte ? Infinity : Math.max(0, sottoAl[basso] - h[basso]);
        if (giu + su < 0.01) continue;
        const quanto = Math.min(eccesso, giu + su);
        if (quanto < 0.005) continue;
        const g = su === Infinity ? quanto / 2 : (quanto * giu) / (giu + su || 1);
        h[alto] -= Math.min(giu, g);
        h[basso] += Math.min(su, quanto - Math.min(giu, g));
        toccati.add(alto).add(basso);
        for (const k of [alto, basso]) {
          if (!inLista[k]) {
            inLista[k] = 1;
            lista.push(k);
          }
        }
      }
    }
    return toccati;
  };

  /* Il risolutore: le carreggiate ancora una dentro l'altra (un tratto a
   * meno di metà carreggiata da un altro, a una quota fra 0,6 e 4,6 m di
   * differenza: né la stessa strada né una che passa sopra), cercate come le
   * cerca la verifica (collaudo/verifica-strade.mjs). Un ponte troppo basso
   * sopra un'altra strada sale; due strade affiancate o che si incrociano a
   * terra vanno alla stessa quota. Poi di nuovo tutto, al più quattro volte. */
  // Le coppie di tratti una sopra l'altra in pianta: la geometria non cambia,
  // si cercano una volta sola; poi ogni volta si guardano solo le quote.
  const sovrapposti = [];
  for (const [a, b, fi] of tratti) {
    const f = feats[fi];
    if (f.galleria || f.cls === 'rail') continue;
    const A = nodi[a];
    const B = nodi[b];
    // Più punti lungo i tratti lunghi: col solo punto di mezzo, due
    // carreggiate affiancate per un pezzo del tratto sfuggivano.
    const quanti = Math.max(1, Math.ceil(Math.hypot(B.x - A.x, B.y - A.y) / 6));
    const migliore = new Map();
    const visti = new Set();
    celle({ x: Math.min(A.x, B.x) - 6, y: Math.min(A.y, B.y) - 6 }, { x: Math.max(A.x, B.x) + 6, y: Math.max(A.y, B.y) + 6 }, (k) => {
      for (const tj of griglia.get(k) || []) {
        if (visti.has(tj)) continue;
        visti.add(tj);
        const [c, d, fj] = tratti[tj];
        const g = feats[fj];
        if (fj === fi || g.galleria || g.cls === 'rail') continue;
        // Con un capo in comune si toccano lì, ed è giusto; ma se corrono
        // affiancate lontano da quel capo (un'inversione a U, due rami che
        // si staccano stretti) contano come due carreggiate una dentro l'altra.
        const comune = c === a || c === b ? nodi[c] : d === a || d === b ? nodi[d] : null;
        if (comune && ((c === a || c === b) && (d === a || d === b))) continue;
        const lontano = (f.w + g.w) / 2 + 1;
        const C = nodi[c];
        const D = nodi[d];
        const ex = D.x - C.x;
        const ey = D.y - C.y;
        const l2 = ex * ex + ey * ey;
        for (let q = 0; q < quanti; q++) {
          const t = (q + 0.5) / quanti;
          const mx = A.x + (B.x - A.x) * t;
          const my = A.y + (B.y - A.y) * t;
          const u = l2 ? Math.max(0, Math.min(1, ((mx - C.x) * ex + (my - C.y) * ey) / l2)) : 0;
          const dist = Math.hypot(mx - C.x - ex * u, my - C.y - ey * u);
          if (comune && Math.hypot(mx - comune.x, my - comune.y) < lontano) continue;
          if (dist >= Math.min(f.w, g.w) / 2) continue;
          if (!migliore.has(tj) || dist < migliore.get(tj).dist) migliore.set(tj, { a, b, c, d, u, t, fi, fj, dist });
        }
      }
    });
    for (const p of migliore.values()) sovrapposti.push(p);
  }
  // Per i controlli locali: le coppie sovrapposte di ogni nodo.
  const coppieDi = new Map();
  sovrapposti.forEach((p, n) => {
    for (const i of [p.a, p.b, p.c, p.d]) {
      if (!coppieDi.has(i)) coppieDi.set(i, []);
      coppieDi.get(i).push(n);
    }
  });
  /** Quanti scalini e quante coppie una dentro l'altra attorno ai nodi [qui]. */
  const dannoQui = (qui) => {
    let n = 0;
    const viste = new Set();
    for (const i of qui) {
      for (const e of nodi[i].adj) {
        const chiave = Math.min(i, e.to) * N + Math.max(i, e.to);
        if (viste.has(chiave)) continue;
        viste.add(chiave);
        if (Math.abs(h[i] - h[e.to]) - PENDENZA_MAX * e.d > 0.05) n += 1000;
      }
      for (const q of coppieDi.get(i) ?? []) {
        if (viste.has(-q - 1)) continue;
        viste.add(-q - 1);
        const p = sovrapposti[q];
        const dz = Math.abs((h[p.a] + (h[p.b] - h[p.a]) * p.t) - (h[p.c] + (h[p.d] - h[p.c]) * p.u));
        if (dz > 0.6 && dz < 4.6) n++;
      }
    }
    return n;
  };
  const contrasti = () => {
    const out = [];
    for (const p of sovrapposti) {
      const hm = (h[p.a] + (h[p.b] - h[p.a]) * p.t);
      const hc = h[p.c] + (h[p.d] - h[p.c]) * p.u;
      const dz = Math.abs(hm - hc);
      if (dz > 0.6 && dz < 4.6) out.push({ ...p, sopra: hm > hc });
    }
    return out;
  };
  const abbassate = new Float64Array(N).fill(Infinity);
  const risolvi = () => {
  for (let giro = 0; giro < 4; giro++) {
    const cc = contrasti();
    if (!cc.length) break;
    for (const p of cc) {
      const [su, giu] = p.sopra ? [feats[p.fi], feats[p.fj]] : [feats[p.fj], feats[p.fi]];
      const [sa, sb] = p.sopra ? [p.a, p.b] : [p.c, p.d];
      // (Due strade attaccate lì vicino si stanno unendo: alla stessa quota.)
      if (su.ponte && (su.livello > giu.livello || !giu.ponte) && !vicine(sa, p.sopra ? p.c : p.a, p.sopra ? p.d : p.b)) {
        // Il ponte sopra: almeno la luce sopra quella di sotto. Prima scende
        // quella di sotto, se la sua quota non serve; se no sale il ponte.
        const [lc, ld, lu] = p.sopra ? [p.c, p.d, p.u] : [p.a, p.b, p.t];
        const tSu = p.sopra ? p.t : p.u;
        const hSu = h[sa] + (h[sb] - h[sa]) * tSu;
        const voluta = hSu - SCAVALCO_M;
        if (voluta >= 0 && [lc, ld].every((i) => obbligata[i] <= voluta + 0.05 && !sottopasso[i])) {
          for (const i of [lc, ld]) if (voluta < abbassate[i]) abbassate[i] = voluta;
        } else {
          const sopra = h[lc] + (h[ld] - h[lc]) * lu + SCAVALCO_M;
          for (const i of [sa, sb]) if (sopra > serve[i]) serve[i] = sopra;
          sottoAl[lc] = Math.min(sottoAl[lc], h[lc]);
          sottoAl[ld] = Math.min(sottoAl[ld], h[ld]);
        }
      } else {
        affiancate.push({ a: p.a, b: p.b, c: p.c, d: p.d, u: p.u, t: p.t, aTerraTutte: !feats[p.fi].ponte && !feats[p.fj].ponte });
      }
    }
    // Le strade da abbassare: un tetto in più, che sale del PENDENZA_MAX.
    {
      const mucchio = new Mucchio(false);
      for (let i = 0; i < N; i++) {
        if (abbassate[i] < tettoAffiancate[i]) {
          tettoAffiancate[i] = abbassate[i];
          mucchio.push(abbassate[i], i);
        }
      }
      while (mucchio.length) {
        const [x, i] = mucchio.pop();
        if (x > tettoAffiancate[i]) continue;
        for (const e of nodi[i].adj) {
          const nx = x + PENDENZA_MAX * e.d;
          if (nx < tettoAffiancate[e.to]) {
            tettoAffiancate[e.to] = nx;
            mucchio.push(nx, e.to);
          }
        }
      }
    }
    calcola();
    if (inPiano()) calcola();
    for (let k = 0; k < 2; k++) if (!affianca()) break;
    limita();
  }
  };
  // Il risolutore e lo scalino a turno: quello che uno sistema l'altro può
  // guastarlo, finché non resta niente (o quasi: tre volte).
  for (let volta = 0; volta < 3; volta++) {
    risolvi();
    limita(false, null, 8);
    limita(true, null, 15);
    if (!contrasti().length) break;
  }
  /* L'ultima parola, dove due strade si uniscono (o corrono affiancate a
   * terra) e restano una dentro l'altra: alla stessa quota, la media, che
   * non si muove più; le salite attorno si raccordano al 10%. */
  // Quanti tratti più ripidi del PENDENZA_MAX (per non cambiare un errore con un altro).
  const scalini = () => {
    let n = 0;
    for (let i = 0; i < N; i++) for (const e of nodi[i].adj) if (e.to > i && Math.abs(h[i] - h[e.to]) - PENDENZA_MAX * e.d > 0.05) n++;
    return n;
  };
  /* Le biforcazioni strette (e le confluenze): dove due rami partono dallo
   * stesso nodo quasi paralleli, finché le due carreggiate si sovrappongono
   * stanno alla quota del nodo, e solo dopo uno sale e l'altro scende. Prima
   * uno saliva e l'altro scendeva da subito, e nel cuneo le due carreggiate
   * erano una dentro l'altra. Un nodo alla volta, solo se non fa danni. */
  for (let J = 0; J < N; J++) {
    const nj = nodi[J];
    if (nj.adj.length < 3 || sottopasso[J]) continue;
    // Il ramo che parte da J lungo l'arco [e]: i nodi in fila, con quanto distano da J.
    const ramo = (e) => {
      const f = feats[e.f];
      const k0 = f.nodi.indexOf(J);
      const k1 = f.nodi.indexOf(e.to);
      if (k0 < 0 || k1 < 0) return [];
      const passo = k1 > k0 ? 1 : -1;
      const out = [];
      let d = 0;
      for (let k = k1; k >= 0 && k < f.nodi.length && d < 60; k += passo) {
        const a = nodi[f.nodi[k - passo]];
        const b = nodi[f.nodi[k]];
        d += Math.hypot(b.x - a.x, b.y - a.y);
        out.push([f.nodi[k], d]);
      }
      return out;
    };
    const daFermare = new Set();
    // Per ogni nodo da fermare: il ramo accanto e quanto dista da J (vedi sotto).
    const compagno = new Map();
    for (let x = 0; x < nj.adj.length; x++) {
      for (let y = x + 1; y < nj.adj.length; y++) {
        const ex = nj.adj[x];
        const ey = nj.adj[y];
        const A = nodi[ex.to];
        const B = nodi[ey.to];
        const cos = ((A.x - nj.x) * (B.x - nj.x) + (A.y - nj.y) * (B.y - nj.y)) / (Math.hypot(A.x - nj.x, A.y - nj.y) * Math.hypot(B.x - nj.x, B.y - nj.y) || 1);
        if (cos < Math.cos((45 * Math.PI) / 180)) continue;
        const ra = ramo(ex);
        const rb = ramo(ey);
        const largo = ((feats[ex.f].w + feats[ey.f].w) / 2) * 0.9;
        for (const [ra1, rb1] of [
          [ra, rb],
          [rb, ra],
        ]) {
          for (const [i, d] of ra1) {
            const P = nodi[i];
            const vicino = Math.min(...rb1.map(([j]) => Math.hypot(nodi[j].x - P.x, nodi[j].y - P.y)));
            if (vicino >= largo) break;
            daFermare.add(i);
            if (!compagno.has(i)) compagno.set(i, { r: rb1, d });
          }
        }
      }
    }
    if (!daFermare.size) continue;
    const lista = [...daFermare].filter((i) => !sottopasso[i] && Math.abs(h[i] - h[J]) > 0.05);
    if (!lista.length) continue;
    const prima = Float64Array.from(h);
    const fermePrima = Uint8Array.from(ferme);
    // La quota del ramo accanto alla stessa distanza da J (con le quote [q]).
    const accanto = (i, q = prima) => {
      const c = compagno.get(i);
      if (!c) return q[J];
      let d0 = 0;
      let h0 = q[J];
      for (const [j, d] of c.r) {
        if (d >= c.d) return h0 + ((q[j] - h0) * (c.d - d0)) / (d - d0 || 1);
        d0 = d;
        h0 = q[j];
      }
      return h0;
    };
    // Il cuneo: quanti nodi dei rami stanno a una quota diversa da quella del
    // ramo accanto (le coppie col nodo in comune `dannoQui` non le conta).
    const cuneo = (q) => [...compagno.keys()].filter((i) => Math.abs(q[i] - accanto(i, q)) > 0.6).length;
    /* Le quote dei rami finché si sovrappongono: quella del nodo; o, se un
     * ponte comincia lì vicino e da fermi resterebbe uno scalino, insieme
     * col profilo del ramo più alto (salgono tutti e due, poi uno scende più
     * ripido), del più basso, o a metà. Si tiene quella che fa meno danni. */
    const modi = [() => prima[J], (i) => Math.max(prima[i], accanto(i)), (i) => Math.min(prima[i], accanto(i)), (i) => (prima[i] + accanto(i)) / 2];
    const prove = [];
    const qui = new Set([...lista, J]);
    for (const modo of modi) {
      h.set(prima);
      ferme.set(fermePrima);
      for (const i of lista) {
        h[i] = modo(i);
        ferme[i] = 1;
      }
      ferme[J] = 1;
      for (const i of limita(true, [...lista, J])) qui.add(i);
      prove.push({ h: Float64Array.from(h), ferme: Uint8Array.from(ferme) });
    }
    // (Il danno di tutte sugli stessi nodi.) Nessuna può fare più scalini o
    // coppie una dentro l'altra di prima. Alla quota del nodo, se va; se no,
    // delle altre quella col cuneo più piccolo, se lo rimpicciolisce.
    h.set(prima);
    const primaDanno = dannoQui(qui);
    const primaCuneo = cuneo(prima);
    for (const p of prove) {
      h.set(p.h);
      p.danno = dannoQui(qui);
      p.cuneo = cuneo(p.h);
    }
    const va = (p) => p.danno <= primaDanno;
    let meglio = va(prove[0]) ? prove[0] : null;
    if (!meglio) for (const p of prove.slice(1)) if (va(p) && p.cuneo < primaCuneo && (!meglio || p.danno + p.cuneo < meglio.danno + meglio.cuneo)) meglio = p;
    if (!meglio) {
      h.set(prima);
      ferme.set(fermePrima);
    } else {
      h.set(meglio.h);
      ferme.set(meglio.ferme);
    }
  }
  // Una coppia alla volta: si tiene solo se non fa nascere scalini e non
  // lascia più carreggiate una dentro l'altra di prima.
  for (let volta = 0; volta < 2; volta++) {
    let tenute = 0;
    for (const p of contrasti()) {
      const fi = feats[p.fi];
      const fj = feats[p.fj];
      const unite = vicine(p.a, p.c, p.d) || (!fi.ponte && !fj.ponte) || fi.livello === fj.livello;
      if (!unite) continue;
      const tutti = [...new Set([p.a, p.b, p.c, p.d])];
      const nodiQui = tutti.filter((i) => !sottopasso[i]);
      if (nodiQui.length < tutti.length) continue;
      const hb = h[p.c] + (h[p.d] - h[p.c]) * p.u;
      if (Math.abs((h[p.a] + (h[p.b] - h[p.a]) * p.t) - hb) <= 0.6) continue;
      const prima = Float64Array.from(h);
      const fermePrima = Uint8Array.from(ferme);
      // Il danno attorno, prima e dopo (solo lì: tutto il grafo costava troppo).
      const prova = (fai) => {
        fai();
        const toccati = limita(true, nodiQui);
        const qui = new Set([...nodiQui, ...toccati]);
        const dopo = dannoQui(qui);
        const ora = Float64Array.from(h);
        h.set(prima);
        const ok = dopo < dannoQui(qui);
        if (ok) h.set(ora);
        else ferme.set(fermePrima);
        return ok;
      };
      const media = nodiQui.reduce((t, i) => t + h[i], 0) / nodiQui.length;
      let ok = prova(() => {
        for (const i of nodiQui) {
          h[i] = media;
          ferme[i] = 1;
        }
      });
      if (!ok) {
        // Meno: solo quanto basta, mezzo metro fra le due, muovendo quella
        // che non è un ponte (o la più bassa).
        const ha = (h[p.a] + (h[p.b] - h[p.a]) * p.t);
        const [muovi, verso] = !fi.ponte && fj.ponte ? [[p.a, p.b], hb] : fi.ponte && !fj.ponte ? [[p.c, p.d], ha] : ha < hb ? [[p.a, p.b], hb] : [[p.c, p.d], ha];
        ok = prova(() => {
          for (const i of muovi) {
            if (sottopasso[i]) continue;
            h[i] = h[i] < verso ? verso - 0.5 : verso + 0.5;
            ferme[i] = 1;
          }
        });
      }
      if (ok) tenute++;
    }
    if (!tenute) break;
  }
  /* «La rotonda è sopra e la tangenziale sotto»: una strada in galleria che
   * passa sotto un'altra strada a terra stava a terra anche lei, e alla
   * rotonda sopra la tangenziale le due si incrociavano allo stesso livello,
   * come a un incrocio. Adesso la galleria scende in trincea
   * ([TRINCEA_STRADA_M] sotto, quanto basta perché sopra passi una strada) e
   * ci arriva dalle due parti con la pendenza di una rampa. Non scendono le
   * strade che non sono la sua: un incrocio, una rotonda, un ponte, un
   * passaggio a livello stanno dove stavano, e vicino a loro la trincea è
   * meno fonda (al più del PENDENZA_MAX da loro). */
  {
    /* E le strade a terra sotto un ponte troppo basso, che non può salire (un
     * viadotto che dopo pochi metri entra in galleria, in collina: senza il
     * terreno l'imbocco sta a terra, e l'impalcato passava a un metro
     * dall'asfalto di sotto). La strada di sotto scende in trincea quanto
     * manca alla luce, come la galleria sotto la rotonda. */
    const sottoIPonti = new Map();
    for (const p of contrasti()) {
      const [sopra, sotto, a, b, c, d, t, u] = p.sopra ? [feats[p.fi], feats[p.fj], p.a, p.b, p.c, p.d, p.t, p.u] : [feats[p.fj], feats[p.fi], p.c, p.d, p.a, p.b, p.u, p.t];
      if (!sopra.ponte || sotto.ponte || sotto.galleria || sotto.cls === 'rail') continue;
      if (h[c] > 0.3 || h[d] > 0.3 || vicine(a, c, d)) continue;
      const manca = SCAVALCO_M - (h[a] + (h[b] - h[a]) * t - (h[c] + (h[d] - h[c]) * u));
      for (const i of [c, d]) sottoIPonti.set(i, Math.max(sottoIPonti.get(i) ?? 0, Math.min(manca, SCAVALCO_M)));
    }
    const trincea = trinceeDelleGallerie(nodi, feats, galleriaSotto, h, sovrapposti, sottoIPonti);
    for (let i = 0; i < N; i++) if (trincea[i] > 0.05) h[i] = Math.min(h[i], -trincea[i]);
  }
  // La trincea: sotto la strada i binari stanno [TRINCEA_M] più in basso, e
  // ci arrivano con la pendenza di una ferrovia. Solo i nodi di soli binari
  // (un passaggio a livello lì vicino resta alla quota della strada).
  if (sottoLaStrada.length) {
    const fondo = new Float64Array(N);
    const mucchio = new Mucchio(true);
    for (const [c, d] of sottoLaStrada) {
      for (const i of [c, d]) {
        if (fondo[i] < TRINCEA_M) {
          fondo[i] = TRINCEA_M;
          mucchio.push(TRINCEA_M, i);
        }
      }
    }
    while (mucchio.length) {
      const [x, i] = mucchio.pop();
      if (x < fondo[i]) continue;
      for (const e of nodi[i].adj) {
        if (feats[e.f].cls !== 'rail') continue;
        const nx = x - PENDENZA_TRINCEA * e.d;
        if (nx > fondo[e.to] && nx > 0.05) {
          fondo[e.to] = nx;
          mucchio.push(nx, e.to);
        }
      }
    }
    for (let i = 0; i < N; i++) if (fondo[i] > 0 && binari[i]) h[i] = Math.min(h[i], -fondo[i]);
  }
  for (let i = 0; i < N; i++) nodi[i].h = h[i];
  return scavalchi.length;
}

/** Quanto sta sotto terra una strada in galleria sotto un'altra strada: la luce e l'impalcato di chi passa sopra. */
export const TRINCEA_STRADA_M = SCAVALCO_M;
/** Con che pendenza la strada scende in trincea: dolce in autostrada, più ripida in città. */
const PENDENZA_TRINCEA_STRADA = { motorway: 0.045, trunk: 0.05 };
const PENDENZA_TRINCEA_STRADA_ALTRE = 0.07;

/**
 * Quanto scende ogni nodo (metri, 0 se resta dov'è) per le gallerie che
 * passano sotto altre strade: la catena di pezzi in galleria intera a
 * [TRINCEA_STRADA_M], le strade aperte che ci arrivano con la pendenza di
 * una rampa. I nodi che non possono scendere (un incrocio con altre strade,
 * una rotonda, un ponte, i binari, una quota già in alto) restano a terra, e
 * attorno a loro si scende al più del PENDENZA_MAX.
 * [galleriaSotto]: i pezzi in galleria che passano sotto un'altra strada (vedi `altezze`).
 * [accostate]: le coppie di tratti aperti accostati in pianta (`{a, b, t, c, d, u}`, vedi
 * `altezze`): due carreggiate che si dividono, una complanare, una strada che
 * passa sopra senza essere un ponte. Se una scenderebbe e l'altra no (o meno),
 * restano tutte e due dove sono: sarebbero una dentro l'altra.
 * [sottoIPonti]: i nodi delle strade a terra sotto un ponte troppo basso, e
 * quanto devono scendere (vedi `altezze`): ci si arriva come alla trincea.
 */
/** La pendenza dentro una galleria che scende in trincea: sotto il coperchio non si vede. */
const PENDENZA_GALLERIA = 0.115;

export function trinceeDelleGallerie(nodi, feats, galleriaSotto, h, accostate = [], sottoIPonti = null) {
  const N = nodi.length;
  let fondo = new Float64Array(N);
  // Le catene di gallerie (non binari) con almeno un nodo sotto una strada.
  const nellaCatena = new Uint8Array(N);
  const vista = new Uint8Array(feats.length);
  let qualcuna = false;
  for (let i = 0; i < feats.length; i++) {
    if (vista[i] || !feats[i].galleria || feats[i].cls === 'rail') continue;
    const catena = [];
    const coda = [i];
    vista[i] = 1;
    while (coda.length) {
      const j = coda.pop();
      catena.push(j);
      for (const n of feats[j].nodi) {
        for (const q of nodi[n].feats) {
          if (vista[q] || !feats[q].galleria || feats[q].cls === 'rail') continue;
          vista[q] = 1;
          coda.push(q);
        }
      }
    }
    if (!catena.some((j) => galleriaSotto[j])) continue;
    // Coperta: passa sotto una strada, e dove non scende abbastanza non si
    // disegna (vedi `costruisciTessera`): si vedono gli imbocchi, come dall'alto.
    for (const j of catena) feats[j].coperta = true;
    for (const j of catena) for (const n of feats[j].nodi) nellaCatena[n] = 1;
    qualcuna = true;
  }
  if (!qualcuna && !sottoIPonti?.size) return fondo;
  const accostati = new Uint8Array(N);
  const calcola = () => {
    const fondo = new Float64Array(N);
    // Chi non scende: gli incroci fuori dalla galleria, le rotonde, i ponti, i
    // binari, le quote in alto, le altre gallerie. Anche in galleria, dove è in
    // alto: la galleria lunga che esce su un viadotto scende in trincea solo
    // lontano dal viadotto.
    const fermo = nodi.map((n, i) => {
      if (nellaCatena[i]) return h[i] > 0.3;
      if (n.adj.length >= 3 || n.rotonda || h[i] > 0.3 || accostati[i]) return true;
      return n.feats.some((fi) => feats[fi].ponte || feats[fi].cls === 'rail' || feats[fi].galleria);
    });
    // Il tetto: dai nodi fermi (dalla loro quota) si scende al più del PENDENZA_MAX.
    const tetto = new Float64Array(N).fill(Infinity);
    {
      const mucchio = new Mucchio(false);
      for (let i = 0; i < N; i++) {
        if (fermo[i]) {
          tetto[i] = -h[i];
          mucchio.push(-h[i], i);
        }
      }
      while (mucchio.length) {
        const [x, i] = mucchio.pop();
        if (x > tetto[i]) continue;
        for (const e of nodi[i].adj) {
          // (Un poco meno del massimo: le curve arrotondate accorciano i tratti.)
          // Dentro la galleria la pendenza non si vede (sta sotto il
          // coperchio): li' si scende fin quasi al massimo, e la galleria che
          // esce su un viadotto arriva sotto la strada che le passa sopra.
          const nx = x + (feats[e.f].galleria ? PENDENZA_GALLERIA : PENDENZA_MAX * 0.75) * e.d;
          if (nx < tetto[e.to]) {
            tetto[e.to] = nx;
            mucchio.push(nx, e.to);
          }
        }
      }
    }
    // La discesa: dalla galleria in fuori, con la pendenza della strada.
    const giu = new Float64Array(N);
    {
      const mucchio = new Mucchio(true);
      for (let i = 0; i < N; i++) {
        if (nellaCatena[i]) {
          giu[i] = TRINCEA_STRADA_M;
          mucchio.push(TRINCEA_STRADA_M, i);
        }
      }
      // (Le strade sotto un ponte basso: quanto manca alla luce.)
      for (const [i, quanto] of sottoIPonti ?? []) {
        if (fermo[i] || quanto <= giu[i]) continue;
        giu[i] = quanto;
        mucchio.push(quanto, i);
      }
      while (mucchio.length) {
        const [x, i] = mucchio.pop();
        if (x < giu[i]) continue;
        for (const e of nodi[i].adj) {
          if (fermo[e.to] || nellaCatena[e.to]) continue;
          const nx = x - (PENDENZA_TRINCEA_STRADA[feats[e.f].cls] ?? PENDENZA_TRINCEA_STRADA_ALTRE) * e.d;
          if (nx > giu[e.to] && nx > 0.05) {
            giu[e.to] = nx;
            mucchio.push(nx, e.to);
          }
        }
      }
    }
    for (let i = 0; i < N; i++) if (giu[i] > 0) fondo[i] = Math.max(0, Math.min(giu[i], tetto[i]));
    return fondo;
  };
  // Le coppie accostate che finirebbero a quote diverse: le loro strade
  // restano dove sono, e si rifà (al più sei volte; poi conta l'ultima).
  for (let giro = 0; giro < 7; giro++) {
    fondo = calcola();
    if (giro === 6) break;
    let nuovi = 0;
    for (const p of accostate) {
      const da = fondo[p.a] + (fondo[p.b] - fondo[p.a]) * p.t;
      const dc = fondo[p.c] + (fondo[p.d] - fondo[p.c]) * p.u;
      if (Math.abs(da - dc) <= 0.6) continue;
      // Una sopra l'altra (un ponte, una rampa in alto sopra la strada che
      // scende): scendere allarga la luce fra le due, e va bene. Restano dove
      // sono solo se scendendo si avvicinano.
      const ha = h[p.a] + (h[p.b] - h[p.a]) * p.t;
      const hc = h[p.c] + (h[p.d] - h[p.c]) * p.u;
      const prima = Math.abs(ha - hc);
      const dopo = Math.abs(ha - da - (hc - dc));
      if (dopo >= prima && prima >= 2.5) continue;
      for (const i of [p.a, p.b, p.c, p.d]) {
        if (!accostati[i]) {
          accostati[i] = 1;
          nuovi++;
        }
      }
    }
    if (!nuovi) break;
  }
  return fondo;
}

/** Il ponte più lungo che, sopra soli binari, resta a terra (vedi `altezze`). */
const PONTE_SUI_BINARI_M = 80;
/** Quanto stanno sotto la strada i binari in trincea, e con che pendenza ci arrivano. */
export const TRINCEA_M = 6.5;
const PENDENZA_TRINCEA = 0.035;
