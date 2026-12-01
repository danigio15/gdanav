// Il traffico della vista «Corsie» (`traffico.js`) su strade inventate in
// metri: nessun posto vero. Le linee di TomTom arrivano spostate di qualche
// metro e attraversano gli incroci e le rotonde a modo loro; la tinta deve
// stare sull'asfalto della via, nella metà del suo senso, e fermarsi prima
// degli incroci.
import assert from 'node:assert/strict';
import test from 'node:test';
import { IndiceCorsie, bordiCorsie, normalizza, raccordi } from '../src/corsie.js';
import { MARGINE_TINTA_M, PASSO_TRAFFICO_M, codeLungoIlPercorso, incroci, lineaSulleVie, mezzaVia, postoDellaTinta, trafficoSulleVie, trattiDelPercorso, uniscIlFlusso } from '../src/traffico.js';

/** Le vie inventate (`g` già in metri), pronte come sulla pagina. */
function indiceDi(grezze) {
  const strade = grezze.map(normalizza);
  for (const v of strade) {
    v.xy = [];
    for (let i = 0; i < v.ll.length; i += 2) v.xy.push([v.ll[i], v.ll[i + 1]]);
    v.llVia = v.ll;
  }
  const rr = raccordi(strade);
  strade.forEach((v, i) => (v.raccordo = rr[i]));
  return new IndiceCorsie(strade);
}

/** Un punto ogni [passo] metri lungo la spezzata [p] `[[x, y], …]`. */
function campiona(p, passo = PASSO_TRAFFICO_M) {
  const out = [];
  for (let k = 1; k < p.length; k++) {
    const [a, b] = [p[k - 1], p[k]];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]);
    for (let s = 0; s < l; s += passo) out.push([a[0] + ((b[0] - a[0]) * s) / l, a[1] + ((b[1] - a[1]) * s) / l]);
  }
  out.push(p.at(-1));
  return out;
}

/** La linea di TomTom: la spezzata [p] spostata di [dx, dy], con un poco di rumore. */
const tomtom = (p, [dx, dy], seme = 1) => campiona(p).map(([x, y], k) => [x + dx + 0.7 * Math.sin(k * 0.9 + seme), y + dy + 0.7 * Math.cos(k * 0.7 + seme)]);

/** Il punto della via [v] più vicino a [q]: lo scostamento a sinistra della sua linea, e dove. */
function sullaVia(v, q) {
  let meglio = null;
  for (let k = 1; k < v.xy.length; k++) {
    const [a, b] = [v.xy[k - 1], v.xy[k]];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const tx = (b[0] - a[0]) / l;
    const ty = (b[1] - a[1]) / l;
    const u = Math.max(0, Math.min(l, (q[0] - a[0]) * tx + (q[1] - a[1]) * ty));
    const px = a[0] + tx * u;
    const py = a[1] + ty * u;
    const d = Math.hypot(q[0] - px, q[1] - py);
    if (!meglio || d < meglio.d) meglio = { d, o: -(q[0] - px) * ty + (q[1] - py) * tx };
  }
  return meglio;
}

/**
 * Ogni tinta sta dentro l'asfalto della sua via: il mezzo e i due bordi
 * (mezza larghezza di qua e di là) fra il bordo sinistro e il destro
 * dell'asfalto, con almeno [margine] di avanzo. Restituisce di quanto, al
 * meno, i bordi stanno dentro.
 */
function dentroLAsfalto(indice, tinte, margine = 0.25) {
  let minimo = Infinity;
  for (const t of tinte) {
    const v = indice.strade.find((w) => w.id === t.via);
    const B = bordiCorsie(v);
    const sinistra = B.sinistra + v.margini[0];
    const destra = B.destra - v.margini[1];
    for (const q of t.punti) {
      const { o } = sullaVia(v, q);
      const avanzo = Math.min(sinistra - (o + t.largo / 2), o - t.largo / 2 - destra);
      assert.ok(avanzo >= margine, `via ${t.via}: la tinta esce dall'asfalto in ${q.map((c) => c.toFixed(1))} (${avanzo.toFixed(2)} m)`);
      minimo = Math.min(minimo, avanzo);
    }
  }
  return minimo;
}

