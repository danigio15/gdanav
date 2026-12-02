import assert from 'node:assert/strict';
import test from 'node:test';
import { costruisciTessera } from '../src/tessera.js';
import { preparaCorsie } from '../src/corsie.js';
import { latDaMerc, lonDaMerc, sistemaTessera } from '../src/geo.js';
import { area } from '../src/ritaglio.js';
import { nuovoAsfalto, sgomberaEdificio } from '../src/sgombero.js';
import { strato } from './finte.js';

// Una tessera qualunque (nessun posto vero): i conti sono in metri dal suo mezzo.
const X = 8400;
const Y = 5900;
const sys = sistemaTessera(14, X, Y);
/** Dai metri della tessera ai pixel della tessera vettoriale (y in giù). */
const px = ([mx, my]) => [2048 + (mx / sys.lato) * 4096, 2048 - (my / sys.lato) * 4096];
/** E alla longitudine e latitudine (per le vie con le corsie). */
const ll = ([mx, my]) => [lonDaMerc(sys.mx + mx * sys.s), latDaMerc(sys.my - my * sys.s)];

/* La curva di «via delle Ortiche» (inventata): un arco di raggio 60 m attorno
 * a (0, -60), da ovest a est, che passa per il mezzo della tessera. */
const R = 60;
const C = [0, -R];
const arco = (r, a0, a1, n) => Array.from({ length: n + 1 }, (_, k) => {
  const a = a0 + ((a1 - a0) * k) / n;
  return [C[0] + r * Math.cos(a), C[1] + r * Math.sin(a)];
});
const curva = arco(R, (150 * Math.PI) / 180, (30 * Math.PI) / 180, 24);

/** Un anello in pixel, girato come i contorni delle tessere (area positiva). */
function anelloPx(punti) {
  const p = punti.map(px);
  if (area(p) < 0) p.reverse();
  return [...p, p[0]];
}
/** Un palazzo dalla facciata dritta verso la curva: la corda fra due angoli a raggio [r], larga da [a0] ad [a1], profondo [prof]. */
function palazzoSullaCurva(r, a0, a1, prof) {
  const [p0, p1] = arco(r, a0, a1, 1);
  const [q1, q0] = [arco(r + prof, a1, a1, 1)[0], arco(r + prof, a0, a0, 1)[0]];
  return anelloPx([p0, p1, q1, q0]);
}
const gradi = (g) => (g * Math.PI) / 180;

/** I punti dei tetti (le facce in su) un poco dentro ogni triangolo. */
function puntiDeiTetti(t, passo = 0.5) {
  const g = t.tetti;
  const out = [];
  if (!g) return out;
  for (let i = 0; i < g.indici.length; i += 3) {
    const v = [0, 1, 2].map((j) => g.indici[i + j]);
    if (v.some((k) => g.normali[3 * k + 2] < 0.99)) continue;
    const P = v.map((k) => [g.posizioni[3 * k], g.posizioni[3 * k + 1]]);
    const lato = Math.max(...P.map((p, j) => Math.hypot(p[0] - P[(j + 1) % 3][0], p[1] - P[(j + 1) % 3][1])));
    const n = Math.max(1, Math.ceil(lato / passo));
    for (let a = 0; a <= n; a++) {
      for (let b = 0; a + b <= n; b++) {
        // (Dieci centimetri dentro i bordi: un muro sul bordo dell'asfalto non conta.)
        const u = (a + 0.02) / (n + 0.06);
        const w = (b + 0.02) / (n + 0.06);
        out.push([P[0][0] + (P[1][0] - P[0][0]) * u + (P[2][0] - P[0][0]) * w, P[0][1] + (P[1][1] - P[0][1]) * u + (P[2][1] - P[0][1]) * w]);
      }
    }
  }
  return out;
}

/** I triangoli d'asfalto disegnati (le strade e, nella vista «Corsie», le corsie). */
function asfaltoDisegnato(t) {
  const tri = [];
  const geometrie = [...Object.entries(t.strade).filter(([k]) => k !== 'galleria' && !k.startsWith('rail')).map(([, g]) => g), t.corsie?.asfalto].filter(Boolean);
  for (const g of geometrie) {
    for (let i = 0; i < g.indici.length; i += 3) {
      tri.push([0, 1, 2].map((j) => [g.posizioni[3 * g.indici[i + j]], g.posizioni[3 * g.indici[i + j] + 1]]));
    }
  }
  return tri;
}

