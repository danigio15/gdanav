import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import { CELLA_M, PASSO_M, VICINO_M, ZOOM_VICINO, celleVicine, copiaVicine, daRifare, perCelle, raggioVicino } from '../src/vicino.js';

/** Una striscia di vernice: un rettangolo (due triangoli) fra [x0, y0] e [x1, y1]. */
function strisce(rettangoli, Tipo = Uint32Array) {
  const posizioni = [];
  const indici = [];
  for (const [x0, y0, x1, y1] of rettangoli) {
    const b = posizioni.length / 3;
    posizioni.push(x0, y0, 0, x1, y0, 0, x1, y1, 0, x0, y1, 0);
    indici.push(b, b + 1, b + 2, b, b + 2, b + 3);
  }
  return { posizioni: new Float32Array(posizioni), indici: new Tipo(indici) };
}

/** I triangoli (come terne di vertici ordinate) di un pezzo di indici. */
const triangoli = (indici, da = 0, quanti = indici.length) => {
  const t = [];
  for (let i = da; i < da + quanti; i += 3) t.push([indici[i], indici[i + 1], indici[i + 2]].join('-'));
  return t.sort();
};

test('i triangoli si ordinano per celle, e nessuno si perde', () => {
  // Tre strisce: due nella stessa cella da cento metri, una a un chilometro.
  const g = strisce([
    [10, 10, 12, 30],
    [1010, 10, 1012, 30],
    [40, 50, 42, 70],
  ]);
  const o = perCelle(g.posizioni, g.indici, 100);
  assert.equal(o.indici.length, g.indici.length);
  assert.ok(o.indici instanceof Uint32Array);
  assert.deepEqual(triangoli(o.indici), triangoli(g.indici));
  assert.equal(o.celle.length, 2);
  // I pezzi delle celle sono in fila e coprono tutto.
  assert.deepEqual(o.celle.map((c) => [c.inizio, c.quanti]), [[0, 12], [12, 6]]);
  // Nella prima cella le due strisce vicine, nella seconda quella lontana.
  assert.deepEqual(triangoli(o.indici, 0, 12), triangoli(new Uint32Array([0, 1, 2, 0, 2, 3, 8, 9, 10, 8, 10, 11])));
  assert.deepEqual(triangoli(o.indici, 12, 6), triangoli(new Uint32Array([4, 5, 6, 4, 6, 7])));
  // Il cerchio di una cella contiene tutti i suoi vertici.
  for (const c of o.celle) {
    for (let i = c.inizio; i < c.inizio + c.quanti; i++) {
      const v = o.indici[i] * 3;
      assert.ok(Math.hypot(g.posizioni[v] - c.cx, g.posizioni[v + 1] - c.cy) <= c.r + 1e-3);
    }
  }
});

test('gli indici restano del loro tipo, e le coordinate negative hanno le loro celle', () => {
  const g = strisce([[-30, -30, -28, -10], [20, 20, 22, 40]], Uint16Array);
  const o = perCelle(g.posizioni, g.indici, 100);
  assert.ok(o.indici instanceof Uint16Array);
  assert.equal(o.celle.length, 2);
  // Una geometria vuota: niente celle.
  const vuota = perCelle(new Float32Array(0), new Uint32Array(0), 100);
  assert.deepEqual([vuota.indici.length, vuota.celle.length], [0, 0]);
});

test('una riga lunga sta in una cella sola, ma si disegna da dovunque le si passi vicino', () => {
  // Una riga continua di ottocento metri, un rettangolo solo.
  const g = strisce([[0, 0, 800, 0.15]]);
  const o = perCelle(g.posizioni, g.indici, 100);
  // I due triangoli hanno il centro in celle diverse, e ognuna arriva fin dove arriva il suo triangolo.
  assert.ok(o.celle.every((c) => c.r > 390));
  // A cinquanta metri dal capo della riga, col raggio di cento: c'è.
  assert.equal(celleVicine(o.celle, [[850, 0]], 100).length, o.celle.length);
  // A due chilometri no.
  assert.deepEqual(celleVicine(o.celle, [[2800, 0]], 600), []);
});