// Un incrocio di città: una strada a doppio senso da ovest a est e una da sud
// a nord, una corsia per senso, spezzate sull'incrocio come in OpenStreetMap.
const INCROCIO = [
  { id: 1, hw: 'secondary', g: [-300, 0, 0, 0] },
  { id: 2, hw: 'secondary', g: [0, 0, 300, 0] },
  { id: 3, hw: 'residential', g: [0, -300, 0, 0] },
  { id: 4, hw: 'residential', g: [0, 0, 0, 300] },
];

test('i due sensi di una strada: ognuno nella sua metà, sull\'asfalto, anche con la linea di TomTom a sette metri', () => {
  const indice = indiceDi(INCROCIO);
  // Verso est TomTom passa 7 m a nord (sulla metà sbagliata, oltre il
  // marciapiede); verso ovest 6 m a sud. Tutte e due attraversano l'incrocio.
  const linee = [
    { punti: tomtom([[-250, 0], [250, 0]], [3, 7], 1), livello: 2 },
    { punti: tomtom([[250, 0], [-250, 0]], [-2, -6], 2), livello: 1 },
  ];
  const tinte = trafficoSulleVie(linee, indice);
  assert.ok(tinte.length >= 4, `una tinta per senso, di qua e di là dall'incrocio (${tinte.length})`);
  dentroLAsfalto(indice, tinte);
  for (const t of tinte) {
    // A destra di chi va: verso est la metà a sud (y < 0), verso ovest quella a nord.
    const est = t.punti.at(-1)[0] > t.punti[0][0];
    for (const [, y] of t.punti) assert.ok(est ? y < -0.2 : y > 0.2, `verso ${est ? 'est' : 'ovest'} la tinta è nella metà sbagliata (y = ${y.toFixed(2)})`);
    assert.ok(t.code.every(([, , l]) => l === (est ? 2 : 1)), 'il livello di ognuno');
    // Larga quanto la sua corsia meno il margine.
    const v = indice.strade.find((w) => w.id === t.via);
    assert.ok(Math.abs(t.largo - (v.lw - 2 * MARGINE_TINTA_M)) < 1e-9, `larga ${t.largo}`);
  }
});

test("all'incrocio la tinta si ferma prima dell'asfalto della strada che incrocia", () => {
  const indice = indiceDi(INCROCIO);
  const tinte = trafficoSulleVie([{ punti: tomtom([[-250, 0], [250, 0]], [0, 5]), livello: 2 }], indice);
  const traverso = mezzaVia(indice.strade[2]);
  for (const t of tinte) for (const [x] of t.punti) assert.ok(Math.abs(x) >= traverso + 0.9, `la tinta entra nell'incrocio (x = ${x.toFixed(2)})`);
  // Ma fino a lì c'è: non si ferma lontano.
  const vicino = Math.min(...tinte.flatMap((t) => t.punti.map(([x]) => Math.abs(x))));
  assert.ok(vicino < traverso + 2.5, `si ferma troppo prima (${vicino.toFixed(2)} m)`);
  // Lo stesso per la strada che incrocia: i tagli stanno attorno al nodo.
  const [[da, a]] = incroci(indice, 2);
  assert.ok(da < 300 && a > 300 && a - da > 2 * mezzaVia(indice.strade[0]), `${da} ${a}`);
});

test('dove due vie si continuano capo con capo (la stessa strada spezzata) la tinta non si interrompe', () => {
  const indice = indiceDi([
    { id: 1, hw: 'tertiary', g: [-300, 0, 0, 0] },
    { id: 2, hw: 'tertiary', g: [0, 0, 300, 0] },
  ]);
  assert.deepEqual(incroci(indice, 0), []);
  const tinte = trafficoSulleVie([{ punti: tomtom([[-250, 0], [250, 0]], [0, -6]), livello: 1 }], indice);
  // Due tinte (una per via) che si toccano al nodo.
  assert.equal(tinte.length, 2);
  const capi = tinte.flatMap((t) => [t.punti[0][0], t.punti.at(-1)[0]]).sort((a, b) => a - b);
  assert.ok(Math.abs(capi[1]) < 2.5 && Math.abs(capi[2]) < 2.5, `capi al nodo: ${capi}`);
  dentroLAsfalto(indice, tinte);
});

