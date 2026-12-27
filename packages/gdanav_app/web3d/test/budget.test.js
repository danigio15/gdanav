import assert from 'node:assert/strict';
import test from 'node:test';
import { BUDGET, daDisegnare, distanzaTessera, pianoTessere, tessereAvanti } from '../src/budget.js';
import { chiave, mercX, mercY } from '../src/geo.js';

const T = (chiave, cx, cy) => ({ chiave, cx, cy, lato: 1700 });

test('la distanza da una tessera: zero dentro', () => {
  assert.equal(distanzaTessera(0, 0, 0, 0, 1700), 0);
  assert.equal(distanzaTessera(1850, 0, 0, 0, 1700), 1000);
});

test('vicino pieno, lontano ridotto, oltre niente; prima le vicine', () => {
  const d = [T('lontana', 6000, 0), T('media', 2700, 0), T('qui', 0, 0)];
  const p = pianoTessere(d, new Map(), 0, 0);
  assert.deepEqual(p.richieste.map((r) => [r.chiave, r.dettaglio]), [['qui', 'pieno'], ['media', 'ridotto']]);
});

test('una ridotta si rifà piena quando ci si avvicina', () => {
  const costruite = new Map([['qui', { ...T('qui', 0, 0), dettaglio: 'ridotto', triangoli: 1000 }]]);
  const p = pianoTessere([T('qui', 0, 0)], costruite, 0, 0);
  assert.equal(p.richieste[0].dettaglio, 'pieno');
  const ok = pianoTessere([T('qui', 0, 0)], new Map([['qui', { ...T('qui', 0, 0), dettaglio: 'pieno', triangoli: 1 }]]), 0, 0);
  assert.equal(ok.richieste.length, 0);
});

test('le lontane si buttano, e oltre il budget dei triangoli', () => {
  const costruite = new Map([
    ['qui', { ...T('qui', 0, 0), dettaglio: 'pieno', triangoli: 500000 }],
    ['via', { ...T('via', 20000, 0), dettaglio: 'pieno', triangoli: 10 }],
    ['troppo', { ...T('troppo', 5000, 0), dettaglio: 'ridotto', triangoli: 600000 }],
  ]);
  const p = pianoTessere([], costruite, 0, 0, { ...BUDGET, triangoli: 900000 });
  assert.deepEqual(p.butta.sort(), ['troppo', 'via']);
});

test('si disegnano le vicine finché stanno nel budget', () => {
  const costruite = new Map([
    ['a', { ...T('a', 0, 0), triangoli: 600000 }],
    ['b', { ...T('b', 1700, 0), triangoli: 400000 }],
  ]);
  const d = daDisegnare(costruite, 0, 0, { ...BUDGET, triangoli: 900000 });
  assert.deepEqual([...d.si], ['a']);
});

test('le tessere già accese non si spengono e riaccendono a ogni passo («effetto glitch»)', () => {
  // Un quartiere fitto: due tessere piene riempiono il budget.
  const lato = 1850;
  const costruite = new Map();
  for (let i = -1; i <= 1; i++) {
    for (let j = -1; j <= 1; j++) {
      const k = `${i},${j}`;
      costruite.set(k, { chiave: k, cx: i * lato, cy: j * lato, lato, dettaglio: 'pieno', triangoli: 400000 });
    }
  }
  let prima = new Set();
  let cambi = 0;
  // L'auto ferma al semaforo, col GPS che balla di qualche metro proprio dove
  // due tessere (a destra e in alto) sono lontane uguali: l'ordine cambia a
  // ogni lettura.
  for (let p = 0; p < 40; p++) {
    const x = 500 + (p % 2 ? 15 : -15);
    const y = 500 + (p % 2 ? -15 : 15);
    const { si } = daDisegnare(costruite, x, y, BUDGET, prima);
    for (const k of costruite.keys()) if (si.has(k) !== prima.has(k)) cambi++;
    // Quella dove sta l'auto c'è sempre.
    const sotto = [...costruite.values()].find((c) => distanzaTessera(x, y, c.cx, c.cy, c.lato) === 0);
    assert.ok(si.has(sotto.chiave));
    prima = si;
  }
  // Le prime accensioni, e poche altre: non un continuo accendi e spegni.
  assert.ok(cambi <= 4, `cambi: ${cambi}`);
});

