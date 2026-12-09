import assert from 'node:assert/strict';
import test from 'node:test';
import { ALTEZZA_LIVELLO, PENDENZA, PENDENZA_MAX, SCAVALCO_M, TRINCEA_M, TRINCEA_STRADA_M, altezzaLivello, arrotonda, grafoStrade, larghezzaStrada, livelloStrada, segnaRotonde, uniscIBordi } from '../src/elevazione.js';

// Metri = pixel, per semplicità.
const metri = (x, y) => [x, -y];

test('il livello: un ponte almeno 1, una galleria 0', () => {
  assert.equal(livelloStrada({ brunnel: 'bridge' }), 1);
  assert.equal(livelloStrada({ brunnel: 'bridge', layer: 2 }), 2);
  assert.equal(livelloStrada({ brunnel: 'bridge', layer: -1 }), 1);
  assert.equal(livelloStrada({ brunnel: 'tunnel', layer: -1 }), 0);
  assert.equal(livelloStrada({}), 0);
  assert.equal(livelloStrada({ brunnel: 'bridge', layer: 0 }), 1, 'un ponte a layer 0 sta comunque in alto');
  assert.equal(livelloStrada({ brunnel: 'bridge', layer: 'x' }), 1);
  assert.equal(livelloStrada({ brunnel: 'bridge', layer: 9 }), 5);
  assert.equal(livelloStrada({ layer: 1 }), 0, 'un layer senza ponte resta a terra');
  assert.equal(altezzaLivello(2), 2 * ALTEZZA_LIVELLO);
});

test('le larghezze: rampe strette, autostrade a doppio senso larghe', () => {
  assert.equal(larghezzaStrada({ class: 'motorway', ramp: 1 }), 6.5);
  assert.equal(larghezzaStrada({ class: 'motorway', oneway: 1 }), 11.5);
  assert.ok(larghezzaStrada({ class: 'motorway' }) > 20);
});

/** Una strada a terra che sale su un ponte e riscende. */
function ponte() {
  return [
    { p: { class: 'primary' }, g: [[0, 0], [400, 0]] },
    { p: { class: 'primary', brunnel: 'bridge', layer: 1 }, g: [[400, 0], [700, 0]] },
    { p: { class: 'primary' }, g: [[700, 0], [1100, 0]] },
  ];
}

const quotaA = (g, x) => {
  let meglio = null;
  for (const n of g.nodi) if (!meglio || Math.abs(n.x - x) < Math.abs(meglio.x - x)) meglio = n;
  return meglio.h;
};

test('il ponte sta al suo livello, e la rampa sale piano', () => {
  const g = grafoStrade(ponte(), metri);
  assert.ok(Math.abs(quotaA(g, 550) - ALTEZZA_LIVELLO) < 0.05, 'in mezzo al ponte 7 m');
  assert.equal(quotaA(g, 0), 0, 'lontano, a terra');
  const salita = quotaA(g, 340);
  assert.ok(salita > 1 && salita < ALTEZZA_LIVELLO, `a 60 m dal ponte a metà salita (${salita})`);
  // Mai più ripida di quanto serve: la rampa è lunga almeno h/pendenza.
  assert.equal(quotaA(g, 400 - ALTEZZA_LIVELLO / PENDENZA - 30), 0);
  // E sale sempre, verso il ponte.
  let prima = -1;
  for (let x = 200; x <= 400; x += 10) {
    const h = quotaA(g, x);
    assert.ok(h >= prima - 0.05, `sale (${x}: ${h} dopo ${prima})`);
    prima = h;
  }
});

test('la strada che passa sotto resta a terra', () => {
  const strade = [...ponte(), { p: { class: 'motorway', oneway: 1 }, g: [[550, -500], [550, 500]] }];
  const g = grafoStrade(strade, metri);
  const sotto = g.nodi.filter((n) => Math.abs(n.x - 550) < 0.5 && Math.abs(n.y) > 3);
  assert.ok(sotto.length > 10);
  for (const n of sotto) assert.equal(n.h, 0);
});