test('una strada dritta con una laterale a T: la tinta continua senza stacco; la laterale si ferma prima', () => {
  const traverso = (indice) => mezzaVia(indice.strade.find((w) => w.id === 3));
  for (const spezzata of [false, true]) {
    // La strada da ovest a est, intera o spezzata sul nodo come in
    // OpenStreetMap; la laterale arriva da sud e ci finisce.
    const indice = indiceDi([
      ...(spezzata
        ? [
            { id: 1, hw: 'secondary', g: [-300, 0, 0, 0] },
            { id: 2, hw: 'secondary', g: [0, 0, 300, 0] },
          ]
        : [{ id: 1, hw: 'secondary', g: [-300, 0, 0, 0, 300, 0] }]),
      { id: 3, hw: 'residential', g: [0, -300, 0, 0] },
    ]);
    const linee = [
      { punti: tomtom([[-250, 0], [250, 0]], [2, 6], 1), livello: 2 },
      { punti: tomtom([[250, 0], [-250, 0]], [-3, -5], 2), livello: 1 },
      { punti: tomtom([[0, -250], [0, 0], [0, 9]], [5, 0], 3), livello: 1 },
    ];
    const tinte = trafficoSulleVie(linee, indice);
    dentroLAsfalto(indice, tinte);
    for (const av of [true, false]) {
      const xs = tinte.filter((t) => t.via !== 3 && t.av === av).flatMap((t) => t.punti.map(([x]) => x));
      // Senza buchi: fra un punto e l'altro, lungo la strada, al più il passo.
      xs.sort((p, q) => p - q);
      let buco = 0;
      for (let k = 1; k < xs.length; k++) if (xs[k] > -60 && xs[k - 1] < 60) buco = Math.max(buco, xs[k] - xs[k - 1]);
      assert.ok(buco < 2.6, `${spezzata ? 'spezzata' : 'intera'}, verso ${av ? 'est' : 'ovest'}: un buco di ${buco.toFixed(1)} m alla laterale`);
      assert.ok(xs[0] < -200 && xs.at(-1) > 200, 'da un capo all\'altro');
    }
    // Spezzata: i due capi sul nodo continuano l'uno nell'altro (lì la tinta non sfuma); gli altri no.
    if (spezzata) {
      for (const t of tinte.filter((q) => q.via !== 3)) {
        const alNodo = (q) => Math.abs(q[0]) < 1;
        assert.deepEqual(t.continua, [alNodo(t.punti[0]), alNodo(t.punti.at(-1))], `via ${t.via}`);
      }
    }
    // La laterale (verso nord, a destra la metà a est) si ferma prima dell'asfalto della strada.
    const laterale = tinte.filter((t) => t.via === 3);
    assert.ok(laterale.length >= 1);
    const fine = Math.max(...laterale.flatMap((t) => t.punti.map(([, y]) => y)));
    assert.ok(fine <= -mezzaVia(indice.strade[0]) - 0.9 && fine > -mezzaVia(indice.strade[0]) - 3, `la laterale arriva a y = ${fine.toFixed(2)}`);
    assert.ok(traverso(indice) > 0);
  }
  // Due laterali una di fronte all'altra (un incrocio vero), o una strada che
  // piega di più di 25° dove la laterale si stacca: lì la tinta si ferma.
  const croce = indiceDi([
    { id: 1, hw: 'secondary', g: [-300, 0, 0, 0, 300, 0] },
    { id: 3, hw: 'residential', g: [0, -300, 0, 0] },
    { id: 4, hw: 'residential', g: [0, 0, 0, 300] },
  ]);
  assert.equal(incroci(croce, 0).length, 1);
  const piega = indiceDi([
    { id: 1, hw: 'secondary', g: [-300, 0, 0, 0, 200, 150] },
    { id: 3, hw: 'residential', g: [0, -300, 0, 0] },
  ]);
  assert.equal(incroci(piega, 0).length, 1);
});