test('in autostrada la tessera sotto l\'auto si fa anche con sedici tessere passate tenute («si perde la strada»)', () => {
  // Andando dritti verso est: sedici tessere costruite dietro, tutte entro
  // la tenuta di sei chilometri, e nessuna da buttare per la distanza.
  const lato = 1700;
  const costruite = new Map();
  for (let i = 0; i < 16; i++) {
    const k = `dietro-${i}`;
    const cx = -lato * (1 + (i % 3)) + 100;
    const cy = (Math.floor(i / 3) - 2) * lato;
    costruite.set(k, { chiave: k, cx, cy, lato, dettaglio: 'ridotto', triangoli: 20000 });
  }
  const p = pianoTessere([T('sotto', 0, 0), T('avanti', lato, 0)], costruite, 0, 0, BUDGET, [1, 0]);
  assert.equal(p.richieste[0]?.chiave, 'sotto');
  // Fa posto la tenuta più lontana (una o due, per le due richieste).
  assert.ok(p.butta.length >= 1 && p.butta.length <= 2, `butta: ${p.butta}`);
  const dist = (k) => distanzaTessera(0, 0, costruite.get(k).cx, costruite.get(k).cy, lato);
  const piuLontana = Math.max(...[...costruite.keys()].map(dist));
  assert.equal(dist(p.butta[0]), piuLontana);
  // Rifatto il piano con la nuova costruita, non si butta e rifà niente (niente altalena).
  const dopo = new Map(costruite);
  for (const k of p.butta) dopo.delete(k);
  dopo.set('sotto', { ...T('sotto', 0, 0), dettaglio: 'pieno', triangoli: 20000 });
  if (p.richieste[1]) dopo.set('avanti', { ...T('avanti', lato, 0), dettaglio: 'pieno', triangoli: 20000 });
  const ancora = pianoTessere([T('sotto', 0, 0), T('avanti', lato, 0)], dopo, 0, 0, BUDGET, [1, 0]);
  assert.deepEqual(ancora.richieste, []);
  assert.deepEqual(ancora.butta, []);
});

test('alla pari, prima la tessera davanti all\'auto che quella dietro', () => {
  const d = [T('dietro', -1800, 0), T('avanti', 1800, 0), T('qui', 0, 0)];
  const p = pianoTessere(d, new Map(), 0, 0, BUDGET, [1, 0]);
  assert.deepEqual(p.richieste.map((r) => r.chiave), ['qui', 'avanti', 'dietro']);
  // Senza verso, l'ordine delle distanze (pari: come arrivano).
  assert.equal(pianoTessere(d, new Map(), 0, 0).richieste[0].chiave, 'qui');
});

test('lungo il percorso il dettaglio pieno arriva più lontano, e quelle del percorso vengono prima', () => {
  // A 1200 m: di lato ridotta, sul percorso piena (non si rifà avvicinandosi).
  const d = [T('lato', 0, 2050), { ...T('strada', 2050, 0), sulPercorso: true }];
  const p = pianoTessere(d, new Map(), 0, 0, BUDGET, [1, 0]);
  assert.deepEqual(p.richieste.map((r) => [r.chiave, r.dettaglio]), [['strada', 'pieno'], ['lato', 'ridotto']]);
});

test('le tessere che il percorso attraversa davanti, in ordine, con quella accanto vicino al bordo', () => {
  // Verso est lungo un parallelo: dieci chilometri, un punto ogni chilometro.
  const lat = 45.4;
  const lonlat = [];
  const s = [];
  const gradoLon = 111320 * Math.cos((lat * Math.PI) / 180);
  for (let i = 0; i <= 10; i++) {
    lonlat.push(9.1 + (i * 1000) / gradoLon, lat);
    s.push(i * 1000);
  }
  const n = 2 ** 14;
  const di = (lon) => chiave(14, Math.floor(mercX(lon) * n), Math.floor(mercY(lat) * n));
  const k = tessereAvanti(lonlat, s, 2000, 3000, { margineM: 0 });
  // Da due a cinque chilometri: le tessere di quei punti, senza ripetizioni, nell'ordine.
  const attese = [...new Set([2000, 2500, 3000, 3500, 4000, 4500, 5000].map((m) => di(9.1 + m / gradoLon)))];
  assert.deepEqual(k, attese);
  // Col margine, anche la tessera a nord o a sud se il parallelo le passa vicino.
  const y = mercY(lat) * n;
  const conMargine = tessereAvanti(lonlat, s, 2000, 3000, { margineM: 2000 });
  assert.ok(conMargine.length > k.length);
  assert.ok(conMargine.every((c) => Math.abs(Number(c.split('/')[2]) - Math.floor(y)) <= 1));
  // Oltre la fine del percorso non si va.
  assert.ok(tessereAvanti(lonlat, s, 9000, 50000, { margineM: 0 }).every((c) => Number(c.split('/')[1]) <= Math.floor(mercX(9.1 + 10000 / gradoLon) * n)));
  assert.deepEqual(tessereAvanti([], [], 0, 1000), []);
});