/** Ben dentro un triangolo (più di [m] metri da ogni lato). */
function dentroIlTriangolo([x, y], [a, b, c], m = 0.08) {
  const s = Math.sign((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]));
  if (!s) return false;
  for (const [p, q] of [
    [a, b],
    [b, c],
    [c, a],
  ]) {
    const l = Math.hypot(q[0] - p[0], q[1] - p[1]) || 1e-9;
    if ((s * ((q[0] - p[0]) * (y - p[1]) - (q[1] - p[1]) * (x - p[0]))) / l < m) return false;
  }
  return true;
}

/** Quanti punti dei tetti stanno sull'asfalto disegnato. */
function tettiSullAsfalto(t) {
  const asf = asfaltoDisegnato(t);
  return puntiDeiTetti(t).filter((p) => asf.some((tr) => dentroIlTriangolo(p, tr))).length;
}

const viaDelleOrtiche = (classe = 'secondary') => ({ p: { class: classe }, g: [curva.map(px)] });

const palazzi = {
  // La facciata dritta che taglia la curva: entra di 2 m nella carreggiata (il mezzo resta fuori).
  facciata: palazzoSullaCurva(R + 3, gradi(100), gradi(70), 18),
  // Un isolato disegnato male, oltre il mezzo della strada (le corsie di destra e un poco di più).
  oltre: palazzoSullaCurva(R + 1, gradi(130), gradi(108), 16),
  // Di traverso sulla strada, da una parte all'altra: lì c'è la strada, non un palazzo.
  traverso: anelloPx([
    [C[0] + (R - 12) * Math.cos(gradi(52)), C[1] + (R - 12) * Math.sin(gradi(52))],
    [C[0] + (R + 12) * Math.cos(gradi(52)), C[1] + (R + 12) * Math.sin(gradi(52))],
    [C[0] + (R + 12) * Math.cos(gradi(44)), C[1] + (R + 12) * Math.sin(gradi(44))],
    [C[0] + (R - 12) * Math.cos(gradi(44)), C[1] + (R - 12) * Math.sin(gradi(44))],
  ]),
  // Dall'altra parte, lontano dall'asfalto: resta com'è.
  lontano: palazzoSullaCurva(R - 25, gradi(100), gradi(80), 10),
};
const edifici = () =>
  strato(
    Object.values(palazzi).map((g) => ({ tipo: 3, p: { render_height: 15 }, g: [g] })),
  );

test('i palazzi sulla curva: nessun tetto sull\'asfalto della mappa, la facciata ritagliata, il palazzo di traverso tolto', () => {
  const livelli = { '0,0': { transportation: strato([viaDelleOrtiche()]), building: edifici() } };
  const t = costruisciTessera({ z: 14, x: X, y: Y, livelli });
  assert.equal(tettiSullAsfalto(t), 0);
  // La facciata, l'isolato oltre il mezzo (ritagliato) e quello lontano restano; quello di traverso no.
  assert.equal(t.conti.edificiFatti, 3);
});

test('vista «Corsie»: i palazzi stanno fuori dall\'asfalto delle corsie, anche in curva', () => {
  const livelli = { '0,0': { transportation: strato([viaDelleOrtiche()]), building: edifici() } };
  const dati = { v: 1, strade: [{ id: 1, hw: 'secondary', lanes: '4', g: curva.flatMap(ll) }] };
  const t = costruisciTessera({ z: 14, x: X, y: Y, livelli, datiCorsie: preparaCorsie(dati), vistaCorsie: true });
  assert.ok(t.corsie?.asfalto, 'l\'asfalto delle corsie');
  assert.equal(tettiSullAsfalto(t), 0);
  assert.equal(t.conti.edificiFatti, 3);
});