test('un senso unico: la tinta in mezzo, larga quanto le corsie meno il margine; contromano niente', () => {
  const indice = indiceDi([{ id: 1, hw: 'primary', oneway: 'yes', lanes: '2', g: [-300, 0, 300, 0] }]);
  const tinte = trafficoSulleVie([{ punti: tomtom([[-250, 0], [250, 0]], [0, 6]), livello: 3 }], indice);
  assert.equal(tinte.length, 1);
  const v = indice.strade[0];
  assert.ok(Math.abs(tinte[0].largo - (2 * v.lw - 2 * MARGINE_TINTA_M)) < 1e-9);
  for (const [, y] of tinte[0].punti) assert.ok(Math.abs(y) < 0.01, `in mezzo (y = ${y})`);
  assert.equal(postoDellaTinta(v, true).centro, 0);
  dentroLAsfalto(indice, tinte);
  // La linea al contrario su un senso unico non è di questa via.
  assert.deepEqual(trafficoSulleVie([{ punti: tomtom([[250, 0], [-250, 0]], [0, 3]), livello: 3 }], indice), []);
});

test('alla rotonda: niente tinte nell\'isola né di traverso; sull\'anello solo fra un braccio e l\'altro, dentro l\'asfalto', () => {
  // Un anello di 14 m, a senso unico antiorario, spezzato ai bracci; quattro bracci a doppio senso.
  const R = 14;
  const arco = (a0, a1) => {
    const g = [];
    for (let j = 0; j <= 8; j++) {
      const a = a0 + ((a1 - a0) * j) / 8;
      g.push(+(R * Math.cos(a)).toFixed(9), +(R * Math.sin(a)).toFixed(9));
    }
    return g;
  };
  const q = Math.PI / 2;
  const indice = indiceDi([
    { id: 10, hw: 'tertiary', junction: 'roundabout', g: arco(-q, 0) },
    { id: 11, hw: 'tertiary', junction: 'roundabout', g: arco(0, q) },
    { id: 12, hw: 'tertiary', junction: 'roundabout', g: arco(q, 2 * q) },
    { id: 13, hw: 'tertiary', junction: 'roundabout', g: arco(2 * q, 3 * q) },
    { id: 1, hw: 'tertiary', g: [0, -300, 0, -R] },
    { id: 2, hw: 'tertiary', g: [R, 0, 300, 0] },
    { id: 3, hw: 'tertiary', g: [0, R, 0, 300] },
    { id: 4, hw: 'tertiary', g: [-R, 0, -300, 0] },
  ]);
  // TomTom: da sud a nord dritto attraverso l'isola, da est a ovest lo
  // stesso; e un giro dell'anello più largo di otto metri.
  const giro = [];
  for (let j = 0; j <= 40; j++) {
    const a = -q + (j * 3 * q) / 40;
    giro.push([(R + 8) * Math.cos(a), (R + 8) * Math.sin(a)]);
  }
  const linee = [
    { punti: tomtom([[0, -250], [0, 250]], [3, 0], 1), livello: 2 },
    { punti: tomtom([[250, 0], [-250, 0]], [0, -4], 2), livello: 1 },
    { punti: tomtom([[0, -120], ...giro, [-120, 0]], [0, 0], 3), livello: 3 },
  ];
  const tinte = trafficoSulleVie(linee, indice);
  assert.ok(tinte.length > 0);
  dentroLAsfalto(indice, tinte);
  for (const t of tinte) {
    const v = indice.strade.find((w) => w.id === t.via);
    for (const p of t.punti) {
      const r = Math.hypot(p[0], p[1]);
      // Mai nell'isola (l'anello va da R - mezza a R + mezza).
      assert.ok(r > R - mezzaVia(v) + t.largo / 2 - 0.01 || !v.anello, `nell'isola: ${p.map((c) => c.toFixed(1))}`);
      if (!v.anello) assert.ok(r > R + mezzaVia(indice.strade[0]) + 0.9, `un braccio entra nell'anello: ${p.map((c) => c.toFixed(1))} (r = ${r.toFixed(2)})`);
    }
  }
  // Sull'anello: le tinte del giro, e solo quelle (in coda ferma).
  const sullAnello = tinte.filter((t) => indice.strade.find((w) => w.id === t.via).anello);
  assert.ok(sullAnello.length >= 2, `il giro sull'anello (${sullAnello.length})`);
  assert.ok(sullAnello.every((t) => t.code.every(([, , l]) => l === 3)), "sull'anello solo il giro, non le linee che tagliano l'isola");
});