test('un ponte sta sopra quello che scavalca (luce e impalcato), non otto metri per livello', () => {
  // Una strada a terra (x = 300), un cavalcavia al primo livello che la
  // scavalca (y = 0), e un viadotto al secondo che scavalca il cavalcavia
  // (x = 500) e poi scende sulla rampa a terra.
  const strade = [
    { p: { class: 'primary' }, g: [[300, -400], [300, 400]] },
    { p: { class: 'primary', brunnel: 'bridge', layer: 1 }, g: [[150, 0], [700, 0]] },
    { p: { class: 'primary' }, g: [[0, 0], [150, 0]] },
    { p: { class: 'primary' }, g: [[700, 0], [900, 0]] },
    { p: { class: 'motorway', brunnel: 'bridge', layer: 2 }, g: [[500, -300], [500, 200]] },
    { p: { class: 'motorway' }, g: [[500, 200], [500, 700]] },
  ];
  const g = grafoStrade(strade, metri);
  const L = ALTEZZA_LIVELLO;
  const vicino = (x, y) => g.nodi.reduce((m, n) => (Math.hypot(n.x - x, n.y - y) < Math.hypot(m.x - x, m.y - y) ? n : m));
  assert.ok(Math.abs(vicino(300, 0).h - L) < 0.3, `il cavalcavia sopra la strada (${vicino(300, 0).h})`);
  const sopra = vicino(500, -1).h;
  assert.ok(Math.abs(sopra - (L + SCAVALCO_M)) < 0.5, `il viadotto sopra il cavalcavia (${sopra})`);
  // Altrove il viadotto non sta più in alto del necessario, e scende sulla rampa senza scalini.
  // (Solo i nodi del viadotto e della sua rampa, non quelli del cavalcavia che incrocia.)
  const lungo = g.nodi.filter((n) => Math.abs(n.x - 500) < 0.01).sort((p, q) => p.y - q.y);
  let ripida = 0;
  for (let k = 1; k < lungo.length; k++) ripida = Math.max(ripida, Math.abs(lungo[k].h - lungo[k - 1].h) / Math.max(1, lungo[k].y - lungo[k - 1].y));
  assert.ok(ripida <= PENDENZA + 0.01, `al più del ${PENDENZA * 100}% (${(ripida * 100).toFixed(1)}%)`);
  assert.equal(vicino(500, -690).h, 0, 'in fondo alla rampa a terra');
});

test('la strada sopra la ferrovia resta a terra, e i binari passano sotto in trincea', () => {
  // «Il ponte che vedi in realtà è a livello strada, è la ferrovia che è sotto
  // in basso.» Un ponte corto sopra soli binari: nessuna salita, la ferrovia scende.
  const strade = [
    { p: { class: 'secondary' }, g: [[0, 0], [470, 0]] },
    { p: { class: 'secondary', brunnel: 'bridge', layer: 1 }, g: [[470, 0], [530, 0]] },
    { p: { class: 'secondary' }, g: [[530, 0], [1000, 0]] },
    { p: { class: 'rail' }, g: [[500, -600], [500, 600]] },
  ];
  const g = grafoStrade(strade, metri);
  const strada = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'secondary'));
  for (const n of strada) assert.ok(Math.abs(n.h) < 0.05, `la strada a terra (${n.x}: ${n.h})`);
  const binari = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'rail')).sort((p, q) => p.y - q.y);
  const sotto = binari.reduce((m, n) => (Math.abs(n.y) < Math.abs(m.y) ? n : m));
  assert.ok(Math.abs(sotto.h + TRINCEA_M) < 0.3, `sotto la strada i binari in basso (${sotto.h})`);
  assert.ok(binari.every((n) => n.h <= 0.01), 'mai sopra la strada');
  const lontano = binari.find((n) => n.y > 500);
  assert.ok(Math.abs(lontano.h) < 0.05, 'lontano di nuovo a terra');
  let ripida = 0;
  for (let k = 1; k < binari.length; k++) ripida = Math.max(ripida, Math.abs(binari[k].h - binari[k - 1].h) / Math.max(1, binari[k].y - binari[k - 1].y));
  assert.ok(ripida < 0.04, `una pendenza da ferrovia (${(ripida * 100).toFixed(1)}%)`);
});

