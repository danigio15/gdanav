// La vista «Corsie»: le strade con le loro corsie vere, le righe bianche,
// le frecce dipinte, le strisce pedonali e il percorso sulla corsia giusta
// (come le mappe delle corsie dei navigatori cinesi, ma con le regole
// italiane: si tiene la destra, tutta la segnaletica è bianca).
//
// Le tessere vettoriali della mappa (OpenMapTiles) le corsie non le hanno:
// le corsie arrivano a parte, da OpenStreetMap, col messaggio `corsie`. Qui
// le parti pure (niente three.js, niente pagina): leggere i tag, quante e
// quanto larghe sono le corsie, le frecce, come si raccordano le vie dove
// una carreggiata si divide, e su quale corsia sta il percorso. Le usano la
// pagina (il percorso) e il lavoratore (`segnaletica.js`, le geometrie).
//
// ── Il formato dei dati (messaggio `corsie`, versione 1) ─────────────────
//
// Lo stesso JSON che dà il relay di GdANav per tessera z14,
// `GET /v1/corsie/14/<x>/<y>` (da Overpass; le strade intere, non tagliate
// sul bordo, i nodi e gli alberi fino a trenta metri fuori); nelle prove lo
// fa `collaudo/corsie-osm.mjs` dalle risposte dell'API di OpenStreetMap.
//
//   {
//     "v": 1,
//     "z": 14, "x": 8817, "y": 6123,      // la tessera (dal relay)
//     "strade": [                          // le vie guidabili ([CLASSI_CORSIE])
//       { "id": 123, "hw": "motorway",     // l'id della via e `highway`
//         "g": [lon, lat, lon, lat, …],    // i nodi in fila, 6 decimali
//         "lanes": "4", "turn:lanes": "|||slight_right", "oneway": "yes",
//         "placement": "middle_of:2", …    // i tag di [TAG_STRADE] che ci sono,
//       }, …                               // così come sono in OpenStreetMap
//     ],
//     "nodi": [                            // i nodi che si disegnano ([TIPI_NODI])
//       { "id": 456, "g": [lon, lat],
//         "highway": "crossing", "crossing:markings": "zebra", … }  // [TAG_NODI]
//     ],
//     "alberi": [[lon, lat], …],           // `natural=tree`, uno per uno
//     "filari": [{ "id": 789, "g": [lon, lat, …] }]   // `natural=tree_row`
//   }
//
// I tag restano stringhe di OpenStreetMap (il relay non deve capire niente):
// una via che manca di un tag prende quello che dice la sua classe. Due vie
// si toccano dove hanno un nodo con le stesse coordinate (i 6 decimali).
// Le strade `service` il relay le manda, ma qui non hanno corsie (restano
// fuori da [CLASSI_CORSIE]).
//
// Una tessera senza i dati veri (mai arrivati, arrivati vuoti, il relay in
// errore) le corsie le stima dalla tessera vettoriale, nello stesso formato
// (`stima.js`: le vie con la classe e il senso unico, id negativi, niente
// nodi né alberi); quando arrivano quelli veri la tessera si rifà con loro.

import { mercX, mercY } from './geo.js';

/** Le classi di strada che hanno le corsie disegnate. */
export const CLASSI_CORSIE = new Set([
  'motorway',
  'motorway_link',
  'trunk',
  'trunk_link',
  'primary',
  'primary_link',
  'secondary',
  'secondary_link',
  'tertiary',
  'tertiary_link',
  'unclassified',
  'residential',
  'living_street',
]);

/** I tag delle vie che servono (gli altri il relay li lascia). */
export const TAG_STRADE = [
  'lanes',
  'lanes:forward',
  'lanes:backward',
  'turn:lanes',
  'turn:lanes:forward',
  'turn:lanes:backward',
  'change:lanes',
  'change:lanes:forward',
  'change:lanes:backward',
  'oneway',
  'junction',
  'placement',
  'placement:forward',
  'width',
  'bridge',
  'tunnel',
  'layer',
];

/** I nodi che si disegnano: strisce, semafori, stop, precedenze, uscite. */
export const TIPI_NODI = new Set(['crossing', 'traffic_signals', 'stop', 'give_way', 'motorway_junction']);
export const TAG_NODI = ['highway', 'crossing', 'crossing:markings', 'traffic_signals:direction', 'direction', 'ref', 'name'];

const intero = (v) => {
  const n = parseInt(v, 10);
  return Number.isFinite(n) && n >= 0 ? n : null;
};
const base = (hw) => String(hw ?? '').replace(/_link$/, '');
const raccordo = (hw) => String(hw ?? '').endsWith('_link');
/** (Lo stesso, dove `raccordo` è un'altra cosa: in `corsieLungoIlPercorso`.) */
const unaRampa = raccordo;
const grande = (hw) => base(hw) === 'motorway' || base(hw) === 'trunk';
/** La carreggiata di un'autostrada o di una superstrada (non una rampa). */
const carreggiataGrande = (hw) => grande(hw) && !raccordo(hw);

/**
 * Quanto è larga una corsia, in metri. Le norme italiane: 3,75 in
 * autostrada, 3,5 sulle extraurbane principali e sulle rampe, 3,25 sulle
 * strade di città che contano, 3 nelle vie di quartiere.
 */
export function larghezzaCorsia(hw) {
  const b = base(hw);
  if (b === 'motorway') return raccordo(hw) ? 3.5 : 3.75;
  if (b === 'trunk') return 3.5;
  if (b === 'primary' || b === 'secondary' || b === 'tertiary') return 3.25;
  return 3.0;
}

/**
 * Il senso unico di una via: 1 come la geometria, -1 al contrario, 0 i due
 * sensi. Le autostrade, le loro rampe e le rotatorie lo sono anche senza
 * dirlo (come vuole OpenStreetMap).
 */
export function sensoUnico(s) {
  const o = String(s.oneway ?? '');
  if (o === '-1' || o === 'reverse') return -1;
  if (o === 'yes' || o === '1' || o === 'true') return 1;
  if (o === 'no' || o === '0' || o === 'false' || o === 'reversible' || o === 'alternating') return 0;
  if (s.junction === 'roundabout' || s.junction === 'circular') return 1;
  if (s.hw === 'motorway' || s.hw === 'motorway_link') return 1;
  return 0;
}

/**
 * Le corsie di una via (nel verso della sua geometria): quante [avanti],
 * quante [indietro], e se è una corsia sola per i due sensi ([condivisa]).
 * Senza `lanes`: due per senso in autostrada e sulle extraurbane, una
 * altrimenti.
 */
export function corsieDi(s) {
  const n = intero(s.lanes);
  if (sensoUnico(s) !== 0) return { avanti: n || (grande(s.hw) && !raccordo(s.hw) ? 2 : 1), indietro: 0, condivisa: false };
  const f = intero(s['lanes:forward']);
  const b = intero(s['lanes:backward']);
  if (f && b) return { avanti: f, indietro: b, condivisa: false };
  if (n) {
    if (f) return { avanti: f, indietro: Math.max(0, n - f), condivisa: false };
    if (b) return { avanti: Math.max(0, n - b), indietro: b, condivisa: false };
    if (n === 1) return { avanti: 1, indietro: 0, condivisa: true };
    return { avanti: Math.ceil(n / 2), indietro: Math.floor(n / 2), condivisa: false };
  }
  return { avanti: f || 1, indietro: b || 1, condivisa: false };
}

/** Le frecce che si dipingono. */
export const FRECCE = new Set(['left', 'slight_left', 'sharp_left', 'through', 'right', 'slight_right', 'sharp_right', 'reverse', 'merge_to_left', 'merge_to_right']);

/**
 * Le frecce di ogni corsia da `turn:lanes` (da sinistra a destra nel verso
 * di marcia): «left;through|right» → [['left', 'through'], ['right']]. Una
 * corsia vuota o «none» non ha frecce. `null` senza il tag.
 */
export function frecceCorsie(valore) {
  if (typeof valore !== 'string') return null;
  return valore.split('|').map((c) =>
    c
      .split(';')
      .map((x) => x.trim())
      .filter((x) => FRECCE.has(x)),
  );
}

/** I cambi di corsia permessi (`change:lanes`): per corsia «yes», «no», «not_left», «not_right». */
export function cambiCorsie(valore) {
  if (typeof valore !== 'string') return null;
  return valore.split('|').map((c) => (['no', 'not_left', 'not_right'].includes(c.trim()) ? c.trim() : 'yes'));
}

/**
 * Di quanto il mezzo delle corsie sta a sinistra della linea della via
 * (`placement`): «middle_of:2» su quattro corsie vuol dire che la linea
 * passa nel mezzo della seconda, e il mezzo delle corsie le sta mezza
 * corsia a destra. Senza il tag la linea è nel mezzo.
 */
export function scostamentoPosa(placement, avanti, indietro, lw) {
  const m = /^(left_of|right_of|middle_of):(\d+)$/.exec(String(placement ?? ''));
  if (!m) return 0;
  const k = Math.min(Math.max(1, +m[2]), avanti);
  const W = (avanti + indietro) * lw;
  const sinistraK = W / 2 - indietro * lw - (k - 1) * lw;
  const linea = m[1] === 'left_of' ? sinistraK : m[1] === 'middle_of' ? sinistraK - lw / 2 : sinistraK - lw;
  return -linea;
}

const ALTRO_SENSO = [
  ['forward', 'backward'],
  ['backward', 'forward'],
];

/**
 * Una via del messaggio, pronta: girata se è a senso unico al contrario (da
 * lì in poi il senso è sempre quello della geometria), con le corsie, le
 * frecce, la larghezza e i margini fuori dalle corsie (la corsia di
 * emergenza in autostrada). [ll]: `[lon, lat, …]`.
 */
export function normalizza(s) {
  let ll = Array.from(s.g ?? []);
  let t = s;
  if (sensoUnico(s) === -1) {
    const giro = [];
    for (let i = ll.length - 2; i >= 0; i -= 2) giro.push(ll[i], ll[i + 1]);
    ll = giro;
    t = { ...s, oneway: 'yes' };
    for (const [a, b] of ALTRO_SENSO) {
      for (const k of Object.keys(s)) if (k.endsWith(':' + a)) t[k.slice(0, -a.length) + b] = s[k];
    }
  }
  const senso = sensoUnico(t) ? 1 : 0;
  const c = corsieDi(t);
  const lw = larghezzaCorsia(t.hw);
  const frecce = senso ? frecceCorsie(t['turn:lanes'] ?? t['turn:lanes:forward']) : frecceCorsie(t['turn:lanes:forward']);
  const v = {
    id: t.id,
    hw: t.hw,
    ll,
    senso,
    avanti: c.avanti,
    indietro: c.indietro,
    condivisa: c.condivisa,
    lw,
    // Le frecce che non tornano col numero delle corsie non si usano.
    frecce: frecce && frecce.length === c.avanti ? frecce : null,
    frecceIndietro: (() => {
      const f = senso ? null : frecceCorsie(t['turn:lanes:backward']);
      return f && f.length === c.indietro ? f : null;
    })(),
    cambi: (() => {
      const f = cambiCorsie(senso ? (t['change:lanes'] ?? t['change:lanes:forward']) : t['change:lanes:forward']);
      return f && f.length === c.avanti ? f : null;
    })(),
    posa: scostamentoPosa(t.placement ?? t['placement:forward'], c.avanti, c.indietro, lw),
    ponte: !!t.bridge && t.bridge !== 'no',
    galleria: !!t.tunnel && t.tunnel !== 'no',
    // Un pezzo dell'anello di una rotonda (vedi gli spigoli in `corsieLungoIlPercorso`).
    anello: t.junction === 'roundabout' || t.junction === 'circular',
    livello: intero(t.layer) ?? 0,
  };
  v.margini = margini(v);
  return v;
}

/** La banchina a destra della corsia d'accelerazione o di decelerazione (m): al posto di quella d'emergenza. */
export const MARGINE_AUSILIARIA_M = 0.6;

/**
 * L'asfalto fuori dalle corsie, `[sinistra, destra]` nel verso della via:
 * in autostrada la banchina a sinistra e la corsia di emergenza a destra
 * (che non c'è dove la corsia più a destra è quella che esce, o quella che
 * entra: lì ne prende il posto); sulle rampe e nelle strade una banchina.
 */
export function margini(v) {
  const b = base(v.hw);
  const ultima = v.frecce?.[v.frecce.length - 1] ?? [];
  const esce = ultima.some((f) => f.includes('right') || f === 'merge_to_left');
  if (v.senso && !raccordo(v.hw) && b === 'motorway') return [0.7, esce ? MARGINE_AUSILIARIA_M : 3.0];
  if (v.senso && !raccordo(v.hw) && b === 'trunk') return [0.5, esce ? MARGINE_AUSILIARIA_M : 1.5];
  /* A doppio senso ogni lato è la destra di chi ci va: la stessa banchina
   * delle due carreggiate (o delle due rampe) in cui la strada poi si
   * divide. Con la banchina stretta delle strade di città, dove una
   * superstrada o una rampa a doppio senso si divideva in due sensi unici
   * il bordo dell'asfalto faceva uno scalino («l'asfalto spezzato», «una
   * tacca»). */
  if (!v.senso && !raccordo(v.hw) && b === 'trunk') return [1.5, 1.5];
  if (raccordo(v.hw) && grande(v.hw)) return v.senso ? [0.6, 1.0] : [1.0, 1.0];
  return [0.35, 0.35];
}

/** La larghezza delle sole corsie. */
export const larghezzaCorsie = (v) => (v.avanti + v.indietro) * v.lw;

/**
 * Il mezzo della corsia [i] (da sinistra, nel suo verso) a sinistra della
 * linea della via, in metri, per chi va nel verso della geometria
 * ([avanti]) o al contrario (allora a sinistra di chi va al contrario).
 */
export function centroCorsia(v, i, avanti = true) {
  if (v.condivisa) return avanti ? v.posa : -v.posa;
  const W = larghezzaCorsie(v);
  if (avanti) return v.posa + W / 2 - v.indietro * v.lw - (i + 0.5) * v.lw;
  return -v.posa + W / 2 - v.avanti * v.lw - (i + 0.5) * v.lw;
}

