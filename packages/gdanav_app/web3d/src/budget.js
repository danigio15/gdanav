// Quante tessere costruire, con che dettaglio, e quali buttare.
//
// Il telefono regge un numero di triangoli: vicino all'auto tutto (alberi,
// lampioni), più in là solo strade ed edifici, oltre la nebbia niente.
// Le tessere costruite restano finché stanno entro [TENUTA_M]: senza rete
// la scena resta quella di prima, non sparisce.

import { chiave, mercPerMetro, mercX, mercY } from './geo.js';

export const BUDGET = {
  /** Triangoli al più, in tutto. */
  triangoli: 900000,
  /** Entro questa distanza dall'auto (dal bordo della tessera) il dettaglio è pieno. */
  pienoM: 900,
  /** Lungo il percorso, il dettaglio pieno arriva fin qui: una tessera fatta
   * ridotta e poi, avvicinandosi, rifatta piena era il doppio del lavoro. */
  pienoPercorsoM: 1500,
  /** Oltre questa non si costruisce. */
  lontanoM: 3200,
  /** Le tessere costruite si tengono fino a qui (poi si buttano). */
  tenutaM: 6000,
  /** Tessere costruite al più, tenute comprese. */
  tessere: 16,
};

/** La distanza da [x, y] al quadrato centrato in [cx, cy] di lato [lato]. */
export function distanzaTessera(x, y, cx, cy, lato) {
  const dx = Math.max(0, Math.abs(x - cx) - lato / 2);
  const dy = Math.max(0, Math.abs(y - cy) - lato / 2);
  return Math.hypot(dx, dy);
}

/**
 * Quanto conta la distanza di una tessera, andando verso [verso] (un versore,
 * o null): quelle dietro l'auto valgono più lontane di metà di quanto stanno
 * dietro (quella dove si è, a zero, resta la prima).
 */
function lontananza(t, d, x, y, verso) {
  // Quelle che il percorso attraversa vengono prima: sono la strada che si
  // vedrà, le altre sono di lato.
  if (t.sulPercorso) d *= 0.5;
  if (!verso || d === 0) return d;
  const avanti = (t.cx - x) * verso[0] + (t.cy - y) * verso[1];
  return avanti < 0 ? d - avanti * 0.5 : d;
}

/**
 * Di quanto (m) una tessera da fare deve essere più vicina di una tenuta per
 * prenderne il posto: alla pari si resta come si è (niente butta e rifai).
 */
export const CAMBIO_POSTO_M = 300;

/**
 * Il piano: per ogni tessera disponibile (`{chiave, cx, cy, lato}` in metri
 * della scena) che dettaglio serve ([dettaglio] «pieno», «ridotto» o null),
 * e quali delle [costruite] (`{chiave, cx, cy, lato, dettaglio, triangoli}`)
 * buttare. Le richieste vanno in ordine: prima le più vicine, e a pari
 * distanza quelle davanti (andando verso [verso], un versore, se si sa).
 *
 * «Ogni tanto si perde completamente la grafica della strada», in autostrada
 * dopo un po' di strada: le tessere costruite si tengono fino a sei
 * chilometri ([BUDGET.tenutaM]), e in autostrada, andando dritti, le sedici
 * del budget si riempivano presto di tessere passate. Il posto per una nuova
 * c'era solo buttandone una oltre i sei chilometri: con sedici tenute giuste
 * non se ne chiedeva nessuna, nemmeno quella sotto l'auto, che restava senza
 * strade (la mappa piatta sotto, e più avanti le strade di una tessera fatta
 * prima). Adesso una tessera da fare più vicina di una tenuta ne prende il
 * posto: si butta la tenuta più lontana.
 */