test('la tangenziale in galleria sotto la rotonda sta sotto, in trincea («la rotonda è sopra e la tangenziale sotto»)', () => {
  // La tangenziale (una carreggiata) è in galleria per 60 m, dove le passa
  // sopra l'anello di una rotonda; prima e dopo è aperta.
  const strade = [
    { p: { class: 'motorway', oneway: 1 }, g: [[0, 0], [470, 0]] },
    { p: { class: 'motorway', oneway: 1, brunnel: 'tunnel', layer: -1 }, g: [[470, 0], [530, 0]] },
    { p: { class: 'motorway', oneway: 1 }, g: [[530, 0], [1000, 0]] },
    anello(500, 0, 25),
  ];
  const g = grafoStrade(strade, metri);
  const tangenziale = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'motorway')).sort((p, q) => p.x - q.x);
  const sotto = tangenziale.filter((n) => n.x >= 470 && n.x <= 530);
  assert.ok(sotto.length >= 2);
  for (const n of sotto) assert.ok(Math.abs(n.h + TRINCEA_STRADA_M) < 0.05, `in galleria sotto la rotonda (${n.x}: ${n.h})`);
  const rotonda = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'secondary'));
  for (const n of rotonda) assert.ok(Math.abs(n.h) < 0.05, `la rotonda a terra (${n.h})`);
  // Ci arriva con una rampa: dolce, e lontano di nuovo a terra.
  let ripida = 0;
  for (let k = 1; k < tangenziale.length; k++) ripida = Math.max(ripida, Math.abs(tangenziale[k].h - tangenziale[k - 1].h) / Math.max(0.5, tangenziale[k].x - tangenziale[k - 1].x));
  assert.ok(ripida < 0.06, `una pendenza da autostrada (${(ripida * 100).toFixed(1)}%)`);
  assert.ok(tangenziale.every((n) => n.h <= 0.01), 'mai sopra la rotonda');
  assert.ok(Math.abs(tangenziale[0].h) < 0.05 && Math.abs(tangenziale.at(-1).h) < 0.05, 'lontano a terra');
});

test('la trincea non tira giù un incrocio lì accanto, ma ci scende al più del PENDENZA_MAX', () => {
  // Una strada in galleria sotto un'altra, con un incrocio a 30 m dall'imbocco.
  const strade = [
    { p: { class: 'secondary' }, g: [[0, 0], [440, 0]] },
    { p: { class: 'secondary' }, g: [[440, 0], [470, 0]] },
    { p: { class: 'secondary', brunnel: 'tunnel' }, g: [[470, 0], [500, 0]] },
    { p: { class: 'secondary' }, g: [[500, 0], [1000, 0]] },
    { p: { class: 'tertiary' }, g: [[440, 0], [440, 300]] },
    { p: { class: 'primary' }, g: [[485, -300], [485, 300]] },
  ];
  const g = grafoStrade(strade, metri);
  const incrocio = g.nodi.find((n) => Math.abs(n.x - 440) < 0.5 && Math.abs(n.y) < 0.5);
  assert.ok(Math.abs(incrocio.h) < 0.05, `l'incrocio resta a terra (${incrocio.h})`);
  const imbocco = g.nodi.find((n) => Math.abs(n.x - 470) < 0.5 && Math.abs(n.y) < 0.5);
  assert.ok(imbocco.h < -2 && imbocco.h >= -30 * PENDENZA_MAX - 0.05, `all'imbocco scende quanto può (${imbocco.h})`);
  const sopra = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'primary'));
  for (const n of sopra) assert.ok(Math.abs(n.h) < 0.05, `la strada sopra a terra (${n.h})`);
  const traversa = g.nodi.filter((n) => n.feats.every((fi) => g.feats[fi].cls === 'tertiary'));
  for (const n of traversa) assert.ok(Math.abs(n.h) < 0.05, `la traversa a terra (${n.h})`);
});