/** I bordi delle corsie a sinistra della linea (nel verso della via): sinistro, destro, e la riga di mezzo fra i due sensi. */
export function bordiCorsie(v) {
  const W = larghezzaCorsie(v);
  return { sinistra: v.posa + W / 2, destra: v.posa - W / 2, mezzeria: v.posa + W / 2 - v.indietro * v.lw };
}

// ── Geometria piana ─────────────────────────────────────────────────────

/** I metri progressivi lungo una linea `[[x, y], …]`. */
export function progressive(p) {
  const s = [0];
  for (let k = 1; k < p.length; k++) s.push(s[k - 1] + Math.hypot(p[k][0] - p[k - 1][0], p[k][1] - p[k - 1][1]));
  return s;
}

/** La normale a sinistra in ogni punto (media dei due tratti attorno). */
export function normali(p) {
  const n = p.length;
  return p.map((_, k) => {
    const a = p[Math.max(0, k - 1)];
    const b = p[Math.min(n - 1, k + 1)];
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const l = Math.hypot(dx, dy) || 1;
    return [-dy / l, dx / l];
  });
}

/** La linea con un punto almeno ogni [passo] metri (gli angoli restano). */
export function infittisci(p, passo) {
  const out = [p[0]];
  for (let k = 1; k < p.length; k++) {
    const a = p[k - 1];
    const b = p[k];
    const n = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / passo);
    for (let j = 1; j < n; j++) out.push(a.map((v, i) => v + ((b[i] - v) * j) / n));
    out.push(b);
  }
  return out;
}

const morbido = (u) => {
  const t = Math.max(0, Math.min(1, u));
  return t * t * (3 - 2 * t);
};

/**
 * La linea spostata di lato, punto per punto, di [spost(s)] metri (a
 * sinistra positivo): i bordi, le righe, le corsie.
 */
export function spostata(p, spost, s = progressive(p), nn = normali(p)) {
  return p.map((q, k) => {
    const o = typeof spost === 'function' ? spost(s[k], k) : spost;
    return [q[0] + nn[k][0] * o, q[1] + nn[k][1] * o, ...q.slice(2)];
  });
}

// ── Le curve ─────────────────────────────────────────────────────────────

/** Quanto, al più, la curva arrotondata passa lontano dal nodo della via. */
const SCARTO_CURVA_M = 1.0;
/** Il raggio più largo con cui si arrotonda una piega. */
const RAGGIO_CURVA_M = 80;
/** Le pieghe che si arrotondano: sotto non si vedono, sopra è un'inversione. */
const PIEGA_RAD = { da: (3 * Math.PI) / 180, a: (150 * Math.PI) / 180 };
/** Ogni quanti gradi un punto dell'arco. */
const PASSO_ARCO_RAD = (5 * Math.PI) / 180;

/** Quanta tangente chiede la piega di [ang] radianti, col raggio più largo che lo scarto concede. */
function tangenteDellaPiega(ang, scarto, raggio) {
  if (!(ang >= PIEGA_RAD.da && ang <= PIEGA_RAD.a)) return 0;
  const r = Math.min(raggio, scarto / (1 / Math.cos(ang / 2) - 1));
  return r * Math.tan(ang / 2);
}

/**
 * L'arco che arrotonda la piega in [v] fra chi arriva nel verso [u] e chi
 * riparte nel verso [w] (versori), con la tangente lunga [t]: i punti da
 * dove la linea lascia il primo tratto a dove riprende il secondo, col
 * colmo (il mezzo dell'arco) all'indice che dice `colmo`.
 */
function arcoDellaPiega(v, u, w, t) {
  const ang = Math.acos(Math.max(-1, Math.min(1, u[0] * w[0] + u[1] * w[1])));
  const r = t / Math.tan(ang / 2);
  const verso = u[0] * w[1] - u[1] * w[0] >= 0 ? 1 : -1;
  const a = [v[0] - u[0] * t, v[1] - u[1] * t];
  const c = [a[0] - u[1] * verso * r, a[1] + u[0] * verso * r];
  // Passi pari: il colmo è un punto dell'arco, lo stesso per le due vie che lì si toccano.
  const passi = 2 * Math.max(1, Math.ceil(ang / PASSO_ARCO_RAD / 2));
  const punti = [];
  for (let j = 0; j <= passi; j++) {
    const g = (verso * ang * j) / passi;
    const cs = Math.cos(g);
    const sn = Math.sin(g);
    const dx = a[0] - c[0];
    const dy = a[1] - c[1];
    punti.push([c[0] + dx * cs - dy * sn, c[1] + dx * sn + dy * cs]);
  }
  return { punti, colmo: passi / 2 };
}

/**
 * Le vie con le curve arrotondate.
 *
 * OpenStreetMap una curva la scrive a tratti dritti, un nodo ogni tanto: a
 * disegnarla così com'è la strada piega a spigoli, e con lei i bordi, le
 * righe e la fascia del percorso («strade sballate»). Ogni piega diventa un
 * arco tangente ai due tratti, largo quanto si può senza passare a più di
 * [scarto] metri dal nodo: la strada resta dov'è, ma gira come una strada.
 *
 * Non si toccano i nodi dove la via ne incontra un'altra (un incrocio in
 * mezzo, un capo a tre o più, un nodo che si disegna): lì le vie devono
 * restare attaccate allo stesso punto. Dove invece la stessa strada
 * continua in un'altra via — OpenStreetMap la spezza a ogni cambio di tag —
 * l'arco si fa a cavallo delle due, che si incontrano al suo colmo.
 *
 * [linee]: `[[x, y], …]` in metri per ogni via, cambiate sul posto.
 * [fermo]`(i, k)`: il nodo [k] della via [i] non si muove. Restituisce
 * quali vie sono cambiate.
 */
export function arrotondaLeCurve(linee, fermo = () => false, { scarto = SCARTO_CURVA_M, raggio = RAGGIO_CURVA_M } = {}) {
  const versore = (a, b) => {
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const l = Math.hypot(dx, dy);
    return l > 1e-6 ? [dx / l, dy / l, l] : null;
  };
  const angolo = (u, w) => Math.acos(Math.max(-1, Math.min(1, u[0] * w[0] + u[1] * w[1])));
  // I capi dove due vie sole si continuano l'una nell'altra.
  const chiave = (q) => Math.round(q[0] * 100) + ',' + Math.round(q[1] * 100);
  const capi = new Map();
  linee.forEach((p, i) => {
    if (p.length < 2) return;
    for (const k of [0, p.length - 1]) {
      const c = chiave(p[k]);
      if (!capi.has(c)) capi.set(c, []);
      capi.get(c).push([i, k]);
    }
  });
  // Per ogni via i versori dei tratti e la tangente voluta a ogni nodo.
  const tratti = linee.map((p) => p.slice(1).map((q, k) => versore(p[k], q)));
  const t = linee.map((p) => new Array(p.length).fill(0));
  const giunti = [];
  linee.forEach((p, i) => {
    const d = tratti[i];
    if (d.some((x) => !x)) return;
    for (let k = 1; k < p.length - 1; k++) if (!fermo(i, k)) t[i][k] = tangenteDellaPiega(angolo(d[k - 1], d[k]), scarto, raggio);
  });
  for (const cc of capi.values()) {
    if (cc.length !== 2 || cc[0][0] === cc[1][0]) continue;
    const [[i, k], [j, h]] = cc;
    if (fermo(i, k) || fermo(j, h) || tratti[i].some((x) => !x) || tratti[j].some((x) => !x)) continue;
    // Chi arriva lungo la via [i] e riparte lungo la [j].
    const u = k ? tratti[i].at(-1) : tratti[i][0].map((x, n) => (n < 2 ? -x : x));
    const w = h ? tratti[j].at(-1).map((x, n) => (n < 2 ? -x : x)) : tratti[j][0];
    const tt = tangenteDellaPiega(angolo(u, w), scarto, raggio);
    if (!tt) continue;
    t[i][k] = t[j][h] = tt;
    giunti.push({ i, k, j, h, u, w });
  }
  // Su ogni tratto le due tangenti ci devono stare: si stringono insieme.
  const quanto = linee.map((p) => new Array(p.length).fill(1));
  linee.forEach((p, i) => {
    tratti[i].forEach((d, k) => {
      if (!d) return;
      const somma = t[i][k] + t[i][k + 1];
      if (somma <= d[2] * 0.96) return;
      const f = (d[2] * 0.96) / somma;
      quanto[i][k] = Math.min(quanto[i][k], f);
      quanto[i][k + 1] = Math.min(quanto[i][k + 1], f);
    });
  });
  for (const g of giunti) quanto[g.i][g.k] = quanto[g.j][g.h] = Math.min(quanto[g.i][g.k], quanto[g.j][g.h]);
  // I capi nuovi delle vie che si continuano: mezzo arco per una.
  const capoNuovo = linee.map(() => ({}));
  for (const g of giunti) {
    const tt = t[g.i][g.k] * quanto[g.i][g.k];
    if (tt < 0.3) continue;
    const { punti, colmo } = arcoDellaPiega(linee[g.i][g.k], g.u, g.w, tt);
    const prima = punti.slice(0, colmo + 1);
    const dopo = punti.slice(colmo);
    capoNuovo[g.i][g.k] = g.k ? prima : prima.slice().reverse();
    capoNuovo[g.j][g.h] = g.h ? dopo.slice().reverse() : dopo;
  }
  const cambiate = new Set();
  linee.forEach((p, i) => {
    const d = tratti[i];
    const n = p.length;
    if (n < 2 || d.some((x) => !x)) return;
    const out = [];
    const inizio = capoNuovo[i][0];
    if (inizio) out.push(...inizio);
    else out.push(p[0]);
    for (let k = 1; k < n - 1; k++) {
      const tt = t[i][k] * quanto[i][k];
      if (tt < 0.3) out.push(p[k]);
      else out.push(...arcoDellaPiega(p[k], d[k - 1], d[k], tt).punti);
    }
    const fine = capoNuovo[i][n - 1];
    if (fine) out.push(...fine);
    else out.push(p[n - 1]);
    if (out.length === n && !inizio && !fine) return;
    linee[i] = out;
    cambiate.add(i);
  });
  return cambiate;
}

// ── I raccordi dove le carreggiate si dividono e si uniscono ─────────────

/** Di quanto, al più, piega una rampa che entra o esce in mezzo a una carreggiata (radianti): di più è un incrocio. */
const RAMPA_AL_PIU_RAD = (40 * Math.PI) / 180;
/** Quanto è lungo, al più, il raccordo all'inizio o alla fine di una via. */
const RACCORDO_M = { grande: 90, altro: 35 };

/**
 * Dove una carreggiata a senso unico si divide (uno svincolo) o due si
 * uniscono, le vie di OpenStreetMap partono tutte dallo stesso nodo, sulla
 * linea della via di prima: la rampa d'uscita nascerebbe in mezzo alla
 * seconda corsia e tagliherebbe le altre di traverso. Ogni ramo prende
 * invece le corsie di prima che gli toccano — il più a sinistra quelle a
 * sinistra, il più a destra quelle a destra — e la sua linea parte da lì,
 * per tornare piano (in [RACCORDO_M]) dov'è disegnata. Lo stesso dove una
 * corsia nasce o finisce (la corsia di decelerazione): le corsie di sinistra
 * restano dritte, quella di destra si aggiunge. Tranne la corsia per
 * svoltare a sinistra, che le frecce (`turn:lanes`) dicono qual è: quella
 * nasce e finisce a sinistra, e le altre restano dritte.
 *
 * [strade]: le vie normalizzate ([normalizza]) con `xy` (metri, `[[x, y],
 * …]`). Restituisce per ogni via `{o0, t0, o1, t1}`: lo spostamento (a
 * sinistra positivo) all'inizio e alla fine, e su quanti metri si spegne.
 */