export function pianoTessere(disponibili, costruite, x, y, budget = BUDGET, verso = null) {
  const voluto = new Map();
  for (const t of disponibili) {
    const d = distanzaTessera(x, y, t.cx, t.cy, t.lato);
    if (d > budget.lontanoM) continue;
    const pieno = d <= budget.pienoM || (t.sulPercorso && d <= (budget.pienoPercorsoM ?? budget.pienoM));
    voluto.set(t.chiave, { ...t, d, peso: lontananza(t, d, x, y, verso), dettaglio: pieno ? 'pieno' : 'ridotto' });
  }
  const richieste = [...voluto.values()]
    .filter((t) => {
      const c = costruite.get(t.chiave);
      // Una tessera piena va bene anche se ne basterebbe una ridotta.
      // E una da rifare (la vista «Corsie» accesa o spenta) si rifà.
      return !c || c.rifare || (c.dettaglio === 'ridotto' && t.dettaglio === 'pieno');
    })
    .sort((a, b) => a.peso - b.peso);
  // Le costruite: lontane, o oltre il numero e i triangoli, si buttano
  // (prima le più lontane).
  const tenute = [...costruite.values()]
    .map((c) => ({ ...c, d: distanzaTessera(x, y, c.cx, c.cy, c.lato) }))
    .sort((a, b) => a.d - b.d);
  const butta = [];
  const restano = [];
  let tri = 0;
  let n = 0;
  for (const c of tenute) {
    const serve = voluto.has(c.chiave);
    if (c.d > budget.tenutaM || n >= budget.tessere || (tri + c.triangoli > budget.triangoli && !serve)) {
      butta.push(c.chiave);
      continue;
    }
    tri += c.triangoli;
    n++;
    restano.push(c);
  }
  // Senza posto, una richiesta nuova prende quello della tenuta più lontana,
  // se è abbastanza più vicina; le altre aspettano.
  let liberi = budget.tessere - n;
  const ammesse = [];
  for (const r of richieste) {
    if (costruite.has(r.chiave)) {
      ammesse.push(r);
      continue;
    }
    if (liberi > 0) {
      liberi--;
      ammesse.push(r);
      continue;
    }
    const ultima = restano.at(-1);
    if (!ultima || ultima.d <= r.d + CAMBIO_POSTO_M) continue;
    restano.pop();
    butta.push(ultima.chiave);
    tri -= ultima.triangoli;
    ammesse.push(r);
  }
  const via = new Set(butta);
  return { richieste: ammesse.filter((r) => !via.has(r.chiave)), butta, triangoli: tri };
}

/**
 * Quali tessere disegnare: le costruite entro la nebbia, finché i triangoli
 * stanno nel budget (prima le vicine). Le altre restano pronte, spente.
 *
 * «I palazzi e gli alberi vanno e vengono, diventano grigi e poi compaiono:
 * fa un effetto glitch continuo.» Nei quartieri fitti (il centro di Napoli)
 * poche tessere piene riempiono il budget, e andando avanti l'ordine delle
 * distanze cambiava di continuo: una tessera si spegneva (sotto, il suolo
 * grigio), quella accanto si accendeva, e poi al contrario. Adesso:
 *
 *  - quelle già accese ([prima]) restano accese finché i triangoli non
 *    passano il budget di un quarto: si spengono solo quando serve davvero;
 *  - quelle a meno di [VICINE_SEMPRE_M] dall'auto si disegnano sempre.
 */
export const VICINE_SEMPRE_M = 400;

export function daDisegnare(costruite, x, y, budget = BUDGET, prima = new Set()) {
  const ordinate = [...costruite.values()]
    .map((c) => ({ chiave: c.chiave, triangoli: c.triangoli, d: distanzaTessera(x, y, c.cx, c.cy, c.lato) }))
    .filter((c) => c.d <= budget.lontanoM + 400)
    .sort((a, b) => a.d - b.d);
  const si = new Set();
  let tri = 0;
  // Le vicine sempre; poi quelle già accese, con un quarto di margine;
  // poi le nuove, nel budget.
  for (const c of ordinate) {
    if (c.d > VICINE_SEMPRE_M) continue;
    tri += c.triangoli;
    si.add(c.chiave);
  }
  for (const c of ordinate) {
    if (si.has(c.chiave) || !prima.has(c.chiave)) continue;
    if (tri + c.triangoli > budget.triangoli * 1.25) continue;
    tri += c.triangoli;
    si.add(c.chiave);
  }
  for (const c of ordinate) {
    if (si.has(c.chiave)) continue;
    if (tri + c.triangoli > budget.triangoli && si.size) continue;
    tri += c.triangoli;
    si.add(c.chiave);
  }
  return { si, triangoli: tri };
}

/**
 * Le tessere [z] che il percorso attraversa da [da] a [da] + [fino] metri,
 * nell'ordine in cui ci si arriva: [lonlat] i punti (`[lon, lat, …]`), [s]
 * i metri di ognuno dalla partenza. Anche quella accanto, se il percorso le
 * passa a meno di [margineM]: la strada si costruisce con le vicine.
 *
 * «Quando il percorso è lontano si carica mano mano.» MapLibre scarica solo
 * le tessere che inquadra, e in prospettiva sono due o tre: la successiva si
 * chiedeva quando entrava nell'inquadratura, e la si vedeva comparire. Queste
 * si scaricano prima (vedi `precarica` in principale.js).
 */