test('al passaggio a livello niente ponte; e sopra binari e strada il ponte resta un ponte', () => {
  const livello = grafoStrade(
    [
      { p: { class: 'secondary' }, g: [[0, 0], [1000, 0]] },
      { p: { class: 'rail' }, g: [[500, -600], [500, 600]] },
    ],
    metri,
  );
  for (const n of livello.nodi) assert.ok(Math.abs(n.h) < 0.05, `tutto a terra (${n.x}, ${n.y}: ${n.h})`);
  const misto = grafoStrade(
    [
      ...ponte(),
      { p: { class: 'rail' }, g: [[520, -500], [520, 500]] },
      { p: { class: 'primary' }, g: [[600, -500], [600, 500]] },
    ],
    metri,
  );
  assert.ok(quotaA(misto, 560) > ALTEZZA_LIVELLO - 0.5, 'scavalca anche una strada: resta in quota');
});

test('i capi tagliati sul bordo delle tessere si uniscono', () => {
  const strade = [
    { p: {}, g: [[100, 200], [4096, 1000]] },
    { p: {}, g: [[4096, 1002.5], [5000, 1500]] },
  ];
  assert.equal(uniscIBordi(strade), 1);
  assert.deepEqual(strade[0].g[1], strade[1].g[0]);
});

test('sul bordo della tessera il viadotto non si unisce alla rampa a terra che gli passa sotto', () => {
  // Il bordo (x = 4096) passa dove un viadotto al terzo livello corre sopra
  // una rampa a terra, a un pixel e mezzo in pianta: ognuno col suo seguito.
  const viadotto = { class: 'trunk', brunnel: 'bridge', layer: 3, ramp: 1 };
  const rampa = { class: 'motorway', ramp: 1 };
  const strade = [
    { p: viadotto, g: [[3000, 1000], [4096, 1000]] },
    { p: viadotto, g: [[4096, 1001], [5200, 1000]] },
    { p: rampa, g: [[3000, 1003], [4096, 1002.5]] },
    { p: rampa, g: [[4096, 1002], [5200, 1100]] },
  ];
  assert.equal(uniscIBordi(strade), 2);
  assert.deepEqual(strade[0].g[1], strade[1].g[0]);
  assert.deepEqual(strade[2].g[1], strade[3].g[0]);
  assert.ok(Math.abs(strade[0].g[1][1] - strade[2].g[1][1]) > 1, 'i due capi restano dove sono');
  // E nel grafo la rampa resta a terra lontano dal viadotto.
  const g = grafoStrade(strade, metri);
  const L = ALTEZZA_LIVELLO;
  for (const n of g.nodi) if (Math.abs(n.x - 4096) < 300 && n.y < -1001.2) assert.ok(n.h < L, `la rampa sotto il viadotto (${n.x.toFixed(0)}, ${n.y.toFixed(1)}: ${n.h.toFixed(1)})`);
});

/** Un anello di raggio [r] attorno a [cx, cy], a [n] lati, come strada a sé. */
function anello(cx, cy, r, n = 16, p = { class: 'secondary' }) {
  const g = [];
  for (let k = 0; k <= n; k++) {
    const a = (2 * Math.PI * (k % n)) / n;
    g.push([cx + r * Math.cos(a), cy + r * Math.sin(a)]);
  }
  return { p, g };
}

/*
 * «Mi è capitato in due rotonde che erano a livello strada ma le faceva
 * vedere sopraelevate.» Una rotonda a terra, coi suoi bracci, a una
 * quarantina di metri dal capo di un cavalcavia: il rilassamento la tirava su
 * quasi all'altezza del ponte (era a sei, sette metri).
 */