export function raccordi(strade) {
  const chiave = (q) => Math.round(q[0] * 5) + ',' + Math.round(q[1] * 5);
  const capi = new Map();
  const out = strade.map(() => ({ o0: 0, t0: 0, o1: 0, t1: 0 }));
  strade.forEach((v, i) => {
    if (!v.senso || v.xy.length < 2) return;
    for (const fine of [0, 1]) {
      const k = chiave(fine ? v.xy[v.xy.length - 1] : v.xy[0]);
      if (!capi.has(k)) capi.set(k, { entrano: [], escono: [], passano: [] });
      capi.get(k)[fine ? 'entrano' : 'escono'].push(i);
    }
  });
  const lunghezza = (v) => progressive(v.xy).at(-1);
  // La direzione di una via vista dal nodo, a una ventina di metri.
  const verso = (v, dallInizio) => {
    const p = dallInizio ? v.xy : [...v.xy].reverse();
    let k = 1;
    let d = 0;
    while (k < p.length - 1 && d < 20) {
      d += Math.hypot(p[k][0] - p[k - 1][0], p[k][1] - p[k - 1][1]);
      if (d < 20) k++;
    }
    return Math.atan2(p[k][1] - p[0][1], p[k][0] - p[0][0]);
  };
  const giro = (a) => Math.atan2(Math.sin(a), Math.cos(a));
  const centro = (v, da, n) => {
    let c = 0;
    for (let j = da; j < da + n; j++) c += centroCorsia(v, Math.min(v.avanti - 1, Math.max(0, j)));
    return c / n;
  };
  /* Quante corsie di [v], da sinistra, sono solo per girare a sinistra (le
   * frecce di `turn:lanes`): quelle non continuano nella via che va dritta,
   * e non vengono da lei. «Un'S attraverso l'incrocio»: dove a due corsie
   * se ne aggiunge una per svoltare a sinistra (`left|through|through`), la
   * corsia nuova si faceva nascere a destra, come quella di decelerazione, e
   * dopo l'incrocio finire a destra: l'asfalto, le righe e la fascia con
   * loro si spostavano di una corsia verso il marciapiede e ritorno. */
  const soloSinistra = (v) => {
    let k = 0;
    while (k < (v.frecce?.length ?? 0) && v.frecce[k].length && v.frecce[k].every((f) => f.includes('left') || f === 'reverse')) k++;
    return k;
  };
  // A [unica] (una via) toccano [rami] (più vie): le corsie di [unica] in
  // fila da sinistra, ogni ramo un blocco. Restituisce lo spostamento di ognuno.
  const blocchi = (unica, rami, angolo) => {
    const ordinati = rami.map((j) => ({ j, a: angolo(j) })).sort((p, q) => q.a - p.a);
    const n = unica.avanti;
    const res = new Map();
    let dopo = 0;
    // Una via sola che continua, più o meno dritta.
    const continua = ordinati.length === 1 && Math.abs(ordinati[0].a) < Math.PI / 6;
    ordinati.forEach(({ j }, r) => {
      const ramo = strade[j];
      const m = Math.min(ramo.avanti, n);
      // Il primo a sinistra, l'ultimo a destra, quelli in mezzo in fila.
      // (Chi continua dritto non prende le corsie di chi svolta a sinistra.)
      const da = r === ordinati.length - 1 && r > 0 ? n - m : Math.min(continua ? Math.max(dopo, soloSinistra(unica)) : dopo, n - m);
      dopo = da + m;
      const blocco = centro(unica, da, m);
      // Il blocco del ramo: le sue m corsie a sinistra (se ne ha di più, la
      // nuova nasce a destra; a sinistra quelle solo per svoltare a sinistra).
      const suo = centro(ramo, continua ? Math.min(ramo.avanti - m, soloSinistra(ramo)) : 0, m);
      res.set(j, blocco - suo);
      // La corsia di chi svolta a sinistra finisce all'incrocio: è la via
      // di prima che arriva spostata, non quella di dopo che parte storta.
      if (continua && da > 0 && da === soloSinistra(unica)) res.sullUnica = true;
    });
    return res;
  };
  // La direzione di chi va sulla via [a] dal punto [k] verso [passo] (o ci arriva, con [arriva]).
  const versoSu = (a, k, passo, arriva) => {
    const p = a.xy;
    let j = k;
    let d = 0;
    while (j + passo >= 0 && j + passo < p.length && d < 15) {
      d += Math.hypot(p[j + passo][0] - p[j][0], p[j + passo][1] - p[j][1]);
      j += passo;
    }
    if (j === k) return null;
    const ang = Math.atan2(p[j][1] - p[k][1], p[j][0] - p[k][0]);
    return arriva ? ang + Math.PI : ang;
  };
  /* Una rampa che entra o esce in un nodo in mezzo alla carreggiata.
   *
   * «Righe che convergono a Y, una larga macchia d'asfalto»: OpenStreetMap
   * non sempre spezza la carreggiata dove una rampa la tocca, e allora lì
   * non c'è un capo che ne incontra altri due: la rampa arrivava fin sulla
   * linea di mezzo della carreggiata, di traverso su tutte le sue corsie, coi
   * suoi bordi che le tagliavano. È lo stesso svincolo: la carreggiata che
   * passa fa da via che arriva e da via che riparte, e la rampa prende la
   * corsia dalla sua parte. */
  strade.forEach((v, i) => {
    if (!v.senso || v.xy.length < 3) return;
    for (let k = 1; k < v.xy.length - 1; k++) capi.get(chiave(v.xy[k]))?.passano.push({ i, k });
  });
  for (const { entrano, escono, passano } of capi.values()) {
    if (passano.length === 1 && !entrano.length !== !escono.length) {
      const { i, k } = passano[0];
      const t = strade[i];
      const arriva = versoSu(t, k, -1, true);
      const riparte = versoSu(t, k, 1, false);
      if (arriva === null || riparte === null || entrano.includes(i) || escono.includes(i)) continue;
      const entra = entrano.length > 0;
      const sp = entra
        ? blocchi(t, [...entrano, i], (j) => giro((j === i ? arriva : verso(strade[j], false) + Math.PI) - riparte) * -1)
        : blocchi(t, [...escono, i], (j) => giro((j === i ? riparte : verso(strade[j], true)) - arriva));
      for (const [j, o] of sp) {
        const v = strade[j];
        if (j === i || Math.abs(o) < 0.05) continue;
        // Solo chi entra o esce quasi nel verso della carreggiata: di
        // traverso è un incrocio (due sensi unici di città), non una rampa.
        const piega = entra ? giro(verso(v, false) + Math.PI - riparte) : giro(verso(v, true) - arriva);
        if (Math.abs(piega) > RAMPA_AL_PIU_RAD) continue;
        const lungo = Math.min(grande(v.hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(v) * 0.6);
        if (entra) Object.assign(out[j], { o1: o, t1: lungo });
        else Object.assign(out[j], { o0: o, t0: lungo });
      }
      continue;
    }
    if (!entrano.length || !escono.length) continue;
    if (entrano.length === 1) {
      const a = strade[entrano[0]];
      const dirA = verso(a, false) + Math.PI;
      const sp = blocchi(a, escono, (j) => giro(verso(strade[j], true) - dirA));
      for (const [j, o] of sp) {
        const v = strade[j];
        if (Math.abs(o) < 0.05) continue;
        if (sp.sullUnica) {
          out[entrano[0]].o1 = -o;
          out[entrano[0]].t1 = Math.min(grande(a.hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(a) * 0.6);
          continue;
        }
        out[j].o0 = o;
        out[j].t0 = Math.min(grande(v.hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(v) * 0.6);
      }
    } else if (escono.length === 1) {
      const b = strade[escono[0]];
      const dirB = verso(b, true);
      // Chi entra da sinistra prende le corsie di sinistra.
      const sp = blocchi(b, entrano, (j) => giro(verso(strade[j], false) + Math.PI - dirB) * -1);
      for (const [j, o] of sp) {
        const v = strade[j];
        if (Math.abs(o) < 0.05) continue;
        out[j].o1 = o;
        out[j].t1 = Math.min(grande(v.hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(v) * 0.6);
      }
    }
  }
  // Un ramo a senso unico che si stacca da una strada a doppio senso (la
  // svolta a destra che taglia l'angolo) o ci arriva: in OpenStreetMap parte
  // dalla linea di mezzo della strada, e lì sotto c'è l'altro senso di
  // marcia. Parte invece dalla corsia di chi lo prende (la più a destra, se
  // si stacca a destra), e arriva sulla corsia in cui entra.
  const tutti = new Map();
  strade.forEach((v, i) => {
    v.xy.forEach((q, k) => {
      const kk = chiave(q);
      if (!tutti.has(kk)) tutti.set(kk, []);
      tutti.get(kk).push({ i, k });
    });
  });
  strade.forEach((v, j) => {
    /* Non l'anello di una rotonda: i bracci a doppio senso ci arrivano di
     * sbieco (a venti metri l'anello ha già girato verso di loro), e l'anello
     * intero si spostava di mezza corsia verso fuori, lontano dall'isola in
     * mezzo; e il percorso con lui. */
    if (!v.senso || v.anello || v.xy.length < 2) return;
    for (const fine of [0, 1]) {
      if (fine ? out[j].t1 : out[j].t0) continue;
      const q = fine ? v.xy[v.xy.length - 1] : v.xy[0];
      // Come va il ramo al nodo: partendo, o arrivando.
      const dirV = fine ? verso(v, false) + Math.PI : verso(v, true);
      let meglio = null;
      for (const { i, k } of tutti.get(chiave(q)) ?? []) {
        const a = strade[i];
        if (a.senso || i === j) continue;
        for (const avanti of [true, false]) {
          // Staccandosi: chi arriva al nodo su [a]; arrivando: chi riparte da lì.
          const d = fine ? versoSu(a, k, avanti ? 1 : -1, false) : versoSu(a, k, avanti ? -1 : 1, true);
          if (d === null) continue;
          const ang = giro(dirV - d);
          if (Math.abs(ang) < Math.PI / 3.2 && (!meglio || Math.abs(ang) < Math.abs(meglio.ang))) meglio = { a, avanti, ang };
        }
      }
      if (!meglio) continue;
      const { a, avanti, ang } = meglio;
      const n = avanti ? a.avanti : a.indietro;
      if (!n) continue;
      // Il ramo a destra di chi va su [a] prende (o arriva su) la corsia più a destra.
      const corsia = ang < 0 ? n - 1 : 0;
      const o = centroCorsia(a, corsia, avanti) * Math.cos(ang) - centro(v, 0, v.avanti);
      if (Math.abs(o) < 0.05) continue;
      const t = Math.min(RACCORDO_M.altro, lunghezza(v) * 0.6);
      if (fine) Object.assign(out[j], { o1: o, t1: t });
      else Object.assign(out[j], { o0: o, t0: t });
    }
  });
  /* Il pezzo di carreggiata con la corsia d'accelerazione o di
   * decelerazione: fra una via con [n] corsie e un'altra con [n] ne ha [n]
   * più una (o due), aggiunte a destra.
   *
   * «La strada a destra non è coerente», col percorso a zig-zag in fondo.
   * OpenStreetMap tira la linea della carreggiata dritta attraverso i nodi
   * dove la corsia nasce e finisce, e la via con una corsia in più ha le
   * corsie centrate sulla stessa linea: i raccordi le mettevano in fila coi
   * capi, ma poi ognuna tornava sulla sua linea, e la carreggiata (le tre
   * corsie che vanno dritte, e il percorso sopra) si spostava di mezza
   * corsia a sinistra a ogni entrata e a ogni uscita, e ritorno, in una
   * novantina di metri. Le corsie che vanno dritte stanno invece sulla
   * linea, come prima e dopo; quella in più sporge a destra: il pezzo è
   * spostato tutto di mezza corsia a destra (per corsia in più), e chi gli
   * arriva o ne parte (la carreggiata, la rampa) si raccorda a lui così. */
  const carreggiata = (v) => v.senso && !raccordo(v.hw) && !v.anello;
  // La carreggiata che continua dal nodo (fra più rami della stessa classe, quello con più corsie).
  const laSua = (j, lista) => {
    const c = lista.filter((i) => i !== j && carreggiata(strade[i]) && base(strade[i].hw) === base(strade[j].hw)).sort((a, b) => strade[b].avanti - strade[a].avanti);
    return c.length === 1 || (c.length > 1 && strade[c[0]].avanti > strade[c[1]].avanti) ? c[0] : null;
  };
  strade.forEach((v, j) => {
    if (!carreggiata(v) || v.xy.length < 2 || soloSinistra(v)) return;
    const prima = capi.get(chiave(v.xy[0]));
    const dopo = capi.get(chiave(v.xy[v.xy.length - 1]));
    if (!prima || !dopo) return;
    const p = laSua(j, prima.entrano);
    const d = laSua(j, dopo.escono);
    if (p === null || d === null || strade[p].avanti !== strade[d].avanti) return;
    const piu = v.avanti - strade[p].avanti;
    if (piu < 1 || piu > 2 || lunghezza(v) >= CORSIE_CORTO_M) return;
    const o = (-piu * v.lw) / 2;
    const L = lunghezza(v);
    // Chi si raccordava a lui (ai suoi capi), ora più in là di [o].
    for (const i of prima.entrano) if (i !== j && out[i].t1 > 0) out[i].o1 += o;
    for (const i of dopo.escono) if (i !== j && out[i].t0 > 0) out[i].o0 += o;
    // (Anche chi non aveva un raccordo: la rampa che entra o esce dritta.)
    for (const i of prima.entrano) {
      if (i === j || out[i].t1 > 0 || i === p) continue;
      out[i].o1 = o;
      out[i].t1 = Math.min(grande(strade[i].hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(strade[i]) * 0.6);
    }
    for (const i of dopo.escono) {
      if (i === j || out[i].t0 > 0 || i === d) continue;
      out[i].o0 = o;
      out[i].t0 = Math.min(grande(strade[i].hw) ? RACCORDO_M.grande : RACCORDO_M.altro, lunghezza(strade[i]) * 0.6);
    }
    // (E a destra niente corsia d'emergenza: lì c'è quella in più, vedi [margini].)
    out[j] = { o0: o, t0: L, o1: o, t1: L, ausiliaria: piu };
  });
  for (const r of out) {
    if (Math.abs(r.o0) < 0.05) Object.assign(r, { o0: 0, t0: 0 });
    if (Math.abs(r.o1) < 0.05) Object.assign(r, { o1: 0, t1: 0 });
  }
  // Spostata uguale ai due capi (il pezzo con la corsia in più per svoltare,
  // fra due pezzi senza): spostata tutta, non a onda fra un capo e l'altro.
  strade.forEach((v, i) => {
    const r = out[i];
    if (r.t0 > 0 && r.t1 > 0 && Math.abs(r.o0 - r.o1) < 0.05) r.t0 = r.t1 = lunghezza(v);
  });
  return out;
}

/** Lo spostamento di raccordo a [s] metri di una via lunga [L] (vedi [raccordi]). */
export function spostamentoRaccordo(r, s, L) {
  let o = 0;
  if (r.t0 > 0) o += r.o0 * (1 - morbido(s / r.t0));
  if (r.t1 > 0) o += r.o1 * (1 - morbido((L - s) / r.t1));
  return o;
}

/** Una via più corta di così (m) con meno corsie delle due vie attorno, senza un bivio, ne ha quante loro. */
export const CORSIE_CORTO_M = 600;

/**
 * Le vie a senso unico (pronte, [strade]) che lungo la loro carreggiata
 * devono avere quante corsie le vie prima e dopo: `Map<indice, corsie>`.
 * [tutte]: le vie del messaggio (anche quelle senza corsie), per sapere chi
 * tocca un capo.
 *
 * «Un'autostrada a tre corsie diventa improvvisamente a due e poi ritorna a
 * tre.» OpenStreetMap spezza la carreggiata in tante vie (a ogni ponte, a
 * ogni cambio di limite), e non sempre tutte hanno `lanes`: una via senza
 * prendeva le due corsie della classe, e la strada si stringeva per qualche
 * centinaio di metri; e qualche via corta ha un numero sbagliato. Adesso,
 * dove una via continua in un'altra sola (un capo in comune, nessun'altra
 * via lì: non un'uscita, non un'entrata) della stessa classe e nello stesso
 * senso:
 *  - una via senza `lanes` prende le corsie di quelle attorno (prima e dopo
 *    uguali, o l'unica che c'è), anche lungo una fila di vie senza;
 *  - una via più corta di [CORSIE_CORTO_M] con meno corsie delle due attorno,
 *    che ne hanno tante uguali, ne ha quante loro (se non ha anche le frecce
 *    di ogni corsia, `turn:lanes`: allora chi l'ha segnata ci ha guardato).
 * Dove c'è un bivio le corsie restano quelle dei dati: lì cambiano davvero.
 */
export function corsieUniformi(strade, tutte = []) {
  const chiave = (ll, i) => ll[i] + ',' + ll[i + 1];
  // Chi tocca ogni punto: [via, 'inizio' | 'fine' | 'mezzo']; le altre vie (senza corsie) come 'altra'.
  const tocchi = new Map();
  const segna = (k, voce) => {
    if (!tocchi.has(k)) tocchi.set(k, []);
    tocchi.get(k).push(voce);
  };
  strade.forEach((v, i) => {
    for (let j = 0; j < v.ll.length; j += 2) segna(chiave(v.ll, j), [i, j === 0 ? 'inizio' : j === v.ll.length - 2 ? 'fine' : 'mezzo']);
  });
  for (const s of tutte) {
    if (CLASSI_CORSIE.has(s.hw) || !Array.isArray(s.g)) continue;
    for (let j = 0; j + 1 < s.g.length; j += 2) segna(chiave(s.g, j), [-1, 'altra']);
  }
  const carreggiata = (v) => v.senso === 1 && !raccordo(v.hw) && !v.anello;
  const perId = new Map();
  for (const s of tutte) if (CLASSI_CORSIE.has(s.hw)) perId.set(s.id, s);
  const dati = strade.map((v) => {
    const g = perId.get(v.id);
    // Con le frecce di ogni corsia, tante quante le corsie: chi l'ha segnata
    // ci ha guardato bene (una corsia che finisce davvero), e resta com'è.
    const frecce = g ? frecceCorsie(g['turn:lanes'] ?? g['turn:lanes:forward']) : null;
    return { conTag: !!g && (intero(g.lanes) !== null || intero(g['lanes:forward']) !== null), curata: !!frecce && frecce.length === v.avanti, lungo: lunghezzaLL(v.ll) };
  });
  // La via che continua [i] dal suo capo ([fine]: quello in fondo), se è una sola.
  const continua = (i, fine) => {
    const v = strade[i];
    if (!carreggiata(v)) return null;
    const lista = (tocchi.get(chiave(v.ll, fine ? v.ll.length - 2 : 0)) ?? []).filter(([j]) => j !== i);
    if (lista.length !== 1) return null;
    const [j, dove] = lista[0];
    if (j < 0 || dove !== (fine ? 'inizio' : 'fine')) return null;
    const w = strade[j];
    // (Un ponte o una galleria nel mezzo è la stessa carreggiata.)
    return carreggiata(w) && base(w.hw) === base(v.hw) ? j : null;
  };
  const corsie = strade.map((v) => v.avanti);
  const cambiate = new Map();
  // Le vie senza `lanes`: dalle vicine, finché cambia qualcosa (una fila di vie senza).
  for (let giro = 0; giro < 8; giro++) {
    let cambiato = false;
    strade.forEach((v, i) => {
      if (dati[i].conTag || !carreggiata(v)) return;
      const p = continua(i, false);
      const d = continua(i, true);
      const np = p !== null && (dati[p].conTag || cambiate.has(p)) ? corsie[p] : null;
      const nd = d !== null && (dati[d].conTag || cambiate.has(d)) ? corsie[d] : null;
      const n = np !== null && nd !== null ? (np === nd ? np : null) : (np ?? nd);
      if (n === null || n === corsie[i] || cambiate.get(i) === n) return;
      corsie[i] = n;
      cambiate.set(i, n);
      cambiato = true;
    });
    if (!cambiato) break;
  }
  /* Se la corsia in più della via [j] nasce (o muore) a un'entrata (o a
   * un'uscita): al capo [fine] le arriva una rampa, o un'altra via oltre a
   * quella della carreggiata; e la via è corta (una corsia d'accelerazione,
   * di decelerazione). O lo dicono le sue frecce, sulla corsia di destra. */
  const ramoAlCapo = (j, fine) => {
    const w = strade[j];
    const altre = (tocchi.get(chiave(w.ll, fine ? w.ll.length - 2 : 0)) ?? []).filter(([k]) => k !== j);
    const rampa = altre.length >= 2 || altre.some(([k]) => k >= 0 && raccordo(strade[k].hw));
    const ultima = w.frecce?.at(-1) ?? [];
    const freccia = fine ? ultima.some((f) => f.includes('right')) : ultima.includes('merge_to_left');
    return freccia || (rampa && dati[j].lungo < CORSIE_CORTO_M);
  };
  // Le vie corte con meno corsie fra due uguali.
  strade.forEach((v, i) => {
    if (!dati[i].conTag || dati[i].curata || dati[i].lungo >= CORSIE_CORTO_M) return;
    const p = continua(i, false);
    const d = continua(i, true);
    if (p === null || d === null || corsie[p] !== corsie[d] || corsie[p] <= corsie[i]) return;
    /* «C'è una corsia in più oltre la linea continua a destra.» Fra
     * un'entrata e un'uscita vicine la carreggiata ha tre corsie, e quattro
     * solo prima (la corsia d'accelerazione, che finisce) e dopo (quella di
     * decelerazione, che comincia): quattro e quattro attorno a un pezzo
     * corto con tre, e il pezzo ne prendeva quattro. Per cinquecento metri
     * una corsia che non c'è, col percorso sopra (è la più a destra), e a
     * scalino dentro e fuori da lei ai due capi. Dove la corsia in più di
     * quella prima nasce a un'entrata, o quella dopo muore a un'uscita, le
     * corsie cambiano davvero: restano quelle dei dati. */
    if (ramoAlCapo(p, false) || ramoAlCapo(d, true)) return;
    corsie[i] = corsie[p];
    cambiate.set(i, corsie[p]);
  });
  for (const [i, n] of cambiate) if (n === strade[i].avanti) cambiate.delete(i);
  return cambiate;
}

/** La lunghezza (m, alla buona) di una linea `[lon, lat, …]`. */
function lunghezzaLL(ll) {
  let l = 0;
  for (let i = 2; i + 1 < ll.length; i += 2) {
    const c = Math.cos((ll[i + 1] * Math.PI) / 180);
    l += Math.hypot((ll[i] - ll[i - 2]) * c, ll[i + 1] - ll[i - 1]) * 111195;
  }
  return l;
}

/**
 * I dati del messaggio `corsie`, pronti: le vie normalizzate, coi raccordi
 * già fatti nella geometria (`ll`, fitta: un punto ogni quattro metri), e i
 * nodi. Si fa una volta sola per tutti i dati, sulla pagina: ogni tessera
 * poi ne riceve un pezzo, e i raccordi devono essere gli stessi in tutte.
 */
export function preparaCorsie(dati) {
  const grezze = (dati?.strade ?? []).filter((s) => CLASSI_CORSIE.has(s.hw) && Array.isArray(s.g) && s.g.length >= 4);
  const strade = grezze.map(normalizza);
  // Quante corsie, uguali lungo una carreggiata (vedi [corsieUniformi]).
  for (const [i, n] of corsieUniformi(strade, dati?.strade ?? [])) strade[i] = normalizza({ ...grezze[i], lanes: String(n) });
  // Un piano in metri attorno al primo punto (per i raccordi bastano).
  const lon0 = strade[0]?.ll[0] ?? 0;
  const lat0 = strade[0]?.ll[1] ?? 0;
  const mLat = 111195;
  const mLon = mLat * Math.cos((lat0 * Math.PI) / 180);
  for (const v of strade) {
    v.xy = [];
    for (let i = 0; i < v.ll.length; i += 2) v.xy.push([(v.ll[i] - lon0) * mLon, (v.ll[i + 1] - lat0) * mLat]);
  }
  // Le curve, prima di tutto il resto: i raccordi, l'asfalto, le righe e
  // il percorso partono tutti dalla stessa linea, già arrotondata. Fermi i
  // nodi che più vie hanno in comune (chi tocca chi non cambia) e quelli
  // che si disegnano (le strisce, i semafori stanno sul nodo).
  const quante = new Map();
  const conta = (ll, capi) => {
    for (let i = 0; i < ll.length; i += 2) {
      const k = ll[i] + ',' + ll[i + 1];
      const capo = capi && (i === 0 || i === ll.length - 2);
      const c = quante.get(k) ?? [0, 0];
      c[capo ? 0 : 1]++;
      quante.set(k, c);
    }
  };
  for (const v of strade) conta(v.ll, true);
  for (const s of dati?.strade ?? []) if (!CLASSI_CORSIE.has(s.hw) && Array.isArray(s.g)) conta(s.g, false);
  for (const n of dati?.nodi ?? []) if (Array.isArray(n.g)) conta(n.g, false);
  const fermo = (i, k) => {
    const ll = strade[i].ll;
    const [capi, altri] = quante.get(ll[2 * k] + ',' + ll[2 * k + 1]) ?? [0, 0];
    // In mezzo alla via: fermo se lo tocca chiunque altro. Al capo: fermo
    // se non sono due capi soli che si continuano.
    return k === 0 || 2 * k === ll.length - 2 ? capi !== 2 || altri > 0 : capi + altri > 1;
  };
  const linee = strade.map((v) => v.xy);
  for (const i of arrotondaLeCurve(linee, fermo)) {
    strade[i].xy = linee[i];
    strade[i].ll = linee[i].flatMap(([x, y]) => [lon0 + x / mLon, lat0 + y / mLat]);
  }
  const rr = raccordi(strade);
  strade.forEach((v, i) => {
    const r = rr[i];
    if (r.ausiliaria) v.margini = [v.margini[0], Math.min(v.margini[1], MARGINE_AUSILIARIA_M)];
    v.raccordo = r;
    // La geometria vera resta per i nodi (chi tocca chi) e per agganciare il
    // percorso, che segue le vie di sempre; `ll` è quella da disegnare.
    v.llVia = v.ll;
    if (!r.t0 && !r.t1) {
      delete v.xy;
      return;
    }
    const p = infittisci(v.xy, 4);
    const s = progressive(p);
    const L = s.at(-1);
    const q = spostata(p, (sv) => spostamentoRaccordo(r, sv, L), s);
    v.ll = q.flatMap(([x, y]) => [lon0 + x / mLon, lat0 + y / mLat]);
    delete v.xy;
  });
  const nodi = (dati?.nodi ?? []).filter((n) => TIPI_NODI.has(n.highway) && Array.isArray(n.g));
  // Gli alberi veri: solo quelli che la mappa ha.
  const alberi = (dati?.alberi ?? []).filter((a) => Array.isArray(a) && a.length >= 2);
  const filari = (dati?.filari ?? []).filter((f) => Array.isArray(f?.g) && f.g.length >= 4);
  // Le altre vie guidabili del relay (le `service`), senza corsie: solo
  // dove sono, per sapere quali strade della mappa ci sono davvero (vedi
  // `stradeSenzaDati` in tessera.js).
  const altre = (dati?.strade ?? [])
    .filter((s) => !CLASSI_CORSIE.has(s.hw) && Array.isArray(s.g) && s.g.length >= 4)
    .map((s) => ({ id: s.id, hw: s.hw, ll: Array.from(s.g), ponte: !!s.bridge && s.bridge !== 'no', galleria: !!s.tunnel && s.tunnel !== 'no', livello: intero(s.layer) ?? 0 }));
  return { strade, nodi, alberi, filari, altre };
}

/**
 * Le tessere z14 (`"14/x/y"`) di cui il messaggio `corsie` [dati] porta le
 * corsie vere: quella che dice il relay (`z`, `x`, `y`), o senza, quelle dove
 * stanno le sue vie. Nessuna se non ha vie: una tessera arrivata vuota (o
 * mai arrivata) si stima (vedi `stima.js`).
 */
export function tessereConCorsieVere(dati) {
  const strade = dati?.strade ?? [];
  if (!strade.length) return [];
  if (Number.isInteger(dati.x) && Number.isInteger(dati.y) && (dati.z ?? 14) === 14) return [`14/${dati.x}/${dati.y}`];
  const out = new Set();
  for (const st of strade) {
    for (let i = 0; i + 1 < (st.g?.length ?? 0); i += 2) out.add(`14/${Math.floor(mercX(st.g[i]) * 2 ** 14)}/${Math.floor(mercY(st.g[i + 1]) * 2 ** 14)}`);
  }
  return [...out];
}

/** Il riquadro `[ovest, sud, est, nord]` dei punti `[lon, lat, …]`. */
export function riquadroLonLat(ll) {
  let [a, b, c, d] = [Infinity, Infinity, -Infinity, -Infinity];
  for (let i = 0; i + 1 < ll.length; i += 2) {
    a = Math.min(a, ll[i]);
    b = Math.min(b, ll[i + 1]);
    c = Math.max(c, ll[i]);
    d = Math.max(d, ll[i + 1]);
  }
  return [a, b, c, d];
}

/**
 * Fin dove arriva quello che il messaggio `corsie` [dati] disegna (le vie, i
 * nodi, gli alberi): `[ovest, sud, est, nord]`, o `null` se non ha niente.
 * Le tessere costruite che lo toccano si rifanno; le altre restano.
 */
export function riquadroCorsie(dati) {
  const ll = [];
  for (const s of dati?.strade ?? []) if (Array.isArray(s.g)) ll.push(...s.g);
  for (const n of dati?.nodi ?? []) if (Array.isArray(n.g)) ll.push(n.g[0], n.g[1]);
  for (const a of dati?.alberi ?? []) if (Array.isArray(a)) ll.push(a[0], a[1]);
  for (const f of dati?.filari ?? []) if (Array.isArray(f?.g)) ll.push(...f.g);
  const r = riquadroLonLat(ll);
  return Number.isFinite(r[0]) ? r : null;
}

// ── La corsia dell'auto, senza percorso ─────────────────────────────────

/**
 * Di quanto spostare di lato (a sinistra positivo, rispetto a [rotta],
 * gradi da nord) l'auto in [x, y] perché stia nella sua corsia: la più a
 * destra del suo senso di marcia, come si guida in Italia (senza percorso
 * non si sa dove girerà). `null` se sotto non c'è una via con le corsie
 * che vada come l'auto. [indice]: un [IndiceCorsie] nei metri della scena.
 *
 * «Va al contrario»: senza percorso l'auto stava sulla riga di mezzo, a
 * cavallo dei due sensi, e nella vista «Corsie» pareva sulla corsia di chi
 * viene incontro.
 */
export function corsiaDellAuto(indice, x, y, rotta) {
  if (!indice || !Number.isFinite(rotta)) return null;
  const r = (rotta * Math.PI) / 180;
  const dx = Math.sin(r);
  const dy = Math.cos(r);
  let meglio = null;
  let bv = Infinity;
  for (const [i, k] of indice.vicini(x, y)) {
    const v = indice.strade[i];
    const t = sulTratto(v, k, x, y);
    if (t.d > 9) continue;
    const cos = t.tx * dx + t.ty * dy;
    if (Math.abs(cos) < 0.7 || (v.senso && cos < 0)) continue;
    const voto = t.d + 15 * (1 - Math.abs(cos));
    if (voto < bv) {
      bv = voto;
      meglio = { v, t, av: cos > 0 };
    }
  }
  if (!meglio) return null;
  const { v, t, av } = meglio;
  const nc = av ? v.avanti : v.indietro;
  if (!nc) return null;
  const o = centroCorsia(v, v.condivisa ? 0 : nc - 1, av) + (v.raccordo && v.sxy ? spostamentoRaccordo(v.raccordo, t.s, v.sxy.at(-1)) : 0) * (av ? 1 : -1);
  // Il mezzo della corsia, e quanto sta a sinistra dell'auto.
  const cx = t.qx + (av ? -t.ty : t.ty) * o - x;
  const cy = t.qy + (av ? t.tx : -t.tx) * o - y;
  return cx * -dy + cy * dx;
}

// ── La corsia del percorso ──────────────────────────────────────────────

/** Le frecce buone per una manovra (le famiglie di frecce). */
const BUONE = {
  through: ['through', 'merge_to_left', 'merge_to_right'],
  slight_right: ['slight_right', 'right'],
  right: ['right', 'slight_right', 'sharp_right'],
  sharp_right: ['sharp_right', 'right'],
  slight_left: ['slight_left', 'left'],
  left: ['left', 'slight_left', 'sharp_left'],
  sharp_left: ['sharp_left', 'left'],
  reverse: ['reverse', 'left', 'sharp_left'],
};

const aSinistra = (dir) => dir.includes('left') || dir === 'reverse';

/**
 * Le corsie buone per la manovra [dir] (indici da sinistra), dalle frecce di
 * ogni corsia. Una corsia senza frecce va dritta. Se nessuna va bene (le
 * frecce dicono altro) si torna alle corsie dritte.
 */
export function corsieAdatte(frecce, dir) {
  const buone = BUONE[dir] ?? BUONE.through;
  let out = [];
  frecce.forEach((f, i) => {
    if ((f.length ? f : ['through']).some((x) => buone.includes(x))) out.push(i);
  });
  if (!out.length) frecce.forEach((f, i) => (!f.length || f.includes('through')) && out.push(i));
  if (!out.length) out = frecce.map((_, i) => i);
  // Chi va dritto non prende la corsia d'accelerazione (`merge_to_left`, la
  // più a destra: finisce poco più in là), se ce ne sono di dritte davvero.
  const confluisce = (i) => frecce[i].length > 0 && frecce[i].every((x) => x.startsWith('merge_to_'));
  if (dir === 'through' && out.some((i) => !confluisce(i))) out = out.filter((i) => !confluisce(i));
  return out;
}

/**
 * La corsia da prendere fra [n] per la manovra [dir]: fra le [adatte]
 * (indici), la più a destra (in Italia si tiene la destra; e per girare a
 * destra), la più a sinistra per girare a sinistra.
 */
export function scegliCorsia(n, dir, adatte = null) {
  const c = adatte && adatte.length ? adatte : Array.from({ length: n }, (_, i) => i);
  return aSinistra(dir) ? Math.min(...c) : Math.max(...c);
}

/**
 * La manovra a un incrocio: [a] è l'angolo del ramo del percorso (in gradi,
 * a sinistra positivo, rispetto a come si arriva), [altri] quelli degli
 * altri rami da cui si può uscire. Conta l'ordine dei rami, non solo
 * l'angolo: una rampa d'uscita parte di dieci gradi, ma è il ramo di destra.
 */
export function direzioneManovra(a, altri) {
  if (Math.abs(a) > 160) return 'reverse';
  if (a < -120) return 'sharp_right';
  if (a > 120) return 'sharp_left';
  if (a < -50) return 'right';
  if (a > 50) return 'left';
  const piuADestra = altri.some((x) => x < a - 3);
  const piuASinistra = altri.some((x) => x > a + 3);
  // Il ramo più a destra che piega anche di poco: tenersi a destra (la
  // rampa d'uscita). Chi resta dritto, con un ramo che si stacca a lato, va
  // dritto: sulla corsia dritta più a destra, non su quella che esce.
  if (piuASinistra && !piuADestra) return a < -5 ? 'slight_right' : 'through';
  if (piuADestra && !piuASinistra) return a > 5 ? 'slight_left' : 'through';
  if (a < -20) return 'slight_right';
  if (a > 20) return 'slight_left';
  return 'through';
}

/**
 * Le vie messe in una griglia, coi tratti: per trovare in fretta quelle
 * sotto un punto del percorso. [strade]: con `xy` nei metri della scena (la
 * geometria vera, `llVia`: i raccordi si aggiungono a parte).
 */
export class IndiceCorsie {
  constructor(strade, cella = 30) {
    this.strade = strade;
    this.cella = cella;
    this.griglia = new Map();
    // I capi e i nodi in mezzo, per contare i rami agli incroci.
    this.nodi = new Map();
    strade.forEach((v, i) => {
      const p = v.xy;
      v.sxy = progressive(p);
      for (let k = 0; k < p.length; k++) {
        const kn = this.chiaveNodo(p[k]);
        if (!this.nodi.has(kn)) this.nodi.set(kn, []);
        this.nodi.get(kn).push([i, k]);
        if (!k) continue;
        const a = p[k - 1];
        const b = p[k];
        for (let cx = Math.floor(Math.min(a[0], b[0]) / cella); cx <= Math.floor(Math.max(a[0], b[0]) / cella); cx++) {
          for (let cy = Math.floor(Math.min(a[1], b[1]) / cella); cy <= Math.floor(Math.max(a[1], b[1]) / cella); cy++) {
            const kk = cx + ',' + cy;
            if (!this.griglia.has(kk)) this.griglia.set(kk, []);
            this.griglia.get(kk).push([i, k]);
          }
        }
      }
    });
  }
  chiaveNodo(q) {
    return Math.round(q[0] * 2) + ',' + Math.round(q[1] * 2);
  }
  /** I tratti vicini a [x, y]: `[via, k]` (il tratto da k-1 a k). */
  vicini(x, y) {
    const c = this.cella;
    const out = [];
    const visti = new Set();
    for (let ax = -1; ax <= 1; ax++) {
      for (let ay = -1; ay <= 1; ay++) {
        for (const t of this.griglia.get(Math.floor(x / c) + ax + ',' + (Math.floor(y / c) + ay)) ?? []) {
          const k = t[0] * 1e6 + t[1];
          if (visti.has(k)) continue;
          visti.add(k);
          out.push(t);
        }
      }
    }
    return out;
  }
}

/** Su quanti metri (circa) si leviga il cambio di corsia sulle carreggiate delle autostrade e delle superstrade. */
export const MORBIDEZZA_GRANDE_M = 80;

/** Oltre la sua carreggiata (più un poco), quanto costa ogni metro in più dalla via. */
const FUORI_COSTO = 1;
/** Fin dove, comunque, una via può essere quella del percorso (m). */
const FUORI_AL_PIU_M = 9;
/** E fin dove, se il percorso la stava già seguendo (m). */
const SEGUITA_AL_PIU_M = 14;
/**
 * E l'anello di una rotonda, fin dove (m). «Il percorso nella rotonda gira
 * fuori dall'anello»: TomTom disegna le rotonde a modo suo, spesso più
 * larghe (o più strette) di quelle di OpenStreetMap di dieci metri e più;
 * oltre i nove metri l'anello non era la via del percorso, e la fascia
 * seguiva il giro di TomTom, sul marciapiede e sulle case attorno. Lì però
 * non c'è da sbagliare: l'anello è a senso unico, gira come il percorso, e
 * nell'isola in mezzo non passa nessun'altra via.
 */
const ANELLO_AL_PIU_M = 15;
/** Passare da una via a un'altra dove si toccano. */
const CAMBIO_COSTO = 1.5;
/** E per ogni metro di salto di lato fra le due, oltre [SALTO_LIBERO_M]. */
const SALTO_COSTO = 60;
const SALTO_LIBERO_M = 3;

/**
 * La via sotto ogni punto del percorso: `[k, {i, av, t}]`, solo dove ce n'è
 * una vicina e nel verso giusto.
 *
 * Non punto per punto ognuno per conto suo: la scelta migliore lungo tutto il
 * tratto (Viterbi). Allo svincolo due rampe corrono affiancate a sei metri, e
 * la linea del calcolatore (pochi punti, una corda) passava in mezzo: la più
 * vicina era prima l'una e poi l'altra, e la fascia saltava di lato da una
 * rampa all'altra, sopra il parapetto e sotto la pensilina del casello. Da
 * una via si passa a un'altra dove si toccano (un nodo, una divisione); un
 * salto di lato fra due vie staccate costa tanto quanto è largo.
 */
function viePerIlPercorso(punti, dir, indice, passo) {
  const strade = indice.strade;
  const strati = [];
  let prima = null;
  for (let k = 0; k < punti.length; k++) {
    const [x, y] = punti[k];
    const perVia = new Map();
    for (const [i, kk] of indice.vicini(x, y)) {
      const v = strade[i];
      const t = sulTratto(v, kk, x, y);
      // Il percorso sta su questa via se è dentro la sua carreggiata (più un
      // poco): prima bastavano nove metri, e una rampa a una corsia prendeva
      // il percorso della carreggiata accanto; la fascia ci saltava sopra e
      // poi tornava indietro di colpo (lo zig-zag sulle rampe). Un poco più
      // in là costa, ma resta possibile: per non saltare su quella accanto.
      const mezza = ((v.avanti + v.indietro) * (v.lw ?? 3.5)) / 2 + (v.margini ? Math.max(v.margini[0], v.margini[1]) : 0);
      const limite = v.anello ? ANELLO_AL_PIU_M : Math.min(FUORI_AL_PIU_M, mezza + 2);
      if (t.d > (v.anello ? ANELLO_AL_PIU_M : SEGUITA_AL_PIU_M)) continue;
      const cos = t.tx * dir[k][0] + t.ty * dir[k][1];
      if (Math.abs(cos) < 0.7 || (v.senso && cos < 0)) continue;
      const av = cos > 0;
      const voto = t.d + 15 * (1 - Math.abs(cos)) + Math.max(0, t.d - limite) * FUORI_COSTO;
      const chiave = i * 2 + (av ? 1 : 0);
      if (!(voto < (perVia.get(chiave)?.voto ?? Infinity))) continue;
      perVia.set(chiave, { i, av, t, voto, dentro: t.d <= limite, lontana: t.d > (v.anello ? ANELLO_AL_PIU_M : FUORI_AL_PIU_M) });
    }
    const seguita = (c) => prima?.k === k - 1 && prima.stati.some((p) => p.i === c.i && p.av === c.av);
    const stati = [...perVia.values()].filter((c) => !c.lontana || seguita(c));
    // Una via solo «un poco più in là» non comincia da sola: continua quella
    // di prima. Dove non c'è nessuna via dentro, non si sa (come sempre).
    if (!stati.some((c) => c.dentro)) {
      const seguite = prima ? stati.filter((c) => prima.stati.some((p) => p.i === c.i && p.av === c.av)) : [];
      if (!seguite.length) continue;
      stati.length = 0;
      stati.push(...seguite);
    }
    for (const c of stati) {
      c.costo = c.voto;
      c.da = -1;
      if (!prima) continue;
      let meglio = Infinity;
      for (let j = 0; j < prima.stati.length; j++) {
        const p = prima.stati[j];
        let cambio = 0;
        if (p.i !== c.i || p.av !== c.av) {
          // Di lato rispetto al percorso: in avanti è solo strada fatta. Dopo
          // un tratto senza vie (un incrocio) si concede di più.
          const salto = Math.abs((c.t.qx - p.t.qx) * -dir[k][1] + (c.t.qy - p.t.qy) * dir[k][0]);
          cambio = CAMBIO_COSTO + SALTO_COSTO * Math.max(0, salto - SALTO_LIBERO_M - passo * (k - prima.k - 1));
        }
        if (p.costo + cambio < meglio) {
          meglio = p.costo + cambio;
          c.da = j;
        }
      }
      c.costo += meglio;
    }
    prima = { k, stati };
    strati.push(prima);
  }
  const fuori = [];
  if (!strati.length) return fuori;
  let s = strati.length - 1;
  let j = strati[s].stati.reduce((m, c, q, a) => (c.costo < a[m].costo ? q : m), 0);
  while (s >= 0 && j >= 0) {
    const c = strati[s].stati[j];
    fuori.push([strati[s].k, c]);
    j = c.da;
    s--;
  }
  return fuori.reverse();
}

/** Fin dove, lungo il percorso, si cerca la via che continua quella lasciata (m). */
const PONTE_AL_PIU_M = 160;
/** Da quanto lontano dalle vie, in mezzo, il percorso si è staccato da loro (m). */
const PONTE_STACCATO_M = 6;
/** Quante vie di fila, al più, fra quella lasciata e quella ritrovata. */
const PONTE_VIE = 3;

/**
 * Dove il percorso si stacca dalle vie e poi le ritrova, in mezzo sta sulla
 * via che le unisce.
 *
 * «La fascia attraversa il prato a zig-zag invece di seguire una strada»: in
 * un sottopasso la linea del calcolatore (la sua mappa non è questa) passava
 * a venti metri dalla galleria disegnata, oltre quanto si concede a una via
 * già seguita; lì sotto «non si sapeva», e la fascia seguiva la linea sul
 * prato, per poi agganciarsi per qualche metro a un'altra galleria che
 * arriva allo stesso nodo. Ma da una via si esce solo dai suoi capi: se la
 * via [A] su cui il percorso stava finisce dove comincia (o dove passa) una
 * via [B] su cui lo si ritrova più avanti — direttamente o con un paio di
 * vie in mezzo — e la strada lungo le vie è lunga quanto quella fatta dal
 * percorso, allora in mezzo il percorso sta su quelle vie. I punti in mezzo
 * si mettono lungo la catena, a passo uguale. Solo dove il percorso si
 * stacca davvero ([PONTE_STACCATO_M]): dentro un incrocio qualunque, dove
 * taglia l'angolo di poco, resta tutto com'era.
 *
 * Cambia [via], [avanti] e [sul] (vedi `corsieLungoIlPercorso`).
 */
function pontiLungoLeVie(punti, indice, via, avanti, sul, passo) {
  const strade = indice.strade;
  const n = punti.length;
  /** Il punto a [s] metri della via [v], con la sua direzione. */
  const sulla = (v, s) => {
    const p = v.xy;
    let k = 1;
    while (k < p.length - 1 && v.sxy[k] < s) k++;
    const l = v.sxy[k] - v.sxy[k - 1] || 1e-9;
    const u = Math.max(0, Math.min(1, (s - v.sxy[k - 1]) / l));
    return { qx: p[k - 1][0] + (p[k][0] - p[k - 1][0]) * u, qy: p[k - 1][1] + (p[k][1] - p[k - 1][1]) * u, tx: (p[k][0] - p[k - 1][0]) / l, ty: (p[k][1] - p[k - 1][1]) / l, s };
  };
  /**
   * Le catene di vie dal punto [s] della via [i] (percorsa [av]) fino alla
   * via [ib] (percorsa [avb]) al suo punto [sb]: i pezzi `[via, av, da, a]`
   * in metri lungo ogni via, al più lunghi [resta] in tutto.
   */
  const catena = (i, av, s, ib, avb, sb, resta, fatte = []) => {
    const v = strade[i];
    if (i === ib && av === avb && (av ? sb >= s : sb <= s)) return Math.abs(sb - s) <= resta ? [[i, av, s, sb]] : null;
    if (fatte.length >= PONTE_VIE || fatte.includes(i)) return null;
    const capo = av ? v.xy.length - 1 : 0;
    const lungo = Math.abs(v.sxy[capo] - s);
    if (lungo > resta) return null;
    for (const [j, k] of indice.nodi.get(indice.chiaveNodo(v.xy[capo])) ?? []) {
      if (j === i) continue;
      const w = strade[j];
      for (const avw of [true, false]) {
        if (avw ? k >= w.xy.length - 1 : k <= 0 || w.senso) continue;
        const c = catena(j, avw, w.sxy[k], ib, avb, sb, resta - lungo, [...fatte, i]);
        if (c) return [[i, av, s, v.sxy[capo]], ...c];
      }
    }
    return null;
  };
  // I tratti di fila sulla stessa via: [da, a] (indici dei punti).
  const tratti = [];
  for (let k = 0; k < n; ) {
    let j = k;
    while (j < n && via[j] === via[k] && avanti[j] === avanti[k]) j++;
    if (via[k] >= 0) tratti.push([k, j - 1]);
    k = j;
  }
  for (let t = 0; t + 1 < tratti.length; t++) {
    const ka = tratti[t][1];
    for (let u = t + 1; u < tratti.length; u++) {
      const kb = tratti[u][0];
      const fatta = (kb - ka) * passo;
      if (fatta > PONTE_AL_PIU_M) break;
      // (Due tratti attaccati: fra loro non manca niente.)
      if (kb - ka < 2) break;
      const pezzi = catena(via[ka], avanti[ka] === 1, sul[ka].s, via[kb], avanti[kb] === 1, sul[kb].s, fatta * 1.3 + 8);
      if (!pezzi) continue;
      const lunga = pezzi.reduce((m, q) => m + Math.abs(q[3] - q[2]), 0);
      if (Math.abs(lunga - fatta) > Math.max(8, 0.3 * fatta)) continue;
      // I punti in mezzo lungo la catena, a passo uguale.
      const nuovi = [];
      let staccato = 0;
      for (let k = ka + 1; k < kb; k++) {
        let resta = (lunga * (k - ka)) / (kb - ka);
        let q = pezzi[0];
        for (const p of pezzi) {
          q = p;
          if (resta <= Math.abs(p[3] - p[2])) break;
          resta -= Math.abs(p[3] - p[2]);
        }
        const c = sulla(strade[q[0]], q[2] + (q[1] ? 1 : -1) * Math.min(resta, Math.abs(q[3] - q[2])));
        c.d = Math.hypot(punti[k][0] - c.qx, punti[k][1] - c.qy);
        // (Quanto il percorso sta lontano dalle vie: dalla via che aveva, se ne aveva una vicina.)
        staccato = Math.max(staccato, via[k] === q[0] ? Math.min(c.d, sul[k].d) : c.d);
        nuovi.push([q[0], q[1], c]);
      }
      if (staccato <= PONTE_STACCATO_M) break;
      nuovi.forEach(([i, av, c], j) => {
        via[ka + 1 + j] = i;
        avanti[ka + 1 + j] = av ? 1 : 0;
        sul[ka + 1 + j] = c;
      });
      t = u - 1;
      break;
    }
  }
}

/** Il tratto [k-1, k] della via [v] più vicino a [x, y]: distanza, punto, direzione, normale, scostamento. */
function sulTratto(v, k, x, y) {
  const a = v.xy[k - 1];
  const b = v.xy[k];
  const dx = b[0] - a[0];
  const dy = b[1] - a[1];
  const l2 = dx * dx + dy * dy || 1e-9;
  const u = Math.max(0, Math.min(1, ((x - a[0]) * dx + (y - a[1]) * dy) / l2));
  const qx = a[0] + dx * u;
  const qy = a[1] + dy * u;
  const l = Math.sqrt(l2);
  // [s]: i metri lungo la via (per il raccordo).
  const s = v.sxy ? v.sxy[k - 1] + u * l : 0;
  return { d: Math.hypot(x - qx, y - qy), qx, qy, tx: dx / l, ty: dy / l, s };
}

/** Da quanti gradi in su, passando da una via all'altra, la fascia ha uno spigolo (vedi `fasciaSullaCorsia`). */
const SPIGOLO_GRADI = 20;
/** Da tanto in su, uno spigolo sulla stessa via è TomTom che torna indietro (vedi `corsieLungoIlPercorso`). */
const RITORNO_GRADI = 150;
/** E la svolta vera arriva entro tanto (m). */
const RITORNO_VICINO_M = 30;
/** E al più quanti metri senza via fra le due (dentro l'incrocio). */
const SPIGOLO_VUOTO_M = 40;
/** Il percorso va di traverso alla via sotto se il coseno fra i due versi è sotto questo (una decina di gradi). */
const TRAVERSO_COS = Math.cos(Math.PI / 18);

/**
 * Su quale corsia sta il percorso, punto per punto: di quanto spostarlo di
 * lato (a sinistra positivo, rispetto al suo verso).
 *
 * [punti]: `[x, y]` della linea del percorso già sulla strada, uno ogni
 * [passo] metri da [s0]; [indice]: un [IndiceCorsie]. Per ogni punto la via
 * sotto (vicina e nel verso giusto); dove il percorso passa da una via a
 * un'altra con altri rami attorno c'è una manovra, e la sua direzione (vedi
 * [direzioneManovra]). La corsia: per la prossima manovra entro
 * [orizzonte] metri (in autostrada di più), dalle frecce della via se le ha
 * (`turn:lanes`), o dai suggerimenti di chi calcola il percorso
 * ([suggerimenti]: `{s, giuste: [bool, …]}` da sinistra, come le corsie di
 * TomTom), altrimenti la più a destra (o la più a sinistra per girare a
 * sinistra). Il cambio di corsia si fa piano, in una trentina di metri, ma
 * non attraverso uno spigolo: dove si passa da una via a un'altra girando
 * (o si torna indietro sulla stessa) lo spostamento di lato prima e dopo è
 * quello della sua corsia, ognuno per conto suo (lì «di lato» cambia
 * verso). Lo spigolo della fascia lo mette `fasciaSullaCorsia` (percorso.js)
 * dove le due corsie si incontrano.
 *
 * Restituisce `{sposta, resto, vie, corsie, manovre, spigoli, centri, versi}`:
 * lo spostamento di ogni punto, la via e la corsia sotto (-1 dove non si
 * sa), le manovre trovate, le svolte (`{k, kb, pA, tA, pB, tB, gradi}`:
 * l'ultimo punto prima dello spigolo e il primo noto dopo, il mezzo della
 * corsia in quei punti e la sua direzione, e di quanto si gira), il mezzo
 * della corsia sotto ogni punto (`[x, y]`, `null` dove non si sa) e la sua
 * direzione; e `resto`, di quanto la fascia sta ancora di lato rispetto a
 * quel mezzo mentre passa da una corsia all'altra (vedi il punto 6).
 */
export function corsieLungoIlPercorso(punti, indice, { passo = 4, s0 = 0, orizzonte = 300, orizzonteGrande = 1200, suggerimenti = [], morbidezza = 32 } = {}) {
  const n = punti.length;
  const strade = indice.strade;
  const dir = punti.map((_, k) => {
    const a = punti[Math.max(0, k - 1)];
    const b = punti[Math.min(n - 1, k + 1)];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
    return [(b[0] - a[0]) / l, (b[1] - a[1]) / l];
  });
  // 1. La via sotto ogni punto.
  const via = new Int32Array(n).fill(-1);
  const avanti = new Uint8Array(n);
  const sul = new Array(n).fill(null);
  for (const [k, c] of viePerIlPercorso(punti, dir, indice, passo)) {
    via[k] = c.i;
    avanti[k] = c.av ? 1 : 0;
    sul[k] = c.t;
  }
  pontiLungoLeVie(punti, indice, via, avanti, sul, passo);
  // Un pezzo di via di un paio di punti fra due altre (dove due vie partono
  // dallo stesso nodo, una rampa e la strada che continua) non è la via
  // del percorso: lì non si sa. Ma una via corta fatta quasi tutta, e in
  // fila con quelle di prima e di dopo, sì (un sottopasso di dieci metri fra
  // due pezzi all'aperto: lì sotto la fascia, senza una corsia, ballava).
  // Non il pezzetto di traverso che in un incrocio unisce due vie: con lui
  // la fascia rifarebbe la sua piega.
  const comeVa = (k) => (avanti[k] ? [sul[k].tx, sul[k].ty] : [-sul[k].tx, -sul[k].ty]);
  const inFila = (a, b) => {
    if (via[a] < 0 || via[b] < 0) return false;
    const [u, w] = [comeVa(a), comeVa(b)];
    return u[0] * w[0] + u[1] * w[1] >= Math.cos((SPIGOLO_GRADI * Math.PI) / 180);
  };
  const corti = [];
  for (let k = 0; k < n; ) {
    let j = k;
    while (j < n && via[j] === via[k]) j++;
    if (via[k] >= 0 && (j - k) * passo < 12 && k > 0 && j < n) {
      const tutta = Math.abs(sul[j - 1].s - sul[k].s) + passo >= 0.6 * strade[via[k]].sxy.at(-1);
      if (!tutta || !inFila(k - 1, k) || !inFila(j - 1, j)) corti.push([k, j]);
    }
    k = j;
  }
  for (const [k, j] of corti) via.fill(-1, k, j);
  // 2. Le manovre: dove si cambia via, con altri rami da cui uscire. E per
  // ogni punto quante corsie ha la via dopo, se ci si arriva senza manovra:
  // chi va dritto non prende una corsia che finisce (quella d'accelerazione).
  const manovre = [];
  const corsieDopo = new Float64Array(n).fill(Infinity);
  let ultimo = -1;
  let inizioTratto = 0;
  for (let k = 0; k < n; k++) {
    if (via[k] < 0) continue;
    if (ultimo >= 0 && via[k] !== via[ultimo]) {
      const m = manovraFra(punti, dir, indice, via[ultimo], via[k], ultimo, k, avanti[ultimo], passo);
      if (m) manovre.push({ ...m, s: s0 + m.k * passo });
      else {
        /* Dalla carreggiata a una rampa senza una manovra trovata (fra le
         * due un pezzetto di via che non si sa, e il nodo coi rami resta lì):
         * è un'uscita, non una corsia che finisce. Chi esce sta a destra, e
         * la rampa (col suo raccordo) parte da lì; con una corsia sola dopo,
         * il percorso andava sulla corsia di sinistra e tornava a destra
         * proprio prima dell'uscita, di traverso alle righe. */
        const a = strade[via[ultimo]];
        const b = strade[via[k]];
        if (unaRampa(a.hw) || !unaRampa(b.hw)) corsieDopo.fill(avanti[k] ? b.avanti : b.indietro, inizioTratto, k);
      }
      inizioTratto = k;
    }
    ultimo = k;
  }
  // 3. La corsia, punto per punto, per la prossima manovra.
  const corsie = new Int32Array(n).fill(-1);
  const sposta = new Float64Array(n).fill(NaN);
  // Il mezzo della corsia, e la sua direzione, dove si sa; e quanto ci
  // mette il raccordo della via (che è già morbido: non si leviga).
  const centro = new Array(n).fill(null);
  const versoCorsia = new Array(n).fill(null);
  const raccordo = new Float64Array(n);
  const raccordoInizio = new Float64Array(n);
  const raccordoFine = new Float64Array(n);
  const diRaccordo = new Float64Array(n).fill(NaN);
  /** Lo spostamento di lato del punto [k] fino al mezzo della corsia, per chi va verso [d]. */
  const di = (k, d) => {
    const nx = -d[1];
    const ny = d[0];
    sposta[k] = (centro[k][0] - punti[k][0]) * nx + (centro[k][1] - punti[k][1]) * ny;
    diRaccordo[k] = raccordo[k] * (-versoCorsia[k][1] * nx + versoCorsia[k][0] * ny);
  };
  let mi = 0;
  for (let k = 0; k < n; k++) {
    if (via[k] < 0) continue;
    while (mi < manovre.length && manovre[mi].k <= k) mi++;
    const v = strade[via[k]];
    const av = avanti[k] === 1;
    const nc = av ? v.avanti : v.indietro;
    if (!nc) continue;
    const m = manovre[mi];
    const lontano = grande(v.hw) ? orizzonteGrande : orizzonte;
    const d = m && (m.k - k) * passo <= lontano ? m.dir : 'through';
    let adatte = null;
    const frecce = av ? v.frecce : v.frecceIndietro;
    if (frecce && m && d !== 'through') adatte = corsieAdatte(frecce, d);
    else if (frecce) adatte = corsieAdatte(frecce, 'through');
    const sugg = m && suggerimenti.find((g) => Math.abs(g.s - m.s) < 80 && g.giuste?.length === nc && g.giuste.some(Boolean));
    if (sugg) adatte = sugg.giuste.map((g, i) => (g ? i : -1)).filter((i) => i >= 0);
    let c = v.condivisa ? 0 : scegliCorsia(nc, d, adatte);
    if (corsieDopo[k] < nc) c = Math.min(c, Math.max(0, corsieDopo[k] - 1));
    // Sul pezzo con la corsia d'accelerazione o di decelerazione (vedi
    // [raccordi]), senza frecce: chi va dritto resta sulle corsie che vanno
    // dritte, chi esce a destra prende quella in più.
    const inPiu = av ? (v.raccordo?.ausiliaria ?? 0) : 0;
    if (inPiu && !frecce && !sugg && (d === 'through' || aSinistra(d))) c = Math.min(c, Math.max(0, nc - 1 - inPiu));
    corsie[k] = c;
    // Il mezzo della corsia (col raccordo della via, vedi [raccordi]), e
    // quanto sta di lato rispetto al percorso.
    const t = sul[k];
    const lunga = v.sxy?.at(-1) ?? 0;
    const verso = av ? 1 : -1;
    // (Il raccordo dell'inizio della via e quello della fine, ognuno per sé: vedi sotto.)
    raccordoInizio[k] = v.raccordo?.t0 > 0 && v.sxy ? spostamentoRaccordo({ ...v.raccordo, t1: 0 }, t.s, lunga) * verso : 0;
    raccordoFine[k] = v.raccordo?.t1 > 0 && v.sxy ? spostamentoRaccordo({ ...v.raccordo, t0: 0 }, t.s, lunga) * verso : 0;
    const or = raccordoInizio[k] + raccordoFine[k];
    const o = centroCorsia(v, c, av) + or;
    const nx = (av ? -t.ty : t.ty) * o;
    const ny = (av ? t.tx : -t.tx) * o;
    centro[k] = [t.qx + nx, t.qy + ny];
    versoCorsia[k] = av ? [t.tx, t.ty] : [-t.tx, -t.ty];
    raccordo[k] = or;
    di(k, dir[k]);
  }
  /* Dove si passa da una via alla successiva e la corsia da tenere sta più
   * in là (una corsia sola che diventa tre: chi va dritto tiene la destra),
   * il raccordo della via nuova la fa partire ancora più in là, per poi
   * tornare: inseguendola, la fascia andava oltre e tornava indietro,
   * un'onda di un metro in trenta. La fascia punta invece a dove la corsia
   * sta a raccordo finito: del raccordo si toglie quanto allontana la corsia
   * da quella di prima (tutto, o quel tanto che basta a farle combaciare).
   * Chi prende una rampa, la cui corsia grazie al raccordo comincia proprio
   * sotto di lui, non ha niente da togliere. */
  for (let b = 1; b < n; b++) {
    const a = b - 1;
    if (!centro[a] || !centro[b] || (via[a] === via[b] && avanti[a] === avanti[b])) continue;
    let tx = versoCorsia[a][0] + versoCorsia[b][0];
    let ty = versoCorsia[a][1] + versoCorsia[b][1];
    const l = Math.hypot(tx, ty);
    // (Uno spigolo: lì la curva la fa la svolta.)
    if (versoCorsia[a][0] * versoCorsia[b][0] + versoCorsia[a][1] * versoCorsia[b][1] < Math.cos((SPIGOLO_GRADI * Math.PI) / 180) || l < 1e-6) continue;
    tx /= l;
    ty /= l;
    let salto = (centro[b][0] - centro[a][0]) * -ty + (centro[b][1] - centro[a][1]) * tx;
    /** Toglie al punto [k] la parte [quanto] del raccordo [parte]. */
    const togli = (k, parte, quanto) => {
      const d = parte[k] * quanto;
      centro[k] = [centro[k][0] + versoCorsia[k][1] * d, centro[k][1] - versoCorsia[k][0] * d];
      parte[k] -= d;
      raccordo[k] -= d;
      di(k, dir[k]);
    };
    if (raccordoInizio[b] * salto > 1e-3) {
      const quanto = Math.min(1, salto / raccordoInizio[b]);
      salto -= quanto * raccordoInizio[b];
      for (let k = b; k < n && via[k] === via[b] && avanti[k] === avanti[b]; k++) togli(k, raccordoInizio, quanto);
    }
    if (raccordoFine[a] * salto < -1e-3) {
      const quanto = Math.min(1, -salto / raccordoFine[a]);
      for (let k = a; k >= 0 && via[k] === via[a] && avanti[k] === avanti[a]; k--) togli(k, raccordoFine, quanto);
    }
  }
  // 4. Gli spigoli: dove si passa da una via all'altra (o si torna indietro
  // sulla stessa) girando di almeno [SPIGOLO_GRADI].
  const spigoli = [];
  let kp = -1;
  for (let k = 0; k < n; k++) {
    if (!centro[k]) continue;
    if (kp >= 0 && (via[k] !== via[kp] || avanti[k] !== avanti[kp]) && (k - kp) * passo <= SPIGOLO_VUOTO_M) {
      const a = versoCorsia[kp];
      const b = versoCorsia[k];
      const gradi = (Math.atan2(Math.abs(a[0] * b[1] - a[1] * b[0]), a[0] * b[0] + a[1] * b[1]) * 180) / Math.PI;
      /* Da un pezzo all'altro dello stesso anello non si svolta: si gira.
       * In OpenStreetMap l'anello di una rotonda e' spezzato in tanti pezzi
       * di via, e su un anello piccolo ogni passaggio superava i venti gradi:
       * una «svolta» con la sua curva dopo l'altra, e la fascia attorno
       * all'isola veniva a denti di sega («la linea a zig-zag alla
       * rotonda»). */
      const sullAnello = strade[via[k]]?.anello && strade[via[kp]]?.anello && avanti[k] === avanti[kp];
      if (gradi >= SPIGOLO_GRADI && !sullAnello) spigoli.push({ k: kp, kb: k, pA: centro[kp], tA: a, pB: centro[k], tB: b, gradi });
    }
    kp = k;
  }
  /* TomTom a volte passa l'incrocio, tocca un punto qualche metro più in là
   * (una rotondina che per lui è un punto) e torna indietro sulla stessa
   * via, per poi girare: sulla strada è una svolta stretta all'incrocio, e
   * si fa lì. La fascia disegnava anche quel pezzo in più, andata e
   * ritorno, col nodo in cima al «V». Il ritorno sulla stessa via e la
   * svolta subito dopo sono una svolta sola, dalla corsia di prima a quella
   * di dopo. */
  for (let j = 0; j + 1 < spigoli.length; j++) {
    const g1 = spigoli[j];
    const g2 = spigoli[j + 1];
    if (g1.gradi < RITORNO_GRADI || via[g1.k] !== via[g1.kb] || (g2.k - g1.kb) * passo > RITORNO_VICINO_M) continue;
    const a = g1.tA;
    const b = g2.tB;
    const gradi = (Math.atan2(Math.abs(a[0] * b[1] - a[1] * b[0]), a[0] * b[0] + a[1] * b[1]) * 180) / Math.PI;
    spigoli.splice(j, 2, { k: g1.k, kb: g2.kb, pA: g1.pA, tA: a, pB: g2.pB, tB: b, gradi });
  }
  // Accanto a uno spigolo il verso del percorso è quello del suo pezzo (non
  // la media col pezzo di là, di traverso): lo stesso con cui la fascia
  // sposta i punti (`fasciaSullaCorsia`); -1 l'ultimo punto prima, +1 il
  // primo dopo. E dove il percorso va di traverso alla sua via (vicino alle
  // svolte il calcolatore taglia l'angolo, o lo supera e torna) lo
  // spostamento di lato non dice dov'è la corsia: lì non si sa (la
  // levigatura lo porterebbe ai punti accanto); la fascia lì segue i mezzi
  // delle corsie ([centri]).
  const bordo = new Map();
  for (const g of spigoli) bordo.set(g.k, -1).set(g.k + 1, 1);
  for (let k = 0; k < n; k++) {
    if (!centro[k]) continue;
    let d = dir[k];
    if (bordo.has(k)) {
      const a = punti[bordo.get(k) < 0 ? Math.max(0, k - 1) : k];
      const b = punti[bordo.get(k) < 0 ? k : Math.min(n - 1, k + 1)];
      const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
      d = [(b[0] - a[0]) / l, (b[1] - a[1]) / l];
      di(k, d);
    }
    if (Math.abs(d[0] * versoCorsia[k][0] + d[1] * versoCorsia[k][1]) < TRAVERSO_COS) {
      sposta[k] = NaN;
      diRaccordo[k] = NaN;
    }
  }
  // 5. Dove non si sa (dentro gli incroci) si va dritti fra prima e dopo; poi
  // piano (i cambi di corsia; il raccordo lungo una via no, è già morbido). Pezzo
  // per pezzo, fra uno spigolo e l'altro: allo spigolo il pezzo continua col
  // suo ultimo valore (non con la media dei soli punti di qua), la corsia
  // arriva fin lì intera.
  //
  // «In fondo il percorso fa uno scalino a zig-zag»: in autostrada il cambio
  // di corsia in una trentina di metri, visto da dietro l'auto a qualche
  // centinaio di metri, è un dente: la prospettiva schiaccia la strada e
  // la S diventa due spigoli. Sulle carreggiate delle autostrade e delle
  // superstrade (non sulle rampe) il passaggio è più lungo,
  // [MORBIDEZZA_GRANDE_M], come lo fa chi guida a cento all'ora.
  const r = Math.max(1, Math.round(morbidezza / passo / 2));
  const rGrande = Math.max(r, Math.round(MORBIDEZZA_GRANDE_M / passo / 2));
  const raggi = raggiDellaLevigatura(via, (i) => (carreggiataGrande(strade[i].hw) ? rGrande : r), r);
  /** I raggi della levigatura del pezzo [lo]..[hi], coi [prima] e [dopo] punti fermi ai due capi. */
  const raggiDi = (lo, hi, prima, dopo) => {
    const out = new Int32Array(prima + hi + 1 - lo + dopo);
    out.fill(raggi[lo], 0, prima);
    out.set(raggi.subarray(lo, hi + 1), prima);
    out.fill(raggi[hi], prima + hi + 1 - lo);
    return out;
  };
  const rMax = raggi.some((x) => x === rGrande) ? rGrande : r;
  const liscio = new Float64Array(n);
  let lo = 0;
  for (const hi of [...spigoli.map((g) => g.k), n - 1]) {
    // Il raccordo, lungo una via sola: dove si passa da una via all'altra
    // (o dove non si sa) quello che cambia resta nella parte che si leviga,
    // che non salti (il raccordo di un ramo comincia dove finisce la corsia
    // dell'altra via, non da zero).
    const racc = new Float64Array(hi + 1 - lo);
    for (let j = 1; j < racc.length; j++) {
      const k = lo + j;
      const stessa = via[k] >= 0 && via[k] === via[k - 1] && !Number.isNaN(diRaccordo[k]) && !Number.isNaN(diRaccordo[k - 1]);
      racc[j] = racc[j - 1] + (stessa ? diRaccordo[k] - diRaccordo[k - 1] : 0);
    }
    const pezzo = riempi(sposta.slice(lo, hi + 1).map((v, j) => v - racc[j]));
    const prima = lo > 0 ? 2 * rMax : 0;
    const dopo = hi < n - 1 ? 2 * rMax : 0;
    const lungo = new Float64Array(prima + pezzo.length + dopo);
    lungo.fill(pezzo[0], 0, prima);
    lungo.set(pezzo, prima);
    lungo.fill(pezzo[pezzo.length - 1], prima + pezzo.length);
    const l = liscia(lungo, raggiDi(lo, hi, prima, dopo));
    for (let j = 0; j < pezzo.length; j++) liscio[lo + j] = l[prima + j] + racc[j];
    lo = hi + 1;
  }
  /* 6. Gli scalini. «La fascia fa una piega brusca in mezzo alla corsia»: lo
   * spostamento di lato qui sopra si misura dalla linea del calcolatore, e
   * levigato perde quello che di quella linea compensava le pieghe: dove lei
   * fa un dente (due punti a scatto, una corda che taglia la curva) la
   * fascia lo rifaceva, in mezzo a una corsia dritta. La fascia sta invece
   * sul mezzo della corsia ([centri]: liscio quanto l'asfalto, che parte
   * dalla stessa linea), e di morbido serve solo il passaggio fra un mezzo e
   * l'altro: il cambio di corsia, la via di dopo con la corsia un po' più
   * in là. Qui, per ogni punto, quanto manca ancora (o già) a quel
   * passaggio, a sinistra positivo: gli scalini fra un mezzo e l'altro
   * messi in fila e levigati, meno gli scalini stessi. Zero lungo una
   * corsia, lontano dai cambi. */
  const resto = new Float64Array(n);
  /** Di quanto il mezzo della corsia scatta di lato fra i punti [a] e [b] (i due noti di fila). */
  const scalinoFra = (a, b) => {
    if (b === a + 1) {
      if (via[a] === via[b] && corsie[a] === corsie[b] && avanti[a] === avanti[b]) return 0;
      // Due punti accanto: di traverso alle due corsie, quanto dista un mezzo dall'altro.
      let tx = versoCorsia[a][0] + versoCorsia[b][0];
      let ty = versoCorsia[a][1] + versoCorsia[b][1];
      const l = Math.hypot(tx, ty);
      if (l < 1e-6) return 0;
      tx /= l;
      ty /= l;
      return (centro[b][0] - centro[a][0]) * -ty + (centro[b][1] - centro[a][1]) * tx;
    }
    // Con un buco in mezzo (un incrocio): quanto cambia, di lato, la strada
    // dal percorso al mezzo della corsia (nel buco la fascia segue il
    // percorso, spostato piano dall'uno all'altro: vedi `fasciaSullaCorsia`).
    const dx = punti[b][0] - punti[a][0];
    const dy = punti[b][1] - punti[a][1];
    const l = Math.hypot(dx, dy);
    if (l < 1e-6) return 0;
    const vx = centro[b][0] - punti[b][0] - (centro[a][0] - punti[a][0]);
    const vy = centro[b][1] - punti[b][1] - (centro[a][1] - punti[a][1]);
    return (vx * -dy + vy * dx) / l;
  };
  lo = 0;
  for (const hi of [...spigoli.map((g) => g.k), n - 1]) {
    const scala = new Float64Array(hi + 1 - lo).fill(NaN);
    let prima = -1;
    let somma = 0;
    for (let k = lo; k <= hi; k++) {
      if (!centro[k]) continue;
      if (prima >= 0) somma += scalinoFra(prima, k);
      scala[k - lo] = somma;
      prima = k;
    }
    if (prima >= 0) {
      riempi(scala);
      const prima2 = lo > 0 ? 2 * rMax : 0;
      const dopo = hi < n - 1 ? 2 * rMax : 0;
      const lungo = new Float64Array(prima2 + scala.length + dopo);
      lungo.fill(scala[0], 0, prima2);
      lungo.set(scala, prima2);
      lungo.fill(scala[scala.length - 1], prima2 + scala.length);
      const l = liscia(lungo, raggiDi(lo, hi, prima2, dopo));
      for (let j = 0; j < scala.length; j++) resto[lo + j] = l[prima2 + j] - scala[j];
    }
    lo = hi + 1;
  }
  // Quanto la linea agganciata sta lontana dall'asse della sua via.
  const scarti = sul.map((t) => t?.d ?? 0);
  return { sposta: liscio, resto, vie: via, corsie, manovre, spigoli, centri: centro, versi: versoCorsia, scarti };
}

/** Le direzioni dei rami da cui si esce dal nodo [q], in radianti, senza quello da cui si arriva. */
function ramiDa(indice, q, arrivo) {
  const out = [];
  for (const [i, k] of indice.nodi.get(indice.chiaveNodo(q)) ?? []) {
    const v = indice.strade[i];
    const p = v.xy;
    // In avanti (verso la fine), e indietro se la via è a doppio senso.
    for (const [passo, ok] of [
      [1, k < p.length - 1],
      [-1, k > 0 && !v.senso],
    ]) {
      if (!ok) continue;
      let j = k;
      let d = 0;
      while (j + passo >= 0 && j + passo < p.length && d < 20) {
        d += Math.hypot(p[j + passo][0] - p[j][0], p[j + passo][1] - p[j][1]);
        j += passo;
      }
      const a = Math.atan2(p[j][1] - q[1], p[j][0] - q[0]);
      // Il ramo da cui si arriva (all'indietro) non è un'uscita.
      if (Math.cos(a - arrivo - Math.PI) > 0.94) continue;
      out.push({ i, a });
    }
  }
  return out;
}

/** La manovra fra la via [ia] (fino al punto [ka]) e la via [ib] (dal punto [kb]), se è un incrocio. */
function manovraFra(punti, dir, indice, ia, ib, ka, kb, av, passo = 4) {
  const b = indice.strade[ib];
  // Il nodo: il punto della via [ib] più vicino a dove il percorso ci arriva.
  let q = null;
  let bd = Infinity;
  for (const p of b.xy) {
    const d = Math.hypot(p[0] - punti[kb][0], p[1] - punti[kb][1]) + Math.hypot(p[0] - punti[ka][0], p[1] - punti[ka][1]);
    if (d < bd && (indice.nodi.get(indice.chiaveNodo(p)) ?? []).some(([i]) => i === ia)) {
      bd = d;
      q = p;
    }
  }
  if (!q) return null;
  // Come si arriva: la direzione del percorso una ventina di metri prima.
  const venti = Math.round(20 / passo);
  const prima = Math.max(0, ka - venti);
  const arrivo = Math.atan2(punti[ka][1] - punti[prima][1], punti[ka][0] - punti[prima][0]) || Math.atan2(dir[ka][1], dir[ka][0]);
  const rami = ramiDa(indice, q, arrivo);
  if (rami.length < 2) return null;
  const dopo = Math.min(punti.length - 1, kb + venti);
  const uscita = Math.atan2(punti[dopo][1] - punti[kb][1], punti[dopo][0] - punti[kb][0]);
  const gradi = (x) => (Math.atan2(Math.sin(x - arrivo), Math.cos(x - arrivo)) * 180) / Math.PI;
  // Il ramo del percorso: quello che va più come il percorso dopo il nodo.
  let mio = rami[0];
  for (const r of rami) if (Math.cos(r.a - uscita) > Math.cos(mio.a - uscita)) mio = r;
  const altri = rami.filter((r) => r !== mio).map((r) => gradi(r.a));
  return { k: kb, dir: direzioneManovra(gradi(mio.a), altri), nodo: q, angolo: gradi(mio.a), altri, av };
}

/** I buchi (NaN) riempiti in linea retta fra i valori attorno; ai capi il più vicino. */
export function riempi(a) {
  const n = a.length;
  let prima = -1;
  for (let k = 0; k <= n; k++) {
    if (k < n && Number.isNaN(a[k])) continue;
    if (k - prima > 1) {
      for (let j = prima + 1; j < k; j++) {
        if (prima < 0 && k >= n) a[j] = 0;
        else if (prima < 0) a[j] = a[k];
        else if (k >= n) a[j] = a[prima];
        else a[j] = a[prima] + ((a[k] - a[prima]) * (j - prima)) / (k - prima);
      }
    }
    prima = k;
  }
  return a;
}

/**
 * I raggi della levigatura punto per punto (vedi [liscia]), dalle vie sotto
 * ([via]: indici, -1 dove non si sa) e da [raggioDi] (il raggio di una via);
 * [r]: quello dove non si sa niente.
 *
 * «La linea del percorso va a zig-zag prima dell'uscita», «la fascia è
 * ondulata invece di stare su una corsia». Il raggio cambiava di colpo:
 * venti punti sulla carreggiata dell'autostrada, quattro nei buchi (un
 * incrocio, un pezzetto di via fra due, il nodo dove si stacca la rampa) e
 * sulla rampa. Una media mobile col raggio che salta non è più monotona:
 * un cambio di corsia (o il passaggio alla rampa) diventava un'onda, avanti
 * e indietro di mezzo metro e più, una volta a ogni buco. Adesso un buco
 * prende il raggio più largo dei due capi, e da un punto all'altro il
 * raggio cambia al più di uno: con raggi così la media mobile di una salita
 * resta una salita (il passo dopo toglie i punti più bassi o aggiunge i più
 * alti), e la S non fa onde.
 */
export function raggiDellaLevigatura(via, raggioDi, r) {
  const n = via.length;
  const out = new Int32Array(n);
  let prima = -1;
  for (let k = 0; k < n; k++) {
    if (via[k] < 0) continue;
    out[k] = raggioDi(via[k]);
    // Il buco da [prima] a qui: il raggio più largo dei due capi.
    const buco = Math.max(prima >= 0 ? out[prima] : 0, out[k]);
    for (let j = prima + 1; j < k; j++) out[j] = prima >= 0 ? buco : out[k];
    prima = k;
  }
  for (let j = prima + 1; j < n; j++) out[j] = prima >= 0 ? out[prima] : r;
  // Al più uno di differenza fra due punti accanto (in su, mai in giù).
  for (let k = 1; k < n; k++) out[k] = Math.max(out[k], out[k - 1] - 1);
  for (let k = n - 2; k >= 0; k--) out[k] = Math.max(out[k], out[k + 1] - 1);
  return out;
}

/**
 * Una media mobile di ±[r] punti (due volte: il cambio di corsia è una S
 * morbida). [r]: un numero, o uno per punto (più larga in autostrada; da un
 * punto all'altro al più uno di differenza, vedi [raggiDellaLevigatura]).
 */
export function liscia(a, r) {
  let x = Float64Array.from(a);
  for (let giro = 0; giro < 2; giro++) {
    const y = new Float64Array(x.length);
    for (let k = 0; k < x.length; k++) {
      let s = 0;
      let c = 0;
      const rk = typeof r === 'number' ? r : r[k];
      for (let j = Math.max(0, k - rk); j <= Math.min(x.length - 1, k + rk); j++) {
        s += x[j];
        c++;
      }
      y[k] = s / c;
    }
    x = y;
  }
  return x;
}

/**
 * Quanto lo zoom chiesto dall'app (secondo la velocità) si avvicina nella
 * vista «Corsie», e fin dove: le corsie si devono contare.
 *
 * Era 2,5. Dal campo, in auto: «zoom ancora sballato, troppo vicino, non
 * cambia se sono in prossimità di svincolo o meno». In auto lo zoom di
 * partenza è 17,9 + 0,2 (`piuVicina3dInAuto`): con 2,5 si arrivava a 20,6,
 * proprio il tetto, e l'avvicinarsi a una svolta (fino a +0,3,
 * `zoomInGuida`) finiva tutto sopra il tetto, tagliato. Con 1,8 lo zoom di
 * sempre resta sotto il tetto anche arrivando a una svolta: la strada si
 * vede più larga, e la svolta si avvicina davvero.
 */
export const PIU_VICINO_CORSIE = 1.8;
export const ZOOM_MASSIMO_CORSIE = 20.6;

/**
 * Lo zoom della vista «Corsie»: più vicino di [PIU_VICINO_CORSIE], fino a
 * [ZOOM_MASSIMO_CORSIE]. Il tetto vale per lo zoom che si fa da sé, non per
 * quello scelto coi tasti ([scelto], già dentro [voluto]): in auto lo zoom di
 * partenza era già sul tetto, e «+» e «−» non cambiavano niente; premendo
 * «−» ancora e ancora si finiva lontani e in alto.
 */
export function zoomCorsie(voluto, scelto = 0) {
  return Math.min(ZOOM_MASSIMO_CORSIE, voluto - scelto + PIU_VICINO_CORSIE) + scelto;
}

/**
 * Sull'auto la vista «Corsie» mostra sempre lo stesso pezzo di mondo, quanto
 * è larga la pagina in punti non conta.
 *
 * Dal campo, in auto, per la terza volta: «ancora zoom non sistemato», con le
 * foto: una corsia larga un decimo dello schermo, la freccia enorme; e la
 * foto di come deve essere, presa allargando a mano coi tasti («così si deve
 * vedere, poi a mano a mano che si avvicina allo svincolo zoom in più»).
 * Lo zoom è in punti della pagina, e la pagina dell'auto non è quella delle
 * prove: disegnata con la densità del telefono su uno schermo grande è larga
 * sei, settecento punti, e allo stesso zoom ci sta la metà della strada.
 * Togliere qualche decimo di livello ([PIU_VICINO_CORSIE]) non poteva
 * bastare, e su un'altra auto, con un'altra pagina, sarebbe stato diverso.
 *
 * Qui si parte dai metri: da un bordo all'altro della pagina, all'altezza
 * dell'auto, [METRI_IN_LARGO_IN_AUTO] quando l'app chiede lo zoom di partenza
 * dell'auto ([ZOOM_DI_PARTENZA_IN_AUTO]: 17,9 di `zoom3d` più 0,2 di
 * `piuVicina3dInAuto`). Quello che l'app aggiunge o toglie resta sopra: in
 * marcia in città con la svolta lontana un quarto di livello più larghi
 * (circa 190 m, la foto), in autostrada di più, arrivando a una svolta più
 * vicini (`zoomInGuida`), e i tasti «+» e «−» sopra tutto. In un pannello
 * strettissimo si conta come fosse largo [LARGO_MINIMO_IN_AUTO] punti: le
 * corsie non devono diventare un filo.
 *
 * [voluto] è lo zoom dell'app (coi tasti dentro), [largo] la pagina in
 * punti, [lat] la latitudine in gradi (un punto di Mercatore vale meno
 * metri salendo a nord).
 */
export const METRI_IN_LARGO_IN_AUTO = 160;
export const ZOOM_DI_PARTENZA_IN_AUTO = 18.1;
export const LARGO_MINIMO_IN_AUTO = 500;

/** I metri di un punto della pagina a zoom zero, all'equatore (tessere da 512). */
const METRI_PER_PUNTO_A_ZERO = 40075016.686 / 512;

export function zoomCorsieInAuto(voluto, largo, lat = 42) {
  // Senza le misure della pagina resta la regola di sempre.
  if (!Number.isFinite(largo) || largo <= 0) return zoomCorsie(voluto);
  const l = Math.max(LARGO_MINIMO_IN_AUTO, largo);
  const coseno = Math.cos(((Number.isFinite(lat) ? lat : 42) * Math.PI) / 180);
  const diPartenza = Math.log2((METRI_PER_PUNTO_A_ZERO * coseno * l) / METRI_IN_LARGO_IN_AUTO);
  return diPartenza + (voluto - ZOOM_DI_PARTENZA_IN_AUTO);
}

/** Quanti metri si vedono da un bordo all'altro di una pagina larga [largo] punti, a [zoom] e [lat]. */
export function metriInLargo(zoom, largo, lat) {
  return (METRI_PER_PUNTO_A_ZERO * Math.cos((lat * Math.PI) / 180) * largo) / 2 ** zoom;
}

/**
 * L'asfalto delle vie con le corsie vicino a [x, y]: per ognuna il punto del
 * suo asse e quanto e' larga da li' (le corsie, lo scostamento e la banchina
 * piu' larga). Per tenere la fascia dentro l'asfalto (`dentroLAsfalto`).
 */
export function asfaltoDelleCorsie(indice, x, y) {
  const out = [];
  if (!indice) return out;
  for (const [i, k] of indice.vicini(x, y)) {
    const v = indice.strade[i];
    const t = sulTratto(v, k, x, y);
    if (t.d > 20) continue;
    // (Col raccordo: lì l'asfalto disegnato sta di lato rispetto alla linea della via.)
    const racc = v.raccordo && v.sxy ? Math.abs(spostamentoRaccordo(v.raccordo, t.s, v.sxy.at(-1))) : 0;
    const meta = ((v.avanti + v.indietro) * v.lw) / 2 + Math.abs(v.posa || 0) + racc + Math.max(...(v.margini ?? [0.35, 0.35]));
    out.push({ qx: t.qx, qy: t.qy, meta });
  }
  return out;
}