test('le celle vicine: entro il raggio da almeno uno dei punti', () => {
  const g = strisce([
    [0, 0, 2, 20], // sotto l'auto
    [500, 0, 502, 20], // a cinquecento metri
    [1500, 0, 1502, 20], // a un chilometro e mezzo
    [3000, 0, 3002, 20], // dove guarda la mappa
  ]);
  const o = perCelle(g.posizioni, g.indici, CELLA_M);
  const auto = [[0, 0]];
  assert.deepEqual(celleVicine(o.celle, auto, VICINO_M), [0, 1]);
  // L'auto e il punto guardato: le une e le altre, ognuna una volta sola.
  assert.deepEqual(celleVicine(o.celle, [[0, 0], [3000, 0]], VICINO_M), [0, 1, 3]);
  assert.deepEqual(celleVicine(o.celle, [[0, 0], [10, 0]], VICINO_M), [0, 1]);
  // Senza punti niente.
  assert.deepEqual(celleVicine(o.celle, [], VICINO_M), []);
  // Il bordo: a seicento metri dal bordo della cella c'è ancora, un metro più in là no.
  const c = o.celle[2];
  assert.deepEqual(celleVicine([c], [[c.cx - c.r - 600, c.cy]], 600), [0]);
  assert.deepEqual(celleVicine([c], [[c.cx - c.r - 601, c.cy]], 600), []);
});

test('nell’indice finiscono solo i triangoli delle celle vicine, in fila', () => {
  const g = strisce([
    [0, 0, 2, 20],
    [1500, 0, 1502, 20],
    [500, 0, 502, 20],
  ]);
  const o = perCelle(g.posizioni, g.indici, CELLA_M);
  const dove = new Uint32Array(o.indici.length).fill(999);
  const n = copiaVicine(o, celleVicine(o.celle, [[0, 0]], VICINO_M), dove);
  assert.equal(n, 12);
  assert.deepEqual(triangoli(dove, 0, n), triangoli(new Uint32Array([0, 1, 2, 0, 2, 3, 8, 9, 10, 8, 10, 11])));
  // Il resto dell'indice non si tocca (non si disegna).
  assert.deepEqual([...dove.subarray(12)], [999, 999, 999, 999, 999, 999]);
  // Nessuna cella vicina: niente.
  assert.equal(copiaVicine(o, [], dove), 0);
  // Tutte: tutti i triangoli.
  const tutti = new Uint32Array(o.indici.length);
  assert.equal(copiaVicine(o, o.celle.map((_, i) => i), tutti), o.indici.length);
  assert.deepEqual(triangoli(tutti), triangoli(g.indici));
});

test('guidando lungo una strada, entro il raggio non manca mai niente', () => {
  // Quattro chilometri di tratteggio: una striscia di tre metri ogni dodici.
  const g = strisce(Array.from({ length: 333 }, (_, i) => [i * 12, 0, i * 12 + 3, 0.12]));
  const o = perCelle(g.posizioni, g.indici, CELLA_M);
  let ultimi = null;
  let vicine = [];
  let massimo = 0;
  for (let x = 0; x <= 4000; x += 7) {
    const punti = [[x, 1.5]];
    // Come la scena: il conto ogni PASSO_M, con un passo di margine.
    if (daRifare(ultimi, punti)) {
      ultimi = punti;
      vicine = celleVicine(o.celle, punti, VICINO_M + PASSO_M);
    }
    const dentro = new Set(vicine);
    // Ogni striscia entro il raggio dall'auto sta in una cella disegnata.
    for (let i = 0; i < 333; i++) {
      if (Math.abs(i * 12 + 1.5 - x) > VICINO_M) continue;
      const cella = o.celle.findIndex((c) => Math.abs(c.cx - (i * 12 + 1.5)) <= c.r && c.quanti > 0 && triangoli(o.indici, c.inizio, c.quanti).includes([i * 4, i * 4 + 1, i * 4 + 2].join('-')));
      assert.ok(dentro.has(cella), `a ${x} m manca la striscia ${i}`);
    }
    massimo = Math.max(massimo, vicine.reduce((s, i) => s + o.celle[i].quanti, 0) / 3);
  }
  // E non si disegna tutto: al più le strisce di un chilometro e mezzo su quattro.
  assert.ok(massimo < (1500 / 12) * 2, `fino a ${massimo} triangoli`);
  assert.ok(massimo >= (1200 / 12) * 2);
});