function rotondaVicinoAlPonte() {
  return [
    // Il cavalcavia, da 100 a 400, a terra dopo.
    { p: { class: 'primary', brunnel: 'bridge', layer: 1 }, g: [[100, 0], [400, 0]] },
    { p: { class: 'primary' }, g: [[400, 0], [800, 0]] },
    // Il braccio verso la rotonda (centro a 0,0, raggio 18): 82 m dal ponte all'anello.
    { p: { class: 'primary' }, g: [[18, 0], [100, 0]] },
    anello(0, 0, 18),
    // Gli altri bracci, corti, verso le case.
    { p: { class: 'secondary' }, g: [[-18, 0], [-120, 0]] },
    { p: { class: 'secondary' }, g: [[0, 18], [0, 120]] },
    { p: { class: 'secondary' }, g: [[0, -18], [0, -120]] },
    // E un isolato fra i bracci, che chiude il giro.
    { p: { class: 'minor' }, g: [[-120, 0], [-120, 120], [0, 120]] },
  ];
}

test('una rotonda a terra vicino a un cavalcavia resta a terra; la salita è nel braccio', () => {
  const g = grafoStrade(rotondaVicinoAlPonte(), metri);
  const sullAnello = g.nodi.filter((n) => Math.abs(Math.hypot(n.x, n.y) - 18) < 0.5);
  assert.ok(sullAnello.length >= 16);
  for (const n of sullAnello) assert.ok(n.h < 0.05, `l'anello a terra (${n.x.toFixed(0)},${n.y.toFixed(0)}: ${n.h.toFixed(2)} m)`);
  // Il ponte resta in quota, e il braccio sale da terra al ponte.
  assert.ok(Math.abs(quotaA(g, 250) - ALTEZZA_LIVELLO) < 0.05);
  const meta = g.nodi.filter((n) => Math.abs(n.y) < 0.5 && n.x > 50 && n.x < 70)[0];
  assert.ok(meta.h > 1 && meta.h < ALTEZZA_LIVELLO - 1, `a metà braccio a metà salita (${meta.h})`);
  // Gli altri bracci, oltre la rotonda, a terra.
  for (const n of g.nodi.filter((q) => q.x < -20 && Math.abs(q.y) < 0.5)) assert.equal(n.h, 0);
});

test('una rotonda a terra col cavalcavia attaccato all\'anello resta a terra («sopraelevata ma non lo era»)', () => {
  // Il ponte del braccio comincia proprio sull'anello (nelle tessere il pezzo
  // a terra fra la spalla e la rotonda a volte non c'è): un nodo in comune
  // col ponte non fa dell'anello un ponte.
  const strade = [
    { p: { class: 'primary', brunnel: 'bridge', layer: 1 }, g: [[18, 0], [300, 0]] },
    { p: { class: 'primary' }, g: [[300, 0], [700, 0]] },
    anello(0, 0, 18),
    { p: { class: 'secondary' }, g: [[-18, 0], [-120, 0]] },
    { p: { class: 'secondary' }, g: [[0, 18], [0, 120]] },
    { p: { class: 'secondary' }, g: [[0, -18], [0, -120]] },
  ];
  const g = grafoStrade(strade, metri);
  const sullAnello = g.nodi.filter((n) => Math.abs(Math.hypot(n.x, n.y) - 18) < 0.5);
  assert.ok(sullAnello.length >= 16);
  for (const n of sullAnello) assert.ok(n.h < 0.05, `l'anello a terra (${n.x.toFixed(0)},${n.y.toFixed(0)}: ${n.h.toFixed(2)} m)`);
  // Il ponte sale dalla rotonda, e in mezzo è in quota.
  assert.ok(quotaA(g, 160) > ALTEZZA_LIVELLO - 0.5, `il ponte in quota (${quotaA(g, 160)})`);
});

