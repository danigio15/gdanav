import assert from 'node:assert/strict';
import test from 'node:test';
import { BUDGET, daDisegnare, distanzaTessera, pianoTessere } from '../src/budget.js';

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