export function tessereAvanti(lonlat, s, da, fino, { passoM = 150, margineM = 250, z = 14 } = {}) {
  const out = [];
  const visto = new Set();
  const n = 2 ** z;
  const metti = (x, y) => {
    const k = chiave(z, x, y);
    if (visto.has(k)) return;
    visto.add(k);
    out.push(k);
  };
  const np = Math.min(lonlat.length >> 1, s.length);
  if (np === 0) return out;
  const fine = Math.min(da + fino, s[np - 1]);
  let i = 1;
  for (let v = Math.max(0, da); ; v = Math.min(fine, v + passoM)) {
    while (i < np - 1 && s[i] < v) i++;
    const s0 = s[Math.max(0, i - 1)];
    const s1 = s[i] ?? s0;
    const t = np === 1 || s1 <= s0 ? 0 : Math.max(0, Math.min(1, (v - s0) / (s1 - s0)));
    const a = Math.max(0, i - 1);
    const b = Math.min(np - 1, i);
    const lon = lonlat[2 * a] + (lonlat[2 * b] - lonlat[2 * a]) * t;
    const lat = lonlat[2 * a + 1] + (lonlat[2 * b + 1] - lonlat[2 * a + 1]) * t;
    const fx = mercX(lon) * n;
    const fy = mercY(lat) * n;
    const x = Math.floor(fx);
    const y = Math.floor(fy);
    metti(x, y);
    const m = margineM * mercPerMetro(lat) * n;
    const ox = fx - x < m ? -1 : x + 1 - fx < m ? 1 : 0;
    const oy = fy - y < m ? -1 : y + 1 - fy < m ? 1 : 0;
    if (ox) metti(x + ox, y);
    if (oy) metti(x, y + oy);
    if (ox && oy) metti(x + ox, y + oy);
    if (v >= fine) break;
  }
  return out;
}

/**
 * Le tessere davanti a chi guida senza percorso: quella sotto l'auto e quelle
 * a uno e due chilometri nel verso di marcia ([cos], [sin] in metri della
 * scena: est e nord). [lonLat] porta un punto della scena in gradi.
 *
 * «Improvvisamente non si vede più la strada.» Senza un percorso le tessere
 * le scaricava solo MapLibre, quando le inquadrava: una andata male (la rete
 * che manca per un momento) non si richiedeva più finché non usciva e
 * rientrava nell'inquadratura, e sotto l'auto restava il suolo vuoto.
 */
export function tessereDavanti(lonLat, x, y, cos, sin, { passi = [0, 1000, 2000], z = 14 } = {}) {
  const out = [];
  const n = 2 ** z;
  for (const d of passi) {
    const [lon, lat] = lonLat(x + cos * d, y + sin * d);
    if (!Number.isFinite(lon) || !Number.isFinite(lat)) continue;
    const k = chiave(z, Math.floor(mercX(lon) * n), Math.floor(mercY(lat) * n));
    if (!out.includes(k)) out.push(k);
  }
  return out;
}

/** Dopo quanto si riprova una tessera andata male: subito quella che serve adesso, con calma le lontane. */
export const RIPROVA_SOTTO_MS = 4000;
export const RIPROVA_VICINE_MS = 12000;
export const RIPROVA_LONTANE_MS = 30000;

/**
 * Quali tessere cominciare a scaricare adesso, nell'ordine: prima le [vicine]
 * (quelle che la scena costruisce, dalla più vicina all'auto), poi la
 * [scorta] (quelle più avanti sul percorso, da tenere per quando la rete
 * manca). Non più di [insieme] alla volta, contando quelle già in corso; una
 * andata male aspetta, poco se è una delle prime due (sotto l'auto o subito
 * dopo: senza di lei la strada non si vede), di più le altre.
 */
export function daScaricare(vicine, scorta, { ha, inCorso, fallite, ora, insieme = 3 }) {
  const out = [];
  let liberi = insieme - inCorso.size;
  const prova = (k, attesa) => {
    if (liberi <= 0 || ha(k) || inCorso.has(k) || out.includes(k)) return;
    const quando = fallite.get(k);
    if (quando !== undefined && ora - quando < attesa) return;
    out.push(k);
    liberi--;
  };
  vicine.forEach((k, i) => prova(k, i < 2 ? RIPROVA_SOTTO_MS : RIPROVA_VICINE_MS));
  for (const k of scorta) prova(k, RIPROVA_LONTANE_MS);
  return out;
}

/**
 * I tratti del percorso, in metri dalla partenza, dove la scena 3D non c'è:
 * fra [da] e [a], a passi di [passo], dove [dentro] (il punto è in una
 * tessera che si disegna) dice di no. Un buco più corto di [minimo] non
 * conta (il bordo fra due tessere). I confini stanno su una griglia fissa,
 * così andando avanti i tratti non cambiano a ogni metro.
 */
export function buchiDelPercorso(puntoA, dentro, da, a, { passo = 40, minimo = 200 } = {}) {
  const out = [];
  let inizio = null;
  const chiudi = (fine) => {
    if (inizio !== null && fine - inizio >= minimo) out.push([inizio, fine]);
    inizio = null;
  };
  const primo = Math.floor(da / passo) * passo;
  for (let v = Math.max(0, primo); v <= a; v += passo) {
    const [x, y] = puntoA(v);
    if (dentro(x, y)) chiudi(v);
    else inizio ??= v;
  }
  chiudi(Math.min(a, Math.ceil(a / passo) * passo));
  return out;
}