test('una rotonda con un pezzo di ponte suo resta in quota', () => {
  // L'anello passa sopra una strada: metà è ponte.
  const sopra = { class: 'secondary', brunnel: 'bridge', layer: 1 };
  const a = anello(0, 0, 25, 16).g;
  const strade = [
    { p: { class: 'secondary' }, g: a.slice(0, 9) },
    { p: sopra, g: a.slice(8) },
    { p: { class: 'primary' }, g: [[0, -300], [0, 300]] },
  ];
  const g = grafoStrade(strade, metri);
  const sullAnello = g.nodi.filter((n) => Math.abs(Math.hypot(n.x, n.y) - 25) < 1 && n.y < -5);
  assert.ok(sullAnello.length > 3);
  for (const n of sullAnello) assert.ok(n.h > ALTEZZA_LIVELLO - 0.5, `la metà sul ponte in quota (${n.h})`);
});

test('le rotonde: un anello tondo sì, un isolato quadrato no', () => {
  const g = grafoStrade([anello(0, 0, 15, 12), { p: { class: 'minor' }, g: [[200, 0], [260, 0], [260, 60], [200, 60], [200, 0]] }], metri);
  assert.ok(g.nodi.filter((n) => n.rotonda).every((n) => Math.hypot(n.x, n.y) < 16));
  assert.ok(g.nodi.some((n) => n.rotonda));
  assert.equal(segnaRotonde([], []), 0);
});

test('le curve arrotondate: niente spigoli, gli incroci restano dove sono', () => {
  // Una strada che gira ad angolo retto a (100, 0), un metro = un pixel.
  const g = arrotonda([[0, 0], [100, 0], [100, 100]], 35, 1);
  assert.ok(g.length > 6, `un arco (${g.length} punti)`);
  let peggio = 0;
  for (let k = 1; k < g.length - 1; k++) {
    const a = Math.atan2(g[k][1] - g[k - 1][1], g[k][0] - g[k - 1][0]);
    const b = Math.atan2(g[k + 1][1] - g[k][1], g[k + 1][0] - g[k][0]);
    peggio = Math.max(peggio, Math.abs(Math.atan2(Math.sin(b - a), Math.cos(b - a))));
  }
  assert.ok(peggio <= (11 * Math.PI) / 180, `al più dieci gradi per punto (${((peggio * 180) / Math.PI).toFixed(1)})`);
  // Il raggio: l'arco passa a r(√2−1) dall'angolo.
  const vicino = Math.min(...g.map((q) => Math.hypot(q[0] - 100, q[1])));
  assert.ok(Math.abs(vicino - 35 * (Math.SQRT2 - 1)) < 0.5, `raggio 35 m (${vicino.toFixed(1)})`);
  assert.deepEqual(g[0], [0, 0]);
  assert.deepEqual(g.at(-1), [100, 100]);
  // Un incrocio non si sposta.
  const f = arrotonda([[0, 0], [100, 0], [100, 100]], 35, 1, (q) => q[0] === 100 && q[1] === 0);
  assert.deepEqual(f, [[0, 0], [100, 0], [100, 100]]);
});

test('due curve di fila: mai due volte lo stesso nodo (un tratto lungo zero)', () => {
  // Due archi che si toccano a metà del tratto: quel punto arrivava doppio, e
  // lì i bordi, i parapetti e l'impalcato della rampa uscivano a spuntone.
  const mezzoMetro = (x, y) => [x * 0.5, -y * 0.5];
  const g = grafoStrade([{ p: { class: 'motorway', ramp: 1 }, g: [[0, 0], [40, 0], [60, 20], [60, 60], [80, 80], [120, 80]] }], mezzoMetro);
  const f = g.feats[0];
  for (let k = 1; k < f.nodi.length; k++) {
    const a = g.nodi[f.nodi[k - 1]];
    const b = g.nodi[f.nodi[k]];
    assert.notEqual(f.nodi[k], f.nodi[k - 1], `il nodo ${k} è quello di prima`);
    assert.ok(Math.hypot(b.x - a.x, b.y - a.y) > 1e-3, `il tratto ${k} è lungo zero`);
  }
});