test('il conto si rifà quando un punto si sposta di un passo, o cambia il loro numero', () => {
  assert.equal(daRifare(null, [[0, 0]]), true);
  assert.equal(daRifare([[0, 0]], [[0, 0]]), false);
  assert.equal(daRifare([[0, 0]], [[PASSO_M - 1, 0]]), false);
  assert.equal(daRifare([[0, 0]], [[PASSO_M, 0]]), true);
  assert.equal(daRifare([[0, 0], [100, 0]], [[0, 0], [100, PASSO_M + 1]]), true);
  assert.equal(daRifare([[0, 0]], [[0, 0], [5, 5]]), true);
  assert.equal(daRifare([[0, 0], [5, 5]], [[0, 0]]), true);
  assert.equal(daRifare([[0, 0]], [[3, 4]], 5), true);
});

test('il raggio: seicento metri nella vista «Corsie», di più guardando da lontano', () => {
  assert.equal(VICINO_M, 600);
  // In marcia (lo zoom della vista «Corsie» in auto sta sopra [ZOOM_VICINO]).
  for (const z of [ZOOM_VICINO, 17.9, 18.5, 20.6]) assert.equal(raggioVicino(z), 600);
  // Un livello più lontano, il doppio della strada a schermo: il doppio del raggio.
  assert.equal(raggioVicino(ZOOM_VICINO - 1), 1200);
  assert.equal(raggioVicino(ZOOM_VICINO - 2), 2400);
  assert.ok(raggioVicino(16.6) > 1100 && raggioVicino(16.6) < 1150);
  // Senza zoom (non dovrebbe capitare): il raggio di sempre, non un numero rotto.
  assert.equal(raggioVicino(undefined), 600);
  assert.equal(raggioVicino(NaN), 600);
});

test('nella scena: solo righe e frecce, non l’asfalto né i marciapiedi', () => {
  const scena = fs.readFileSync(new URL('../src/scena.js', import.meta.url), 'utf8');
  assert.match(scena, /aggiungi\('corsie-vernice', new THREE\.Mesh\(vicina\(t\.corsie\.vernice\)\)/);
  assert.match(scena, /aggiungi\('corsie-segnali', new THREE\.Mesh\(vicina\(t\.corsie\.segnali\)\)/);
  assert.match(scena, /aggiungi\('corsie-asfalto', new THREE\.Mesh\(geometria\(t\.corsie\.asfalto, notte\)\)/);
  assert.match(scena, /aggiungi\('corsie-marciapiedi', new THREE\.Mesh\(geometria\(t\.corsie\.marciapiedi, notte\)\)/);
  assert.equal(scena.match(/vicina\(/g).length, 2);
  // E la pagina lo chiede a ogni fotogramma, con l'auto, il punto guardato e lo zoom.
  const pagina = fs.readFileSync(new URL('../src/principale.js', import.meta.url), 'utf8');
  assert.match(pagina, /scena\.segnaleticaVicina\(\[.*S\.auto\.x, S\.auto\.y.*daLonLat\(guardato\.lng, guardato\.lat\)\], m\.getZoom\(\)\)/);
});