test('un palazzo sulla curva di una tessera accanto: il suo pezzo qui non entra nell\'asfalto', () => {
  // La strada sta nella tessera a nord, 1,3 m oltre il bordo, larga 7 m; il
  // palazzo è qui, contro il bordo. La tessera a nord la disegna larga com'è
  // (i palazzi che vede lei possono non essere questi: quelli veri arrivano
  // solo per la tessera di mezzo).
  const k = sys.lato / 4096;
  const nord = { transportation: strato([{ p: { class: 'tertiary' }, g: [[[0, 4096 - Math.round(1.3 / k)], [4096, 4096 - Math.round(1.3 / k)]]] }]) };
  const qui = { building: strato([{ tipo: 3, p: { render_height: 12 }, g: [anelloPx([[-20, sys.lato / 2 + 1], [20, sys.lato / 2 + 1], [20, sys.lato / 2 - 25], [-20, sys.lato / 2 - 25]])] }]) };
  const t = costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': qui, '0,-1': nord } });
  assert.equal(t.conti.edificiFatti, 1);
  // I muri qui non arrivano sull'asfalto della strada di là (il suo bordo a sud è a 1,3 - 3,5 = -2,2 m oltre il bordo).
  const g = Object.values(t.facciate)[0];
  let piuANord = -Infinity;
  for (let i = 0; i < g.posizioni.length; i += 3) piuANord = Math.max(piuANord, g.posizioni[i + 1]);
  assert.ok(piuANord < sys.lato / 2 - 2.2 + 0.05, `il muro arriva a ${(piuANord - sys.lato / 2).toFixed(2)} m dal bordo`);
});

test('sgomberaEdificio: la facciata che taglia la curva si ritira al bordo, chi non tocca resta uguale', () => {
  // L'asfalto della curva, 4 m a sinistra e a destra della linea.
  const asfalto = nuovoAsfalto();
  const L = [];
  const Rr = [];
  curva.forEach((p, k) => {
    const a = curva[Math.max(0, k - 1)];
    const b = curva[Math.min(curva.length - 1, k + 1)];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const n = [-(b[1] - a[1]) / l, (b[0] - a[0]) / l];
    L.push([p[0] + n[0] * 4, p[1] + n[1] * 4]);
    Rr.push([p[0] - n[0] * 4, p[1] - n[1] * 4]);
  });
  asfalto.nastro(L, Rr);
  const metri = (anello) => anello.slice(0, -1).map(([x, y]) => [((x - 2048) / 4096) * sys.lato, (-(y - 2048) / 4096) * sys.lato]);
  const conMuri = (pts) => [{ pts, muro: pts.map(() => true) }];
  const lontano = conMuri(metri(palazzi.lontano));
  assert.equal(sgomberaEdificio(lontano, asfalto), lontano);
  const facciata = conMuri(metri(palazzi.facciata));
  const prima = Math.abs(area(facciata[0].pts));
  const dopo = sgomberaEdificio(facciata, asfalto);
  assert.ok(dopo && dopo !== facciata);
  const resta = Math.abs(area(dopo[0].pts));
  assert.ok(resta < prima && resta > prima * 0.8, `${resta} su ${prima}`);
  // Ogni punto del muro almeno a 4 m (più l'aria) dalla linea della strada, dalla parte fuori.
  for (const [x, y] of dopo[0].pts) assert.ok(Math.hypot(x - C[0], y - C[1]) >= R + 4 + 0.2, `${x}, ${y}`);
  assert.equal(dopo[0].muro.length, dopo[0].pts.length);
  // Di traverso: non si fa.
  assert.equal(sgomberaEdificio(conMuri(metri(palazzi.traverso)), asfalto), null);
});

test('una via che attraversa un capannone lo toglie; una di servizio no, e un vicolo cieco che ci finisce dentro nemmeno', () => {
  // Il capannone di «vicolo dei Tigli» (inventato): 40 × 30 m a nord-est del mezzo.
  const capannone = { tipo: 3, p: { render_height: 9 }, g: [anelloPx([[100, 100], [140, 100], [140, 130], [100, 130]])] };
  const conti = (strada) => costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': { transportation: strato([strada]), building: strato([capannone]) } } }).conti;
  // Da sud a nord, attraverso il capannone.
  const attraverso = [px([120, 40]), px([120, 200])];
  const via = conti({ p: { class: 'minor' }, g: [attraverso] });
  assert.equal(via.edificiFatti, 0);
  assert.equal(via.edificiSullaStrada, 1);
  assert.equal(conti({ p: { class: 'service' }, g: [attraverso] }).edificiFatti, 1);
  // Un vicolo cieco che arriva al muro e ci entra di tre metri (le mappe lo disegnano così): il capannone resta.
  assert.equal(conti({ p: { class: 'minor' }, g: [[px([120, 40]), px([120, 103])]] }).edificiFatti, 1);
});