test('un binario che va e torna sullo stesso bivio si divide lì: nessuna punta', () => {
  // Nella tessera una linea sola: dal bivio verso ovest fino a un tronchino,
  // indietro sullo stesso binario fino al bivio, e poi via verso est.
  const strade = [
    { p: { class: 'rail' }, g: [[300, 100], [150, 50], [0, 0], [-120, 0], [-200, 0], [-100, 0], [0, 0], [150, -50], [300, -100]] },
  ];
  const g = grafoStrade(strade, metri);
  let peggio = 0;
  for (const f of g.feats) {
    for (let k = 1; k < f.nodi.length - 1; k++) {
      const [a, b, c] = [g.nodi[f.nodi[k - 1]], g.nodi[f.nodi[k]], g.nodi[f.nodi[k + 1]]];
      const t1 = Math.atan2(b.y - a.y, b.x - a.x);
      const t2 = Math.atan2(c.y - b.y, c.x - b.x);
      peggio = Math.max(peggio, (Math.abs(Math.atan2(Math.sin(t2 - t1), Math.cos(t2 - t1))) * 180) / Math.PI);
    }
  }
  assert.ok(peggio < 100, `la curva più stretta dentro un binario: ${peggio.toFixed(0)}°`);
  // Il tronchino c'è ancora, una volta sola.
  const ovest = g.feats.filter((f) => f.nodi.some((i) => g.nodi[i].x < -190));
  assert.equal(ovest.length, 1);
});

test('al bivio a pochi metri da un ponte i due rami non si compenetrano: salgono insieme, poi uno scende', async () => {
  // Uno svincolo vero (in metri dal bivio, senza nomi): una rampa si stacca
  // da una strada che dopo pochi metri sale su un ponte. Ferme alla quota del
  // bivio restava uno scalino verso il ponte; una saliva e l'altra scendeva,
  // e nel cuneo le due carreggiate erano una dentro l'altra (1,5 m).
  const { readFileSync } = await import('node:fs');
  const strade = JSON.parse(readFileSync(new URL('./bivio-al-ponte.json', import.meta.url)));
  const { nodi, feats } = grafoStrade(strade, (x, y) => [x, -y]);
  let peggio = 0;
  for (let fi = 0; fi < feats.length; fi++) {
    for (const i of feats[fi].nodi) {
      const P = nodi[i];
      if (Math.hypot(P.x, P.y) > 25) continue;
      for (let fj = 0; fj < feats.length; fj++) {
        if (fj === fi) continue;
        const f = feats[fj];
        for (let k = 1; k < f.nodi.length; k++) {
          if (f.nodi[k - 1] === i || f.nodi[k] === i) continue;
          const [A, B] = [nodi[f.nodi[k - 1]], nodi[f.nodi[k]]];
          const ex = B.x - A.x;
          const ey = B.y - A.y;
          const l2 = ex * ex + ey * ey;
          const u = l2 ? Math.max(0, Math.min(1, ((P.x - A.x) * ex + (P.y - A.y) * ey) / l2)) : 0;
          if (Math.hypot(P.x - A.x - ex * u, P.y - A.y - ey * u) >= Math.min(feats[fi].w, f.w) / 2) continue;
          const dz = Math.abs(P.h - (A.h + (B.h - A.h) * u));
          if (dz < 4.5) peggio = Math.max(peggio, dz);
        }
      }
    }
  }
  assert.ok(peggio <= 0.8, `nel cuneo del bivio: ${peggio.toFixed(1)} m fra le due carreggiate`);
  // E niente scalini: il ponte resta raggiungibile.
  for (const n of nodi) for (const e of n.adj) assert.ok(Math.abs(n.h - nodi[e.to].h) - PENDENZA_MAX * e.d < 0.1, 'uno scalino');
});