test('dove passa il percorso il suo senso non ha la tinta (lo dice la fascia), l\'altro sì', () => {
  const indice = indiceDi([{ id: 7, hw: 'secondary', g: [-300, 0, 300, 0] }]);
  // Il percorso va verso est, da -100 a 100, sulla corsia di destra.
  const punti = [];
  for (let x = -100; x <= 100; x += 2) punti.push([x, -1.6]);
  const percorso = trattiDelPercorso(punti, punti.map(() => 0), indice);
  assert.deepEqual([...percorso.keys()], ['7:1']);
  const linee = [
    { punti: tomtom([[-250, 0], [250, 0]], [0, -5], 1), livello: 2 },
    { punti: tomtom([[250, 0], [-250, 0]], [0, 5], 2), livello: 2 },
  ];
  const tinte = trafficoSulleVie(linee, indice, { percorso });
  const est = tinte.filter((t) => t.av);
  const ovest = tinte.filter((t) => !t.av);
  assert.equal(ovest.length, 1, "l'altro senso c'è, intero");
  assert.ok(ovest[0].punti.some(([x]) => Math.abs(x) < 50));
  // Verso est solo fuori dal tratto del percorso.
  for (const t of est) for (const [x] of t.punti) assert.ok(x < -100 || x > 100, `sotto la fascia (x = ${x.toFixed(1)})`);
  assert.equal(est.length, 2);
});

test('la linea di TomTom che passa fra due strade parallele resta sulla sua, non salta', () => {
  // Due strade a doppio senso a 16 m l'una dall'altra; la linea sta a 6 m
  // dalla prima (fra le due), a tratti più vicina alla seconda col rumore.
  const indice = indiceDi([
    { id: 1, hw: 'residential', g: [-300, 0, 300, 0] },
    { id: 2, hw: 'residential', g: [-300, 16, 300, 16] },
  ]);
  const p = lineaSulleVie(tomtom([[-250, 0], [250, 0]], [0, 6.5], 4), indice);
  assert.equal(p.length, 1, JSON.stringify(p));
  assert.equal(indice.strade[p[0].i].id, 1);
});

test("il traffico dal vivo lungo il percorso lo colora come una coda («bloccato nel traffico ma la linea è verde»)", async () => {
  const { Linea } = await import('../src/percorso.js');
  // Il percorso verso est per un chilometro, poi a nord.
  const linea = new Linea([0, 0, 1000, 0, 1000, 500]);
  const linee = [
    // La coda del suo senso, spostata di sei metri come TomTom, da 200 a 450.
    { punti: tomtom([[200, 0], [450, 0]], [0, 6], 1), livello: 2 },
    // L'altro senso della stessa strada: non è la coda del percorso.
    { punti: tomtom([[800, 0], [600, 0]], [0, 4], 2), livello: 2 },
    // Una strada che lo incrocia di traverso, in coda: nemmeno.
    { punti: tomtom([[700, -200], [700, 200]], [0, 0], 3), livello: 2 },
    // E sulla svolta verso nord, rallentato.
    { punti: tomtom([[1000, 100], [1000, 300]], [-5, 0], 4), livello: 1 },
  ];
  const flusso = codeLungoIlPercorso(linea, linee, 0, 1500);
  assert.equal(flusso.length, 2, JSON.stringify(flusso));
  const [a, b] = flusso.sort((p, q) => p[0] - q[0]);
  assert.ok(Math.abs(a[0] - 200) < 6 && Math.abs(a[1] - 450) < 6 && a[2] === 2, JSON.stringify(a));
  assert.ok(Math.abs(b[0] - 1100) < 6 && Math.abs(b[1] - 1300) < 6 && b[2] === 1, JSON.stringify(b));
  // Le code del calcolo restano; dove si sovrappongono vince la più grave.
  const code = uniscIlFlusso([[400, 500, 3], [1150, 1200, 0]], flusso);
  assert.deepEqual(
    code.map(([p, q, l]) => [Math.round(p), Math.round(q), l]),
    [
      [Math.round(a[0]), 400, 2],
      [400, 500, 3],
      [Math.round(b[0]), Math.round(b[1]), 1],
    ],
  );
  // Senza flusso, le code del calcolo come sono.
  const sole = [[10, 20, 1]];
  assert.equal(uniscIlFlusso(sole, []), sole);
});