// ─── «Improvvisamente non si vede più la strada» ─────────────────────────

test('senza percorso si chiedono la tessera sotto l’auto e quelle davanti, una volta sola', async () => {
  const { tessereDavanti } = await import('../src/budget.js');
  // Una scena finta: un grado ogni centomila metri, dal punto (12, 42).
  const lonLat = (x, y) => [12 + x / 100000, 42 + y / 100000];
  const fermo = tessereDavanti(lonLat, 0, 0, 1, 0, { passi: [0, 10, 20] });
  assert.equal(fermo.length, 1, 'tre punti nella stessa tessera: una chiave');
  const est = tessereDavanti(lonLat, 0, 0, 1, 0);
  assert.equal(est[0], fermo[0], 'la prima è quella sotto l’auto');
  assert.ok(est.length >= 2, 'a due chilometri si è in un’altra tessera');
  const [, x0] = est[0].split('/').map(Number);
  const [, x1] = est.at(-1).split('/').map(Number);
  assert.ok(x1 > x0, 'andando a est le tessere crescono in x');
  assert.deepEqual(tessereDavanti(() => [NaN, NaN], 0, 0, 1, 0), [], 'senza un posto, niente');
});

test('gli scarichi: prima le vicine, poi la scorta, tre alla volta', async () => {
  const { daScaricare } = await import('../src/budget.js');
  const base = { ha: () => false, inCorso: new Set(), fallite: new Map(), ora: 100000 };
  assert.deepEqual(daScaricare(['a', 'b'], ['c', 'd', 'e'], base), ['a', 'b', 'c']);
  assert.deepEqual(daScaricare(['a', 'b'], ['c'], { ...base, ha: (k) => k === 'a' }), ['b', 'c'], 'quella che c’è non si richiede');
  assert.deepEqual(daScaricare(['a', 'b', 'c'], ['d'], { ...base, inCorso: new Set(['a', 'x']) }), ['b'], 'due in corso: resta un posto');
  assert.deepEqual(daScaricare(['a'], ['a', 'b'], base), ['a', 'b'], 'una chiave due volte si chiede una volta');
});

test('una tessera andata male: quella sotto l’auto si riprova dopo pochi secondi, le lontane dopo trenta', async () => {
  const { daScaricare, RIPROVA_SOTTO_MS, RIPROVA_VICINE_MS, RIPROVA_LONTANE_MS } = await import('../src/budget.js');
  const fallite = new Map([
    ['sotto', 0],
    ['terza', 0],
    ['lontana', 0],
  ]);
  const chi = (ora) => daScaricare(['sotto', 'dopo', 'terza'], ['lontana'], { ha: (k) => k === 'dopo', inCorso: new Set(), fallite, ora });
  assert.deepEqual(chi(RIPROVA_SOTTO_MS - 1), [], 'appena fallite, nessuna');
  assert.deepEqual(chi(RIPROVA_SOTTO_MS), ['sotto']);
  assert.deepEqual(chi(RIPROVA_VICINE_MS), ['sotto', 'terza']);
  assert.deepEqual(chi(RIPROVA_LONTANE_MS), ['sotto', 'terza', 'lontana']);
  assert.ok(RIPROVA_SOTTO_MS <= 5000, 'la strada sotto l’auto non aspetta mezzo minuto');
});

test('i buchi del percorso: dove la scena non c’è, e non il bordo fra due tessere', async () => {
  const { buchiDelPercorso } = await import('../src/budget.js');
  // Un percorso dritto verso est; la scena c'è fino a 1000 m e da 3000 m.
  const puntoA = (v) => [v, 0];
  const dentro = (x) => x <= 1000 || x >= 3000;
  assert.deepEqual(buchiDelPercorso(puntoA, dentro, 0, 6000), [[1040, 3000]]);
  assert.deepEqual(buchiDelPercorso(puntoA, () => true, 0, 6000), [], 'con la scena dappertutto, nessuno');
  assert.deepEqual(buchiDelPercorso(puntoA, () => false, 500, 2000), [[480, 2000]], 'senza scena, tutto il tratto');
  // Ottanta metri scoperti fra due tessere non sono un buco.
  assert.deepEqual(buchiDelPercorso(puntoA, (x) => x < 1000 || x > 1080, 0, 3000), []);
  // Andando avanti di dieci metri i confini non cambiano: stanno sulla griglia.
  assert.deepEqual(buchiDelPercorso(puntoA, dentro, 10, 6000), buchiDelPercorso(puntoA, dentro, 30, 6000));
});