test('sotto un viadotto che non può salire (entra in galleria lì dopo) la strada di sotto scende in trincea', () => {
  // Il viadotto entra in una galleria che passa sotto un'altra strada, e per
  // arrivarci scende: sopra la strada di sotto (x = 285) restava a 4 m.
  const strade = [
    { p: { class: 'motorway', oneway: 1 }, g: [[0, 0], [200, 0]] },
    { p: { class: 'motorway', oneway: 1, brunnel: 'bridge', layer: 1 }, g: [[200, 0], [300, 0]] },
    { p: { class: 'motorway', oneway: 1, brunnel: 'tunnel' }, g: [[300, 0], [700, 0]] },
    { p: { class: 'minor' }, g: [[285, -300], [285, 300]] },
    { p: { class: 'minor' }, g: [[330, -300], [330, 300]] },
  ];
  const g = grafoStrade(strade, metri);
  const viadotto = g.nodi.filter((n) => Math.abs(n.y) < 0.01 && n.x > 270 && n.x < 300 && Math.abs(n.x - 285) > 0.01).sort((a, b) => a.x - b.x);
  const k = viadotto.findIndex((n) => n.x > 285);
  const [A, B] = [viadotto[k - 1], viadotto[k]];
  const sopra = A.h + ((B.h - A.h) * (285 - A.x)) / (B.x - A.x);
  const sotto = g.nodi.filter((n) => Math.abs(n.x - 285) < 0.01 && Math.abs(n.y) < 6);
  assert.ok(sotto.length);
  for (const n of sotto) assert.ok(sopra - n.h >= SCAVALCO_M - 0.3, `la luce sotto il viadotto: ${(sopra - n.h).toFixed(1)} m (sopra ${sopra.toFixed(1)}, sotto ${n.h.toFixed(1)})`);
  // Lontano torna a terra, e ci arriva senza scalini.
  for (const n of g.nodi.filter((n) => Math.abs(n.x - 285) < 0.01 && Math.abs(n.y) > 100)) assert.equal(n.h, 0);
  for (const n of g.nodi) for (const e of n.adj) assert.ok(Math.abs(n.h - g.nodi[e.to].h) - PENDENZA_MAX * e.d < 0.1, 'uno scalino');
});

test('fra il viadotto e il ponte dopo la superstrada resta in quota, anche con le rampe a terra accanto («non esiste questa gobba»)', () => {
  const sp = { class: 'trunk', oneway: 1 };
  const ponte = { ...sp, brunnel: 'bridge', layer: 1 };
  const rampa = { class: 'trunk', oneway: 1, ramp: 1 };
  const strade = [
    { p: sp, g: [[0, 0], [300, 0]] },
    { p: ponte, g: [[300, 0], [900, 0]] },
    // Il tratto a terra nei dati, 330 m, fra il viadotto e il ponte dopo.
    { p: sp, g: [[900, 0], [960, 0], [1160, 0], [1230, 0]] },
    { p: ponte, g: [[1230, 0], [1500, 0]] },
    { p: sp, g: [[1500, 0], [2200, 0]] },
    // L'uscita: corre accanto alla carreggiata, a sei metri, e scende alla
    // strada di sotto, a terra.
    { p: rampa, g: [[960, 0], [1000, 6], [1150, 6], [1300, 160]] },
    { p: { class: 'secondary' }, g: [[700, 160], [800, 160], [1300, 160], [1400, 160]] },
  ];
  const g = grafoStrade(strade, metri);
  const sulla = (x) => {
    let meglio = null;
    for (const n of g.nodi) if (Math.abs(n.y) < 0.5 && (!meglio || Math.abs(n.x - x) < Math.abs(meglio.x - x))) meglio = n;
    return meglio.h;
  };
  for (const x of [920, 1000, 1065, 1150, 1210]) {
    assert.ok(Math.abs(sulla(x) - ALTEZZA_LIVELLO) < 0.3, `a ${x} m la carreggiata sta alla quota dei ponti (${sulla(x).toFixed(2)})`);
  }
  // Le rampe invece scendono a terra, dove incontrano la strada di sotto.
  const giu = g.nodi.find((n) => Math.abs(n.x - 1300) < 1 && Math.abs(n.y + 160) < 1);
  assert.equal(giu.h, 0, 'in fondo alla rampa, a terra');
  // E lontano dai ponti la superstrada è a terra come prima.
  assert.equal(sulla(0), 0);
  assert.equal(sulla(2200), 0);
});
