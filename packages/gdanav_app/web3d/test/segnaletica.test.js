// La segnaletica della vista «Corsie» (`segnaletica.js`) e la tessera con
// le corsie, su strade inventate: nessun posto vero.
import assert from 'node:assert/strict';
import test from 'node:test';
import { bordiCorsie, normalizza, preparaCorsie } from '../src/corsie.js';
import { Costruttore } from '../src/costruttore.js';
import { latDaMerc, lonDaMerc, sistemaTessera } from '../src/geo.js';
import { ALTO_MARCIAPIEDE, ANGOLO, CORDOLO_M, GUARDRAIL, JERSEY, SOPRA_GALLERIA_CORSIE, allineaICapi, angoloMarciapiede, rastrematureDeiCapi, lineaRicca, MARCIAPIEDI, RIGHE, SCIVOLO, costruisciSegnaletica, formaFreccia, semplificaPezzo, sopraAsfalto, togli, trattini } from '../src/segnaletica.js';
import { costruisciTessera, infittisci, sfoltisciQuote } from '../src/tessera.js';
import { cavalcavia, strato } from './finte.js';

test('il tratteggio: dall’inizio della via, senza i buchi degli incroci', () => {
  assert.deepEqual(trattini(30, 3, 3), [
    [0, 3],
    [6, 9],
    [12, 15],
    [18, 21],
    [24, 27],
  ]);
  assert.deepEqual(trattini(30, 3, 3, [[5, 13]]), [
    [0, 3],
    [13, 15],
    [18, 21],
    [24, 27],
  ]);
  assert.deepEqual(togli([[0, 10]], [[2, 3], [9, 12]]), [
    [0, 2],
    [3, 9],
  ]);
});

/** I punti dei triangoli di una freccia, `[u, v]`. */
const punti = (tri) => tri.flat();

test('le frecce dipinte: dritta, a destra, a sinistra, insieme', () => {
  const L = 6;
  const W = 1.5;
  const dritta = punti(formaFreccia(['through'], L, W));
  assert.ok(dritta.length > 0);
  for (const [u, v] of dritta) {
    assert.ok(Math.abs(u) <= W / 2 + 1e-9 && v >= -1e-9 && v <= L + 1e-9, `${u},${v}`);
  }
  assert.ok(Math.max(...dritta.map(([, v]) => v)) > L * 0.9, 'la punta in avanti');
  const destra = punti(formaFreccia(['right'], L, W));
  assert.ok(Math.max(...destra.map(([u]) => u)) > W * 0.6, 'la punta a destra');
  assert.ok(Math.min(...destra.map(([u]) => u)) > -W * 0.2);
  const sinistra = punti(formaFreccia(['left'], L, W));
  assert.ok(Math.min(...sinistra.map(([u]) => u)) < -W * 0.6, 'la punta a sinistra');
  const insieme = formaFreccia(['left', 'through'], L, W);
  assert.equal(insieme.length, formaFreccia(['left'], L, W).length + formaFreccia(['through'], L, W).length);
  const sbieco = punti(formaFreccia(['slight_right'], L, W));
  assert.ok(Math.max(...sbieco.map(([u]) => u)) > 0.3 && Math.max(...sbieco.map(([u]) => u)) < W, 'di sbieco, non di traverso');
  assert.deepEqual(formaFreccia([], L, W), []);
});

/** Una via inventata già nei metri della tessera, a terra. */
function via(s, xy) {
  const v = normalizza({ ...s, g: xy.flat() });
  v.xy = xy;
  v.xyVia = xy;
  v.h = xy.map(() => 0);
  return v;
}

test('una strada a due sensi: asfalto largo quanto le corsie, bordi, mezzeria, strisce', () => {
  // Il nodo delle strisce è un nodo della via, come in OpenStreetMap.
  const v = via({ id: 1, hw: 'tertiary', lanes: '2' }, [
    [-200, 0],
    [0, 0],
    [200, 0],
  ]);
  const sg = costruisciSegnaletica({ strade: [v], nodi: [{ highway: 'crossing', xy: [0, 0] }], meta: 1000 });
  const ys = sg.asfalto.p.filter((_, i) => i % 3 === 1);
  // Due corsie da 3,25 e mezzo metro di banchina: ± 3,6 m.
  assert.ok(Math.abs(Math.max(...ys) - 3.6) < 0.01 && Math.abs(Math.min(...ys) + 3.6) < 0.01, `${Math.min(...ys)}..${Math.max(...ys)}`);
  assert.equal(sg.righe.get('continua'), 3, 'due bordi e la mezzeria');
  assert.equal(sg.righe.get('tratteggiata') ?? 0, 0);
  // Le strisce pedonali: rettangoli lungo la strada, attorno al nodo.
  const zebra = [];
  const p = sg.vernice.p;
  for (let i = 0; i < p.length; i += 3) if (Math.abs(p[i]) <= 1.6) zebra.push(p[i + 1]);
  assert.ok(Math.max(...zebra) > 2.5 && Math.min(...zebra) < -2.5, 'da un bordo all’altro');
  assert.equal(sg.segnali.triangoli, 0, 'niente semafori');
});

test('in autostrada: le righe fra le corsie tratteggiate, larghe dove la corsia esce', () => {
  const dritta = via({ id: 1, hw: 'motorway', lanes: '3' }, [
    [-300, 0],
    [0, 0],
  ]);
  const sg = costruisciSegnaletica({ strade: [dritta], meta: 1000 });
  // Due righe fra tre corsie, a 4,5 m ogni 12: 25 trattini l'una.
  assert.equal(sg.righe.get('tratteggiata'), 50);
  const uscita = via({ id: 2, hw: 'motorway', lanes: '4', 'turn:lanes': '|||slight_right' }, [
    [-120, 0],
    [0, 0],
  ]);
  const sg2 = costruisciSegnaletica({ strade: [uscita], meta: 1000 });
  // La riga larga di decelerazione, fra la terza e la quarta corsia.
  const larga = [];
  const p = sg2.vernice.p;
  for (let i = 0; i < p.length; i += 9) larga.push(p[i + 1]);
  const o = 7.5 - 3 * 3.75;
  assert.ok(
    larga.some((y) => Math.abs(y - (o + RIGHE.decelerazione / 2)) < 0.01),
    'la riga di decelerazione è larga mezzo metro',
  );
  // E la freccia sulla corsia che esce: vernice a destra della terza riga.
  let frecce = 0;
  for (let i = 0; i < p.length; i += 3) if (p[i + 1] < o - 0.5 && p[i + 1] > o - 3.5 && p[i] > -110 && p[i] < -10) frecce++;
  assert.ok(frecce > 0, 'la freccia di sbieco sulla quarta corsia');
});

test('un semaforo: la linea d’arresto, le strisce e il palo con le luci', () => {
  const a = via({ id: 1, hw: 'secondary', lanes: '2' }, [
    [-150, 0],
    [0, 0],
  ]);
  const b = via({ id: 2, hw: 'secondary', lanes: '2' }, [
    [0, 0],
    [150, 0],
  ]);
  const c = via({ id: 3, hw: 'residential' }, [
    [0, 0],
    [0, 120],
  ]);
  const sg = costruisciSegnaletica({ strade: [a, b, c], nodi: [{ highway: 'traffic_signals', xy: [0, 0] }], meta: 1000 });
  assert.ok(sg.segnali.triangoli >= 3 * 10, 'tre pali, uno per chi arriva');
  // Il bordo sinistro di [a] si apre dove arriva la strada da nord.
  const bordo = [];
  const p = sg.vernice.p;
  for (let i = 0; i < p.length; i += 3) if (p[i + 1] > 3.3 && p[i + 1] < 3.5) bordo.push(p[i]);
  assert.ok(!bordo.some((x) => Math.abs(x) < 2), 'niente bordo davanti alla strada che arriva');
  // Chi arriva da ovest (sulla sua corsia, y fra 0 e -3,25): prima la linea
  // d'arresto, poi le strisce, e niente vernice sulla strada che incrocia.
  const corsia = [];
  for (let i = 0; i < p.length; i += 3) if (p[i + 1] < -0.3 && p[i + 1] > -3) corsia.push(p[i]);
  const qui = (a, b) => corsia.some((x) => x > a && x < b);
  // La strada da nord è larga 3,35 per parte, quella di là 3,6: le strisce da -7,4 a -4,4.
  // La linea d'arresto va da un bordo all'altro delle corsie di chi arriva:
  // il suo angolo a destra sta a 3,15 m (le righe del bordo a 3,05 e 3,25).
  const arresto = [];
  for (let i = 0; i < p.length; i += 3) if (Math.abs(p[i + 1] + 3.15) < 0.01) arresto.push(p[i]);
  assert.ok(arresto.length && arresto.every((x) => x > -9 && x < -8.3), `la linea d’arresto ${arresto}`);
  assert.ok(qui(-7.4, -4.4), 'le strisce');
  assert.ok(!qui(-4.2, -0.5), 'niente strisce dentro l’incrocio');
  assert.ok(!qui(-8.2, -7.5), 'fra la linea e le strisce un metro di asfalto');
  assert.equal(sg.semafori.length, 4, 'un segno per incrocio (x, y, cima, quota della strada)');
});

/** Da metri della tessera z/x/y a `[lon, lat]`. */
function geo(z, x, y) {
  const sys = sistemaTessera(z, x, y);
  return (mx, my) => [lonDaMerc(sys.mx + mx * sys.s), latDaMerc(sys.my - my * sys.s)];
}

test('a un incrocio largo il semaforo è a sbraccio, con la lanterna sopra le corsie', () => {
  // Due corsie per chi arriva da ovest, e una strada larga da attraversare.
  const a = via({ id: 1, hw: 'primary', lanes: '4' }, [
    [-150, 0],
    [0, 0],
  ]);
  const b = via({ id: 2, hw: 'primary', lanes: '4' }, [
    [0, 0],
    [150, 0],
  ]);
  const c = via({ id: 3, hw: 'primary', lanes: '4' }, [
    [0, -150],
    [0, 0],
  ]);
  const d = via({ id: 4, hw: 'primary', lanes: '4' }, [
    [0, 0],
    [0, 150],
  ]);
  const largo = costruisciSegnaletica({ strade: [a, b, c, d], nodi: [{ highway: 'traffic_signals', xy: [0, 0] }], meta: 1000 });
  const p = largo.segnali.p;
  let alto = 0;
  let sopraCorsie = false;
  for (let i = 0; i < p.length; i += 3) {
    alto = Math.max(alto, p[i + 2]);
    // Sopra le due corsie di chi arriva da ovest (y fra -6,5 e 0), prima dell'incrocio, in alto.
    if (p[i] < -5 && p[i] > -30 && p[i + 1] < -1 && p[i + 1] > -6 && p[i + 2] > 5) sopraCorsie = true;
  }
  assert.ok(alto > 6, `il palo a sbraccio è alto (${alto})`);
  assert.ok(sopraCorsie, 'la lanterna appesa sopra le corsie');
  // Una via stretta: il palo da tre metri, la lanterna in cima.
  const s1 = via({ id: 5, hw: 'residential' }, [
    [-100, 0],
    [0, 0],
    [100, 0],
  ]);
  const s2 = via({ id: 6, hw: 'residential' }, [
    [0, 0],
    [0, 100],
  ]);
  const stretto = costruisciSegnaletica({ strade: [s1, s2], nodi: [{ highway: 'traffic_signals', xy: [0, 0] }], meta: 1000 });
  const zs = stretto.segnali.p.filter((_, i) => i % 3 === 2);
  assert.ok(Math.max(...zs) < 4.5 && Math.max(...zs) > 3, `palo normale (${Math.max(...zs)})`);
  // Le lenti spente: nessun colore acceso nei colori del semaforo.
  for (let i = 0; i < stretto.segnali.c.length; i += 3) {
    const [r, g, bb] = stretto.segnali.c.slice(i, i + 3);
    assert.ok(!(r > 150 && g < 100) && !(g > 150 && r < 100), 'niente rosso né verde acceso');
  }
});

test('la tessera con le corsie: le geometrie in più, i nastri coperti spenti; senza, com’era', () => {
  const X = 8605;
  const Y = 5860;
  const ll = geo(14, X, Y);
  const dati = {
    v: 1,
    strade: [
      { id: 1, hw: 'motorway', lanes: '3', 'turn:lanes': '||slight_right', g: [...ll(-800, 0), ...ll(0, 0)] },
      { id: 2, hw: 'motorway', lanes: '2', g: [...ll(0, 0), ...ll(800, 0)] },
      { id: 3, hw: 'motorway_link', g: [...ll(0, 0), ...ll(300, -80)] },
      // La strada del cavalcavia c'è anche nei dati (senza corsie), sul ponte.
      { id: 4, hw: 'service', bridge: 'yes', layer: '1', g: [...ll(0, -900), ...ll(0, 900)] },
    ],
    nodi: [],
  };
  const senza = costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': cavalcavia() } });
  assert.equal(senza.corsie, null);
  const con = costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': cavalcavia() }, datiCorsie: preparaCorsie(dati) });
  assert.ok(con.corsie.asfalto.indici.length > 0 && con.corsie.vernice.indici.length > 0);
  assert.ok(con.strade.motorway.indici.length < senza.strade.motorway.indici.length / 4, 'il nastro dell’autostrada sotto le corsie non c’è più');
  assert.deepEqual(Object.keys(con.strade).sort(), Object.keys(senza.strade).sort());
  assert.ok(con.conti.triangoli > senza.conti.triangoli);
});

test('gli alberi della vista «Corsie»: solo quelli veri, mai sull’asfalto', () => {
  const X = 8605;
  const Y = 5860;
  const ll = geo(14, X, Y);
  const strade = [{ id: 1, hw: 'motorway', lanes: '3', g: [...ll(-800, 0), ...ll(800, 0)] }];
  const base = preparaCorsie({ v: 1, strade });
  const con = preparaCorsie({
    v: 1,
    strade,
    // Un albero nel prato, uno in mezzo all'autostrada (un nodo messo male), e un filare di 80 m.
    alberi: [ll(300, 300), ll(100, 0)],
    filari: [{ id: 9, g: [...ll(-400, 200), ...ll(-320, 200)] }],
  });
  assert.equal(con.alberi.length, 2);
  assert.equal(con.filari.length, 1);
  const prima = costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': cavalcavia() }, datiCorsie: base, vistaCorsie: true });
  const dopo = costruisciTessera({ z: 14, x: X, y: Y, livelli: { '0,0': cavalcavia() }, datiCorsie: con, vistaCorsie: true });
  // L'albero nel prato e gli 11 del filare (uno ogni otto metri, i due capi compresi); quello sull'autostrada no.
  assert.equal(dopo.conti.alberi - prima.conti.alberi, 12);
});

// ── Dove non va il marciapiede ─────────────────────────────────────────
// «Guarda questo incrocio, i marciapiedi in mezzo alla strada.»

/** La linea da [a] a [b] con un punto ogni [passo] metri (così il marciapiede ha i vertici anche in mezzo). */
const fitta = (a, b, passo = 2) => {
  const n = Math.round(Math.hypot(b[0] - a[0], b[1] - a[1]) / passo);
  return Array.from({ length: n + 1 }, (_, k) => [a[0] + ((b[0] - a[0]) * k) / n, a[1] + ((b[1] - a[1]) * k) / n]);
};

/** I punti `[x, y]` del marciapiede (il piano in cima, senza il cordolo). */
function marciapiede(sg) {
  const p = sg.marciapiedi.p;
  const out = [];
  for (let i = 0; i < p.length; i += 3) if (p[i + 2] > ALTO_MARCIAPIEDE + 0.1) out.push([p[i], p[i + 1]]);
  return out;
}

test('una via di città ha il marciapiede dai due lati, per tutta la via', () => {
  const v = via({ id: 1, hw: 'residential' }, [
    [-100, 0],
    [100, 0],
  ]);
  const m = marciapiede(costruisciSegnaletica({ strade: [v], meta: 1000 }));
  assert.ok(m.some(([, y]) => y > 3) && m.some(([, y]) => y < -3), 'dai due lati');
  assert.ok(Math.min(...m.map(([x]) => x)) < -99 && Math.max(...m.map(([x]) => x)) > 99, 'da un capo all’altro');
});

test('due carreggiate divise: il marciapiede solo fuori, niente nello spartitraffico', () => {
  // Due sensi unici a due corsie (3,25 m e mezzo metro di banchina: 3,6 m
  // per parte), coi bordi interni a tre metri: lo spartitraffico.
  const nord = via({ id: 1, hw: 'primary', lanes: '2', oneway: 'yes' }, fitta([-200, 5.1], [200, 5.1], 10));
  const sud = via({ id: 2, hw: 'primary', lanes: '2', oneway: 'yes' }, fitta([200, -5.1], [-200, -5.1], 10));
  const m = marciapiede(costruisciSegnaletica({ strade: [nord, sud], meta: 1000 }));
  assert.ok(m.length > 0);
  assert.ok(!m.some(([, y]) => Math.abs(y) < 8.7 - 0.01), 'niente fra le due carreggiate');
  assert.ok(m.some(([, y]) => y > 8.7) && m.some(([, y]) => y < -8.7), 'fuori sì, dai due lati');
});

test('due vie che si incrociano senza un nodo in comune: nessun marciapiede sull’asfalto dell’altra', () => {
  const a = via({ id: 1, hw: 'secondary', lanes: '2' }, fitta([-150, 0], [150, 0]));
  const b = via({ id: 2, hw: 'residential' }, fitta([0, -150], [0, 150]).map(([x, y]) => [x, y + 1]));
  const sg = costruisciSegnaletica({ strade: [a, b], meta: 1000 });
  const m = marciapiede(sg);
  // L'asfalto di [a]: |y| < 3,6; quello di [b]: |x| < 3,35.
  assert.ok(!m.some(([x, y]) => Math.abs(y) < 3.6 - 0.05 && Math.abs(x) < 120), 'niente sull’asfalto di a');
  assert.ok(!m.some(([x, y]) => Math.abs(x) < 3.35 - 0.05 && Math.abs(y) < 120), 'niente sull’asfalto di b');
  // Ma lontano dall'incrocio c'è, per tutte e due.
  assert.ok(m.some(([x, y]) => x > 50 && y > 3.6));
  assert.ok(m.some(([x, y]) => y > 50 && x > 3.35));
});

test('niente marciapiede sulle rampe, né sui pezzi corti a senso unico dentro l’incrocio', () => {
  const rampa = via({ id: 1, hw: 'primary_link', oneway: 'yes' }, [
    [-100, 0],
    [100, 0],
  ]);
  assert.equal(costruisciSegnaletica({ strade: [rampa], meta: 1000 }).marciapiedi.triangoli, 0);
  // Una svolta a destra di trentacinque metri, a senso unico, fra due vie: dentro l'incrocio.
  const a = via({ id: 2, hw: 'secondary', lanes: '2' }, [
    [-200, 0],
    [0, 0],
  ]);
  const b = via({ id: 3, hw: 'secondary', lanes: '2' }, [
    [25, -25],
    [25, -200],
  ]);
  const svolta = via({ id: 4, hw: 'secondary', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [15, -8],
    [25, -25],
  ]);
  const sg = costruisciSegnaletica({ strade: [a, b, svolta], meta: 1000 });
  const m = marciapiede(sg);
  assert.ok(!m.some(([x, y]) => x > 2 && x < 18 && y < -2 && y > -24), 'niente marciapiede lungo la svolta');
  // Lo stesso senso unico lungo, una via vera: il marciapiede ce l'ha.
  const lungo = via({ id: 5, hw: 'secondary', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [0, -300],
  ]);
  assert.ok(costruisciSegnaletica({ strade: [a, lungo], meta: 1000 }).marciapiedi.triangoli > 0);
});

// ── Come si vede il marciapiede ────────────────────────────────────────
// «Non si capisce che sono marciapiedi.»

/** I triangoli del piano in cima ai marciapiedi (non le facce del cordolo): `[[x, y, z] × 3]`. */
function pianiMarciapiede(sg) {
  const { p, n, i } = sg.marciapiedi;
  const out = [];
  for (let t = 0; t < i.length; t += 3) {
    const v = [i[t], i[t + 1], i[t + 2]];
    if (v.some((k) => n[3 * k + 2] < 0.9)) continue;
    out.push(v.map((k) => [p[3 * k], p[3 * k + 1], p[3 * k + 2]]));
  }
  return out;
}

/** Se il punto (x, y) sta sotto uno dei triangoli [tri] (visti dall'alto). */
function sotto(tri, x, y) {
  return tri.some(([a, b, c]) => {
    const s1 = (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]);
    const s2 = (c[0] - b[0]) * (y - b[1]) - (c[1] - b[1]) * (x - b[0]);
    const s3 = (a[0] - c[0]) * (y - c[1]) - (a[1] - c[1]) * (x - c[0]);
    return (s1 >= 0 && s2 >= 0 && s3 >= 0) || (s1 <= 0 && s2 <= 0 && s3 <= 0);
  });
}

/** L'incrocio di due vie di quartiere in un nodo, e mezza larghezza dell'asfalto. */
function incrocio() {
  const a = via({ id: 1, hw: 'residential' }, fitta([-120, 0], [120, 0], 4));
  const b = via({ id: 2, hw: 'residential' }, fitta([0, -120], [0, 120], 4));
  return { a, b, m: bordiCorsie(a).sinistra + a.margini[0] };
}

test('all’incrocio gli angoli sono tondi: il marciapiede gira da una via all’altra, senza buchi', () => {
  const { a, b, m } = incrocio();
  const sg = costruisciSegnaletica({ strade: [a, b], meta: 1000 });
  const piani = pianiMarciapiede(sg);
  const w = MARCIAPIEDI.residential;
  const R = w + ANGOLO.raggio;
  for (const [sx, sy] of [
    [1, 1],
    [-1, 1],
    [-1, -1],
    [1, -1],
  ]) {
    // Lungo le due vie, fin dove comincia la curva, e intorno alla curva.
    for (let d = m + R + 0.2; d < 60; d += 2) {
      assert.ok(sotto(piani, sx * d, sy * (m + w / 2)), `lungo a, ${sx},${sy} a ${d}`);
      assert.ok(sotto(piani, sx * (m + w / 2), sy * d), `lungo b, ${sx},${sy} a ${d}`);
    }
    // Il centro della curva è a (m + R, m + R): il mezzo del marciapiede a R - w/2 da lì.
    for (const ang of [0.15, 0.5, 0.85]) {
      const t = (Math.PI / 2) * ang;
      const x = m + R - Math.cos(t) * (R - w / 2);
      const y = m + R - Math.sin(t) * (R - w / 2);
      assert.ok(sotto(piani, sx * x, sy * y), `sulla curva ${sx},${sy} ${ang}`);
    }
    // Lo spigolo vero, fra la curva e l'asfalto: asfalto, non marciapiede.
    const spigolo = m + 0.4;
    assert.ok(!sotto(piani, sx * spigolo, sy * spigolo), `niente marciapiede nello spigolo ${sx},${sy}`);
    assert.ok(sotto(triangoliDi(sg.asfalto), sx * spigolo, sy * spigolo), `l’asfalto riempie lo spigolo ${sx},${sy}`);
  }
  // Mai sull'asfalto delle due vie.
  for (const tri of piani) {
    const cx = (tri[0][0] + tri[1][0] + tri[2][0]) / 3;
    const cy = (tri[0][1] + tri[1][1] + tri[2][1]) / 3;
    assert.ok(Math.abs(cx) > m - 0.01 && Math.abs(cy) > m - 0.01, `sull’asfalto: ${cx},${cy}`);
  }
});

/** I triangoli di un costruttore, visti dall'alto. */
function triangoliDi(c) {
  const out = [];
  for (let t = 0; t < c.i.length; t += 3) out.push([c.i[t], c.i[t + 1], c.i[t + 2]].map((k) => [c.p[3 * k], c.p[3 * k + 1], c.p[3 * k + 2]]));
  return out;
}

test('l’angolo tondo non si fa dove passa un’altra via (la svolta a destra che taglia l’angolo)', () => {
  const { a, b, m } = incrocio();
  // La svolta da a (verso est) a b (verso sud), corta e a senso unico: dentro l'incrocio.
  const svolta = via({ id: 3, hw: 'residential', oneway: 'yes' }, fitta([14, 0], [0, -14], 2));
  a.xy = a.xyVia = [...fitta([-120, 0], [0, 0], 4), ...fitta([0, 0], [14, 0], 2).slice(1), ...fitta([14, 0], [120, 0], 4).slice(1)];
  a.h = a.xy.map(() => 0);
  b.xy = b.xyVia = [...fitta([0, -120], [0, -14], 4), ...fitta([0, -14], [0, 0], 2).slice(1), ...fitta([0, 0], [0, 120], 4).slice(1)];
  b.h = b.xy.map(() => 0);
  const sg = costruisciSegnaletica({ strade: [a, b, svolta], meta: 1000 });
  const piani = pianiMarciapiede(sg);
  const mezza = bordiCorsie(svolta).sinistra + svolta.margini[0];
  const sv = svolta.xy;
  for (const tri of piani) {
    const cx = (tri[0][0] + tri[1][0] + tri[2][0]) / 3;
    const cy = (tri[0][1] + tri[1][1] + tri[2][1]) / 3;
    for (let k = 1; k < sv.length; k++) {
      const [p, q] = [sv[k - 1], sv[k]];
      const dx = q[0] - p[0];
      const dy = q[1] - p[1];
      const t = Math.max(0, Math.min(1, ((cx - p[0]) * dx + (cy - p[1]) * dy) / (dx * dx + dy * dy)));
      assert.ok(Math.hypot(cx - p[0] - dx * t, cy - p[1] - dy * t) > mezza - 0.05, `marciapiede sulla svolta: ${cx},${cy}`);
    }
  }
  // Quell'angolo non c'è; gli altri tre restano tondi.
  const R = MARCIAPIEDI.residential + ANGOLO.raggio;
  const x = m + R - Math.cos(Math.PI / 4) * (R - 0.9);
  assert.ok(!sotto(piani, x, -x), 'niente curva sulla svolta');
  assert.ok(sotto(piani, x, x) && sotto(piani, -x, x) && sotto(piani, -x, -x));
});

test('l’arco dell’angolo: tangente ai due cordoli, e niente se sotto passa un’altra via', () => {
  const { a, b, m } = incrocio();
  const strade = [a, b];
  for (const v of strade) v.sVia = v.xyVia.map((_, k) => k * 4);
  const ricche = strade.map((v) => lineaRicca(v.xy, v.h));
  const bordi = strade.map((v) => [bordiCorsie(v).sinistra + v.margini[0], bordiCorsie(v).destra - v.margini[1]]);
  const k = a.xy.findIndex(([x, y]) => x === 0 && y === 0);
  // Da a verso est a b verso nord: l'angolo a nord-est.
  const A = { i: 0, k, passo: 1 };
  const B = { i: 1, k, passo: 1 };
  const ang = angoloMarciapiede(A, B, strade, ricche, bordi, () => 0.2, null);
  assert.ok(ang);
  const R = MARCIAPIEDI.residential + ANGOLO.raggio;
  assert.ok(Math.abs(ang.a.sT - (120 + m + R)) < 1e-6 && Math.abs(ang.b.sT - (120 + m + R)) < 1e-6, 'i dritti finiscono dove comincia la curva');
  const [p0, pN] = [ang.punti[0], ang.punti[ang.punti.length - 1]];
  assert.ok(Math.hypot(p0.x - (m + R), p0.y - m) < 1e-6 && Math.hypot(pN.x - m, pN.y - (m + R)) < 1e-6);
  // Il marciapiede verso l'isolato (nord-est), e ai capi proprio come i dritti.
  assert.ok(Math.abs(p0.nx) < 1e-9 && Math.abs(p0.ny - 1) < 1e-9 && Math.abs(pN.nx - 1) < 1e-9 && Math.abs(pN.ny) < 1e-9);
  // Il cordolo sull'arco: a R dal centro (m + R, m + R).
  for (const q of ang.punti) assert.ok(Math.abs(Math.hypot(q.x - m - R, q.y - m - R) - R) < 0.02, `fuori dal cerchio: ${q.x},${q.y}`);
  // Un'altra via sotto l'arco: niente angolo.
  assert.equal(angoloMarciapiede(A, B, strade, ricche, bordi, () => 0.2, { sotto: () => ({ i: 9 }) }), null);
  // Due vie quasi dritte: niente angolo.
  assert.equal(angoloMarciapiede(A, { i: 0, k, passo: -1 }, strade, ricche, bordi, () => 0.2, null), null);
});

test('alle strisce pedonali il marciapiede scende: lo scivolo, senza il cordolo', () => {
  const v = via({ id: 1, hw: 'residential' }, fitta([-100, 0], [100, 0], 4));
  const sg = costruisciSegnaletica({ strade: [v], nodi: [{ highway: 'crossing', xy: [0, 0] }], meta: 1000 });
  const { p, n, t } = sg.marciapiedi;
  const z0 = 0.2;
  let bassi = 0;
  for (let k = 0; k < p.length / 3; k++) {
    if (n[3 * k + 2] < 0.9) continue;
    const x = p[3 * k];
    const z = p[3 * k + 2] - z0;
    if (Math.abs(x) <= SCIVOLO.mezzo + 1e-6) {
      assert.ok(Math.abs(z - SCIVOLO.alto) < 1e-6, `sulle strisce il marciapiede è basso: ${x} ${z}`);
      bassi++;
      // Il cordolo non c'è: la sua fascia (u < CORDOLO_M) comincia più in là.
      assert.ok(t[2 * k] >= CORDOLO_M);
    } else if (Math.abs(x) >= SCIVOLO.mezzo + SCIVOLO.rampa - 1e-6) assert.ok(Math.abs(z - ALTO_MARCIAPIEDE) < 1e-6, `fuori dalle strisce è alto: ${x} ${z}`);
  }
  assert.ok(bassi >= 4, 'lo scivolo dai due lati');
  // Lontano dalle strisce il cordolo comincia dal bordo della strada.
  assert.ok([...Array(p.length / 3).keys()].some((k) => n[3 * k + 2] > 0.9 && Math.abs(p[3 * k]) > 50 && t[2 * k] === 0));
});

test('il marciapiede di una via dritta: quattro vertici, con le uv e i colori di giorno e di notte', () => {
  const v = via({ id: 1, hw: 'residential' }, fitta([-100, 0], [100, 0], 2));
  const sg = costruisciSegnaletica({ strade: [v], meta: 1000 });
  // Due lati, ognuno il piano (2 triangoli) e la faccia del cordolo (2).
  assert.equal(sg.marciapiedi.triangoli, 8);
  const g = sg.marciapiedi.fatto();
  assert.equal(g.uv.length, (g.posizioni.length / 3) * 2);
  assert.equal(g.colori.length, g.posizioni.length);
  assert.equal(g.coloriNotte.length, g.posizioni.length);
  // La faccia del cordolo è più scura del piano.
  const c = sg.marciapiedi.c;
  const nn = sg.marciapiedi.n;
  const faccia = [...Array(nn.length / 3).keys()].find((k) => Math.abs(nn[3 * k + 2]) < 0.1);
  const piano = [...Array(nn.length / 3).keys()].find((k) => nn[3 * k + 2] > 0.9);
  assert.ok(c[3 * faccia] < c[3 * piano]);
});

test('semplificare un pezzo: sulle vie dritte restano i capi, in curva no, i fissi sempre', () => {
  const dritta = fitta([0, 0], [100, 0], 4).map(([x, y], k) => [x, y, 0, 0, 1, k * 4]);
  assert.equal(semplificaPezzo(dritta, 3, 5).length, 2);
  const fissi = new Set([dritta[10]]);
  assert.deepEqual(semplificaPezzo(dritta, 3, 5, 0.04, fissi), [dritta[0], dritta[10], dritta[dritta.length - 1]]);
  // Un arco di raggio 30: il cordolo a 3 m e il filo a 5 m restano entro 4 cm.
  const arco = Array.from({ length: 40 }, (_, k) => {
    const a = (k / 39) * (Math.PI / 2);
    return [30 * Math.cos(a), 30 * Math.sin(a), 0, -Math.cos(a), -Math.sin(a), 30 * a];
  });
  const pochi = semplificaPezzo(arco, 3, 5);
  assert.ok(pochi.length > 4 && pochi.length < arco.length);
});

/** Le strisce di sbieco della zebratura: i quadrilateri lunghi più di 80 cm di traverso. */
function zebrature(sg) {
  const p = sg.vernice.p;
  const out = [];
  for (let i = 0; i + 11 < p.length; i += 12) {
    const dy = p[i + 7] - p[i + 4];
    const dx = p[i + 6] - p[i + 3];
    if (Math.abs(dy) > 0.8 && Math.abs(dy) > Math.abs(dx) * 0.5) out.push([(p[i] + p[i + 6]) / 2, (p[i + 1] + p[i + 7]) / 2]);
  }
  return out;
}

test('la zebratura dove la carreggiata si divide: nel triangolo, mai sulle corsie', () => {
  const arriva = via({ id: 1, hw: 'motorway', lanes: '3', oneway: 'yes' }, [
    [-200, 0],
    [0, 0],
  ]);
  const dritta = via({ id: 2, hw: 'motorway', lanes: '2', oneway: 'yes' }, [
    [0, 0],
    [300, 0],
  ]);
  const esce = via({ id: 3, hw: 'motorway_link', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [300, -60],
  ]);
  const z = zebrature(costruisciSegnaletica({ strade: [arriva, dritta, esce], meta: 1000 }));
  assert.ok(z.length >= 3, `le strisce nel triangolo (${z.length})`);
  // Nei dati la rampa resta sovrapposta alla carreggiata per sessanta metri:
  // lì niente strisce, che andavano di traverso sulle corsie.
  const sovrapposta = via({ id: 3, hw: 'motorway_link', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [60, -3],
    [300, -60],
  ]);
  const z2 = zebrature(costruisciSegnaletica({ strade: [arriva, dritta, sovrapposta], meta: 1000 }));
  const sulleCorsie = z2.filter(([, y]) => y > -3.75);
  assert.deepEqual(sulleCorsie, [], `strisce sulle corsie: ${JSON.stringify(sulleCorsie)}`);
});

// ── La quota dell'asfalto lungo una via dritta ─────────────────────────
// «Il percorso diventa tratteggiato e la freccia cambia colore», su un
// rettilineo all'aperto: l'asfalto delle corsie stava sopra la strada vera.

/** La quota dei triangoli di [g] (posizioni e indici) nel punto [x, y]; null fuori. */
function quotaIn(g, x, y) {
  const P = g.posizioni;
  const I = g.indici;
  let meglio = null;
  for (let t = 0; t < I.length; t += 3) {
    const [a, b, c] = [I[t], I[t + 1], I[t + 2]].map((i) => [P[3 * i], P[3 * i + 1], P[3 * i + 2]]);
    const d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1]);
    if (Math.abs(d) < 1e-9) continue;
    const l1 = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / d;
    const l2 = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / d;
    const l3 = 1 - l1 - l2;
    if (l1 < -1e-6 || l2 < -1e-6 || l3 < -1e-6) continue;
    const z = l1 * a[2] + l2 * b[2] + l3 * c[2];
    meglio = meglio === null ? z : Math.max(meglio, z);
  }
  return meglio;
}

test('una via dritta con due punti lontani: l’asfalto sale col ponte, non da lontano', () => {
  // Un'autostrada inventata, da ovest a est, che più avanti passa su un
  // ponte (sopra una strada da nord a sud); la via con le corsie ha solo i
  // due capi fino al ponte, a più di settecento metri l'uno dall'altro.
  const X = 8605;
  const Y = 5860;
  const ll = geo(14, X, Y);
  const sys = sistemaTessera(14, X, Y);
  const px = (m) => 2048 + (m * 4096) / sys.lato;
  const livelli = {
    '0,0': {
      transportation: strato([
        { p: { class: 'motorway', oneway: 1 }, g: [[[0, 2048], [px(200), 2048]]] },
        { p: { class: 'motorway', oneway: 1, brunnel: 'bridge', layer: 1 }, g: [[[px(200), 2048], [px(260), 2048]]] },
        { p: { class: 'motorway', oneway: 1 }, g: [[[px(260), 2048], [4096, 2048]]] },
        { p: { class: 'secondary' }, g: [[[px(230), 0], [px(230), 4096]]] },
      ]),
    },
  };
  const dati = {
    v: 1,
    strade: [
      { id: 1, hw: 'motorway', lanes: '3', oneway: 'yes', g: [...ll(-520, 0), ...ll(200, 0)] },
      { id: 2, hw: 'motorway', lanes: '3', oneway: 'yes', bridge: 'yes', layer: '1', g: [...ll(200, 0), ...ll(260, 0)] },
      { id: 3, hw: 'motorway', lanes: '3', oneway: 'yes', g: [...ll(260, 0), ...ll(700, 0)] },
    ],
    nodi: [],
  };
  const t = costruisciTessera({ z: 14, x: X, y: Y, livelli, datiCorsie: preparaCorsie(dati), vistaCorsie: true });
  // La strada della mappa: a terra lontano dal ponte, in cima sul ponte.
  const strada = (m) => {
    let h = null;
    for (let i = 0; i < t.segmenti.length; i += 8) {
      const [ax, , az, bx, , bz] = t.segmenti.slice(i, i + 6);
      if (Math.abs(t.segmenti[i + 1]) > 1 || (m - ax) * (m - bx) > 0 || ax === bx) continue;
      h = Math.max(h ?? -1, az + ((bz - az) * (m - ax)) / (bx - ax));
    }
    return h;
  };
  assert.ok(strada(0) < 0.5 && strada(230) > 6, `la strada della mappa: ${strada(0)} a terra, ${strada(230)} sul ponte`);
  // L'asfalto delle corsie sta sulla strada: a terra fin dove lei è a terra,
  // e sul ponte in alto. Prima, a 200 m dal ponte, era già a più di due metri.
  for (const m of [-400, -200, -100, 0, 50, 120, 180, 230]) {
    const a = quotaIn(t.corsie.asfalto, m, -1);
    assert.ok(a !== null, `l'asfalto a ${m} m`);
    assert.ok(Math.abs(a - strada(m)) < 0.6, `a ${m} m l'asfalto è a ${a.toFixed(2)} m, la strada a ${strada(m).toFixed(2)} m`);
  }
});

test('la quota delle vie: i punti in più restano solo dove la quota non va dritta', () => {
  const { xy, nuovi } = infittisci(
    [
      [0, 0],
      [100, 0],
    ],
    10,
  );
  assert.equal(xy.length, 11);
  assert.deepEqual(nuovi, [false, ...Array(9).fill(true), false]);
  // A terra fino a 60 m, poi su al 10%: restano i capi e il piede della salita.
  const h = xy.map(([x]) => Math.max(0, (x - 60) * 0.1));
  const via = sfoltisciQuote(xy, h, nuovi);
  assert.deepEqual(
    via.xy.map(([x]) => x),
    [0, 60, 100],
  );
  assert.deepEqual(via.h, [h[0], h[6], h[10]]);
  // Tutta dritta: solo i capi.
  assert.equal(sfoltisciQuote(xy, xy.map(([x]) => x * 0.02), nuovi).xy.length, 2);
});

// ── Le strade sballate della vista «Corsie»: le regole, su strade inventate ──

test('la zebratura sta sull’asfalto: fra i due rami che si dividono c’è l’asfalto sotto le strisce', () => {
  const arriva = via({ id: 1, hw: 'motorway', lanes: '3', oneway: 'yes' }, [
    [-200, 0],
    [0, 0],
  ]);
  const dritta = via({ id: 2, hw: 'motorway', lanes: '2', oneway: 'yes' }, [
    [0, 0],
    [300, 0],
  ]);
  const esce = via({ id: 3, hw: 'motorway_link', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [300, -60],
  ]);
  const sg = costruisciSegnaletica({ strade: [arriva, dritta, esce], meta: 1000 });
  const z = zebrature(sg);
  assert.ok(z.length >= 3);
  const asfalto = triangoliDi(sg.asfalto);
  for (const [x, y] of z) assert.ok(sotto(asfalto, x, y), `una striscia sul prato: ${x.toFixed(1)},${y.toFixed(1)}`);
  // E sotto le strisce, non sopra: l'asfalto della zebratura sta sotto la vernice.
  const zv = Math.min(...sg.vernice.p.filter((_, k) => k % 3 === 2));
  const za = Math.max(...asfalto.flat().map((q) => q[2]));
  assert.ok(za < zv, `asfalto ${za} sotto la vernice ${zv}`);
});

test('una galleria passa sotto la strada a terra: il suo asfalto più in basso, mai alla stessa quota', () => {
  const sopra = () => 0.2;
  const strada = via({ id: 1, hw: 'primary' }, fitta([-100, 0], [100, 0], 4));
  const galleria = via({ id: 2, hw: 'primary', tunnel: 'yes', layer: '-1' }, fitta([0, -100], [0, 100], 4));
  assert.ok(galleria.galleria);
  assert.equal(sopraAsfalto(galleria, sopra), SOPRA_GALLERIA_CORSIE);
  assert.ok(sopraAsfalto(galleria, sopra) < sopraAsfalto(strada, sopra) - 0.05);
  const sg = costruisciSegnaletica({ strade: [strada, galleria], sopra, meta: 1000 });
  // L'asfalto della galleria (lontano dall'incrocio) sta sotto quello della strada.
  const tri = triangoliDi(sg.asfalto);
  const quota = (x, y) => Math.max(...tri.filter((t) => sotto([t], x, y)).map((t) => t[0][2]));
  assert.ok(quota(0, 50) < quota(50, 0) - 0.05, `${quota(0, 50)} / ${quota(50, 0)}`);
  // All'incrocio vince la strada di sopra.
  assert.ok(Math.abs(quota(0, 0) - 0.2) < 0.01);
});

test('l’angolo tondo non esce dall’asfalto dove una via curva subito dopo l’angolo', () => {
  // Una strada da ovest a est; un ramo a senso unico che se ne stacca a
  // trenta gradi e dopo otto metri piega ancora: le tangenti nei punti dove
  // comincia l'arco si incontravano fuori dalle due vie, e l'asfalto che
  // riempie l'angolo era un triangolo sul prato.
  const a = via({ id: 1, hw: 'primary' }, fitta([-120, 0], [120, 0], 4));
  const curva = [[0, 0]];
  let th = (-30 * Math.PI) / 180;
  for (let k = 1; k <= 40; k++) {
    if (k > 4 && k < 12) th -= (6 * Math.PI) / 180;
    curva.push([curva[k - 1][0] + Math.cos(th) * 2, curva[k - 1][1] + Math.sin(th) * 2]);
  }
  const b = via({ id: 2, hw: 'residential', oneway: 'yes' }, curva);
  const sg = costruisciSegnaletica({ strade: [a, b], meta: 1000 });
  for (const t of triangoliDi(sg.asfalto)) {
    const c = [(t[0][0] + t[1][0] + t[2][0]) / 3, (t[0][1] + t[1][1] + t[2][1]) / 3];
    const fuori = Math.min(...[a, b].map((v) => Math.min(...v.xy.map((q) => Math.hypot(q[0] - c[0], q[1] - c[1]))) - (bordiCorsie(v).sinistra + v.margini[0])));
    assert.ok(fuori < 2, `asfalto a ${fuori.toFixed(1)} m dalle vie: ${c[0].toFixed(1)},${c[1].toFixed(1)}`);
  }
});

test('il capo tondo di una via larga che sbocca su una stretta non sporge dall’altra parte', () => {
  // Una stretta da sud a nord; una larga (quattro corsie) da ovest che finisce sul suo mezzo.
  const stretta = via({ id: 1, hw: 'residential', oneway: 'yes', lanes: '1' }, fitta([0, -100], [0, 100], 4));
  const larga = via({ id: 2, hw: 'primary', lanes: '4' }, fitta([-100, 0], [0, 0], 4));
  const sg = costruisciSegnaletica({ strade: [stretta, larga], meta: 1000 });
  const mezzaStretta = bordiCorsie(stretta).sinistra + stretta.margini[0];
  for (const t of triangoliDi(sg.asfalto)) {
    for (const q of t) assert.ok(q[0] < mezzaStretta + 0.05, `oltre la stretta: ${q[0].toFixed(2)},${q[1].toFixed(2)}`);
  }
});

test('niente zebratura fra due rami che si aprono subito: lì c’è un’isola', () => {
  // Una strada che arriva e si divide in due rami a senso unico che si
  // allontanano a sessanta gradi l'uno dall'altro.
  const arriva = via({ id: 1, hw: 'primary', lanes: '2', oneway: 'yes' }, [
    [-200, 0],
    [0, 0],
  ]);
  const su = via({ id: 2, hw: 'primary', oneway: 'yes' }, [
    [0, 0],
    [150, 87],
  ]);
  const giu = via({ id: 3, hw: 'primary', oneway: 'yes' }, [
    [0, 0],
    [150, -87],
  ]);
  // (Le righe dei due rami, lunghe e di sbieco, non contano: solo quello che sta fra loro.)
  const fra = zebrature(costruisciSegnaletica({ strade: [arriva, su, giu], meta: 1000 })).filter(([x, y]) => x > 3 && Math.abs(Math.atan2(y, x)) < (20 * Math.PI) / 180);
  assert.deepEqual(fra, []);
});

/** Se il punto (x, y) sta sotto un triangolo dell'asfalto; con [quote] le restituisce tutte. */
function asfaltoSotto(sg, x, y) {
  const p = sg.asfalto.p;
  const ix = sg.asfalto.i;
  const out = [];
  for (let t = 0; t < ix.length; t += 3) {
    const [a, b, c] = [ix[t], ix[t + 1], ix[t + 2]].map((i) => [p[3 * i], p[3 * i + 1], p[3 * i + 2]]);
    const d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1]);
    if (Math.abs(d) < 1e-9) continue;
    const l1 = ((b[1] - c[1]) * (x - c[0]) + (c[0] - b[0]) * (y - c[1])) / d;
    const l2 = ((c[1] - a[1]) * (x - c[0]) + (a[0] - c[0]) * (y - c[1])) / d;
    if (l1 < -1e-9 || l2 < -1e-9 || 1 - l1 - l2 < -1e-9) continue;
    out.push(l1 * a[2] + l2 * b[2] + (1 - l1 - l2) * c[2]);
  }
  return out;
}

test('due vie che si continuano piegando: nessuna fessura nell’asfalto dalla parte di fuori', () => {
  // La prima arriva da ovest, la seconda riparte piegando di dodici gradi a
  // sinistra: a destra (fuori dalla piega) fra le due strisce resta uno spicchio.
  const g = (12 * Math.PI) / 180;
  const prima = via({ id: 1, hw: 'trunk', oneway: 'yes', lanes: '2' }, [
    [-120, 0],
    [0, 0],
  ]);
  const seconda = via({ id: 2, hw: 'trunk', oneway: 'yes', lanes: '2' }, [
    [0, 0],
    [120 * Math.cos(g), 120 * Math.sin(g)],
  ]);
  const sg = costruisciSegnaletica({ strade: [prima, seconda], meta: 1000 });
  const B = bordiCorsie(prima);
  const destra = B.destra - prima.margini[1];
  // Lungo la bisettrice dello spicchio, dal nodo fin quasi al bordo.
  const b = -Math.PI / 2 + g / 2;
  for (let d = 0.3; d < -destra - 0.3; d += 0.3) {
    assert.ok(asfaltoSotto(sg, Math.cos(b) * d, Math.sin(b) * d).length > 0, `a ${d.toFixed(1)} m dal nodo, fuori dalla piega, c'è l'asfalto`);
  }
});

test('il capo tondo di un ponte in piano non copre la rampa che da lì scende', () => {
  // Il ponte in piano a otto metri finisce in (0, 0); la via dopo scende del 6%.
  const ponte = via({ id: 1, hw: 'trunk', oneway: 'yes', lanes: '2', bridge: 'yes' }, [
    [-80, 0],
    [0, 0],
  ]);
  ponte.h = [8, 8];
  const discesa = via({ id: 2, hw: 'trunk', oneway: 'yes', lanes: '2' }, [
    [0, 0],
    [20, 2],
    [100, 4],
  ]);
  discesa.h = [8, 6.8, 2];
  const sg = costruisciSegnaletica({ strade: [ponte, discesa], meta: 1000 });
  // A tre metri dal nodo, sulla discesa: nessun asfalto più in alto del suo.
  for (const [x, y] of [
    [3, 0.3],
    [3, 2],
    [3, -2.5],
    [4, 0.4],
  ]) {
    const zz = asfaltoSotto(sg, x, y);
    assert.ok(zz.length > 0, `asfalto in ${x}, ${y}`);
    const sua = 8 - (1.2 * Math.hypot(x, y * 0)) / Math.hypot(20, 2);
    assert.ok(Math.max(...zz) - Math.min(...zz) < 0.06, `in ${x}, ${y} l'asfalto a una quota sola (${zz.map((z) => z.toFixed(2)).join(', ')}; la discesa a ${sua.toFixed(2)})`);
  }
});

test('la zebratura è un cuneo chiuso: strisce fitte da un bordo all’altro, e le due righe attorno', () => {
  const arriva = via({ id: 1, hw: 'motorway', lanes: '3', oneway: 'yes' }, [
    [-200, 0],
    [0, 0],
  ]);
  const dritta = via({ id: 2, hw: 'motorway', lanes: '2', oneway: 'yes' }, [
    [0, 0],
    [300, 0],
  ]);
  const esce = via({ id: 3, hw: 'motorway_link', lanes: '1', oneway: 'yes' }, [
    [0, 0],
    [300, -60],
  ]);
  const sg = costruisciSegnaletica({ strade: [arriva, dritta, esce], meta: 1000 });
  // I due bordi del cuneo: il destro delle corsie di chi va dritto (y fisso), il sinistro della rampa.
  const yDritta = bordiCorsie(dritta).destra;
  const sinistraRampa = bordiCorsie(esce).sinistra;
  const l = Math.hypot(300, 60);
  // Quanto sta a sinistra della linea della rampa il punto (x, y).
  const dallaRampa = (x, y) => (y * 300 + x * 60) / l;
  // Le strisce: i quadrilateri di sbieco. I loro due capi (in mezzo ai lati corti).
  const p = sg.vernice.p;
  const strisce = [];
  for (let i = 0; i + 11 < p.length; i += 12) {
    const dy = p[i + 7] - p[i + 4];
    const dx = p[i + 6] - p[i + 3];
    if (Math.abs(dy) > 0.8 && Math.abs(dy) > Math.abs(dx) * 0.5) strisce.push([[(p[i] + p[i + 3]) / 2, (p[i + 1] + p[i + 4]) / 2], [(p[i + 6] + p[i + 9]) / 2, (p[i + 7] + p[i + 10]) / 2]]);
  }
  assert.ok(strisce.length >= 5, `strisce fitte (${strisce.length})`);
  for (const [a, b] of strisce) {
    // Un capo sul bordo della rampa, l'altro su quello delle corsie dritte: né più corta né oltre.
    assert.ok(Math.abs(dallaRampa(a[0], a[1]) - sinistraRampa) < 0.15, `il capo sulla rampa a ${dallaRampa(a[0], a[1]).toFixed(2)} dalla sua linea (bordo ${sinistraRampa})`);
    assert.ok(Math.abs(b[1] - yDritta) < 0.15, `l'altro capo sul bordo delle corsie dritte (${b[1].toFixed(2)}, bordo ${yDritta})`);
  }
  // Una ogni due metri e mezzo lungo la rampa.
  const xs = strisce.map(([a]) => a[0]).sort((u, v) => u - v);
  for (let k = 1; k < xs.length; k++) assert.ok(xs[k] - xs[k - 1] < 3, `fra due strisce ${(xs[k] - xs[k - 1]).toFixed(1)} m`);
  // La riga che chiude il cuneo dalla parte di chi va dritto: vernice lungo il suo bordo, dove ci sono le strisce.
  const xm = (xs[0] + xs.at(-1)) / 2;
  let riga = false;
  for (let i = 0; i < p.length; i += 3) if (Math.abs(p[i] - xm) < 3 && Math.abs(p[i + 1] - yDritta) < 0.01) riga = true;
  assert.ok(riga, 'la riga di bordo del cuneo lungo le corsie dritte');
});

test('i capi delle vie tagliati come la via in cui continuano: niente denti né tacche', () => {
  const chiave = (q) => Math.round(q[0] * 2) + ',' + Math.round(q[1] * 2);
  const prepara = (strade) => {
    const tocchi = new Map();
    strade.forEach((v, i) =>
      v.xyVia.forEach((q, k) => {
        if (!tocchi.has(chiave(q))) tocchi.set(chiave(q), []);
        tocchi.get(chiave(q)).push({ i, k });
      }),
    );
    const ricche = strade.map((v) => lineaRicca(v.xy, v.h));
    allineaICapi(strade, ricche, tocchi, chiave);
    return ricche;
  };
  const uguali = (a, b) => Math.abs(a[3] - b[3]) < 1e-9 && Math.abs(a[4] - b[4]) < 1e-9;
  // La stessa strada spezzata in due, che piega di venti gradi: i due capi lungo la bisettrice.
  const g = (20 * Math.PI) / 180;
  const [a, b] = prepara([
    via({ id: 1, hw: 'secondary' }, [[-100, 0], [0, 0]]),
    via({ id: 2, hw: 'secondary' }, [[0, 0], [100 * Math.cos(g), 100 * Math.sin(g)]]),
  ]);
  assert.ok(uguali(a.at(-1), b[0]), 'lo stesso taglio per tutte e due');
  assert.ok(Math.abs(Math.atan2(a.at(-1)[4], a.at(-1)[3]) - (Math.PI / 2 + g / 2)) < 1e-6, 'la bisettrice');
  assert.deepEqual([a[0][3], a[0][4]], [-0, 1], 'il capo libero resta di traverso alla sua via');
  // Anche se la seconda è scritta al contrario: stesso taglio, ognuna col suo verso.
  const [c, d] = prepara([
    via({ id: 1, hw: 'secondary' }, [[-100, 0], [0, 0]]),
    via({ id: 2, hw: 'secondary' }, [[100 * Math.cos(g), 100 * Math.sin(g)], [0, 0]]),
  ]);
  assert.ok(Math.abs(c.at(-1)[3] + d.at(-1)[3]) < 1e-9 && Math.abs(c.at(-1)[4] + d.at(-1)[4]) < 1e-9, 'la stessa linea, al contrario');
  // Una rampa che entra di sbieco in una carreggiata (in un suo nodo di mezzo, o al capo): tagliata come lei.
  const [carreggiata, rampa] = prepara([
    via({ id: 1, hw: 'trunk', oneway: 'yes', lanes: '2' }, [[-100, 0], [0, 0], [100, 0]]),
    via({ id: 2, hw: 'trunk_link', oneway: 'yes' }, [[-80, -30], [0, 0]]),
  ]);
  assert.deepEqual([rampa.at(-1)[3], rampa.at(-1)[4]], [carreggiata[1][3], carreggiata[1][4]]);
  assert.deepEqual([carreggiata[1][3], carreggiata[1][4]], [-0, 1], 'la carreggiata non cambia');
  // Dove la carreggiata si divide in due, chi arriva non si gira verso nessuno dei due rami.
  const [arriva, dritta, esce] = prepara([
    via({ id: 1, hw: 'motorway', oneway: 'yes', lanes: '3' }, [[-100, 0], [0, 0]]),
    via({ id: 2, hw: 'motorway', oneway: 'yes', lanes: '2' }, [[0, 0], [100, 0]]),
    via({ id: 3, hw: 'motorway_link', oneway: 'yes' }, [[0, 0], [100, -20]]),
  ]);
  assert.deepEqual([arriva.at(-1)[3], arriva.at(-1)[4]], [-0, 1]);
  assert.ok(uguali(esce[0], arriva.at(-1)) && uguali(dritta[0], arriva.at(-1)), 'i due rami partono tagliati come chi arriva');
  // Un incrocio ad angolo retto non si tocca.
  const [e, f] = prepara([
    via({ id: 1, hw: 'tertiary', oneway: 'yes' }, [[-100, 0], [0, 0]]),
    via({ id: 2, hw: 'tertiary', oneway: 'yes' }, [[0, 0], [0, 100]]),
  ]);
  assert.deepEqual([e.at(-1)[3], e.at(-1)[4]], [-0, 1]);
  assert.ok(Math.abs(f[0][3] + 1) < 1e-9);
});

test('una via che continua in una più stretta: il bordo dell’asfalto rientra piano, senza tacca', () => {
  // Una superstrada a senso unico (un metro e mezzo di banchina a destra) diventa una via di città.
  const larga = via({ id: 1, hw: 'trunk', oneway: 'yes', lanes: '1' }, [
    [-200, 0],
    [0, 0],
  ]);
  const stretta = via({ id: 2, hw: 'secondary', oneway: 'yes', lanes: '1' }, [
    [0, 0],
    [200, 0],
  ]);
  assert.ok(larga.margini[1] - stretta.margini[1] > 1);
  const sg = costruisciSegnaletica({ strade: [larga, stretta], meta: 1000 });
  // Il bordo destro dell'asfalto a ogni x: il vertice più a destra (y più bassa) lì attorno.
  const destroA = (x) => {
    const zz = [];
    for (let y = -0.5; y > -8; y -= 0.05) if (asfaltoSotto(sg, x, y).length) zz.push(y);
    return Math.min(...zz);
  };
  const lontano = destroA(-100);
  const dopo = destroA(50);
  assert.ok(lontano < dopo - 1, `la superstrada è più larga (${lontano} contro ${dopo})`);
  // Niente scalino: fra un metro prima e un metro dopo il nodo il bordo non salta.
  assert.ok(Math.abs(destroA(-1) - destroA(1)) < 0.2, `al nodo ${destroA(-1).toFixed(2)} e ${destroA(1).toFixed(2)}`);
  // E rientra piano: mai più di mezzo metro in cinque metri.
  for (let x = -40; x < 0; x += 5) assert.ok(Math.abs(destroA(x + 5) - destroA(x)) < 0.5, `fra ${x} e ${x + 5}: ${destroA(x).toFixed(2)} → ${destroA(x + 5).toFixed(2)}`);
  // A trenta metri e più dal nodo è larga com'era.
  assert.ok(Math.abs(destroA(-35) - lontano) < 0.06);
  // La via stretta non cambia; due vie uguali nemmeno.
  const uguali = [via({ id: 1, hw: 'secondary' }, [[-100, 0], [0, 0]]), via({ id: 2, hw: 'secondary' }, [[0, 0], [100, 0]])];
  const chiave = (q) => Math.round(q[0] * 2) + ',' + Math.round(q[1] * 2);
  const tocchi = new Map();
  uguali.forEach((v, i) => v.xyVia.forEach((q, k) => tocchi.set(chiave(q), [...(tocchi.get(chiave(q)) ?? []), { i, k }])));
  const bordi = uguali.map((v) => [bordiCorsie(v).sinistra + v.margini[0], bordiCorsie(v).destra - v.margini[1]]);
  assert.deepEqual(rastrematureDeiCapi(uguali, uguali.map((v) => lineaRicca(v.xy, v.h)), bordi, tocchi, chiave), [null, null]);
});

test('una rampa con la banchina che entra in una strada senza: il suo bordo rientra piano fino al nodo', () => {
  // Due sensi unici si uniscono in (0, 0) in una strada a due corsie senza banchina:
  // quello di destra è una superstrada a una corsia, con un metro e mezzo di banchina.
  const strade = [
    { id: 1, hw: 'trunk', oneway: 'yes', lanes: '1', g: [-300, -40, -150, -8, 0, 0] },
    { id: 2, hw: 'primary', oneway: 'yes', lanes: '1', g: [-300, 40, -150, 8, 0, 0] },
    { id: 3, hw: 'primary', oneway: 'yes', lanes: '2', g: [0, 0, 300, 0] },
  ];
  const pronte = preparaCorsie({ strade: strade.map((s) => ({ ...s, g: s.g.map((v, k) => (k % 2 ? v / 111195 : v / 111195)) })) });
  const vie = pronte.strade.map((v) => {
    const xy = [];
    for (let i = 0; i < v.ll.length; i += 2) xy.push([v.ll[i] * 111195, v.ll[i + 1] * 111195]);
    const xyVia = [];
    for (let i = 0; i < v.llVia.length; i += 2) xyVia.push([v.llVia[i] * 111195, v.llVia[i + 1] * 111195]);
    return { ...v, xy, xyVia, h: xy.map(() => 0) };
  });
  const sg = costruisciSegnaletica({ strade: vie, meta: 2000 });
  // Il bordo destro di tutto l'asfalto a ogni x (il punto più a sud con l'asfalto sotto).
  const destroA = (x) => {
    let giu = null;
    for (let y = 2; y > -14; y -= 0.05) if (asfaltoSotto(sg, x, y).length) giu = y;
    return giu;
  };
  assert.ok(Math.abs(destroA(-1.5) - destroA(1.5)) < 0.3, `al nodo nessuno scalino: ${destroA(-1.5).toFixed(2)} e ${destroA(1.5).toFixed(2)}`);
  for (let x = -40; x < 0; x += 4) assert.ok(Math.abs(destroA(x + 4) - destroA(x)) < 0.75, `fra ${x} e ${x + 4}: ${destroA(x).toFixed(2)} → ${destroA(x + 4).toFixed(2)}`);
});

// ── Lo spartitraffico e il guardrail ────────────────────────────────────

/*
 * Due carreggiate d'autostrada inventate, a tre corsie (3,75 m), la banchina
 * di 0,7 m a sinistra e la corsia d'emergenza di 3 m a destra: verso est
 * quella a sud, verso ovest quella a nord, coi bordi dell'asfalto a [varco]
 * metri l'uno dall'altro. [nord(x)]: dove sta quella verso ovest (di quanto
 * si allontana).
 */
function dueCarreggiate(varco, nord = () => 0, hw = 'motorway') {
  const y = 3 * 3.75 / 2 + 0.7 + varco / 2;
  const est = via({ id: 1, hw, lanes: '3', oneway: 'yes' }, fitta([-300, -y], [300, -y], 10));
  const ovest = via({ id: 2, hw, lanes: '3', oneway: 'yes' }, fitta([300, y], [-300, y], 10).map(([x, yy]) => [x, yy + nord(x)]));
  return { est, ovest, y };
}

/** I vertici `[x, y, z]` di una geometria fatta col costruttore [c], dove [dove(x, y)]. */
function vertici(c, dove = () => true) {
  const out = [];
  for (let i = 0; i < c.p.length; i += 3) if (dove(c.p[i], c.p[i + 1])) out.push([c.p[i], c.p[i + 1], c.p[i + 2]]);
  return out;
}

test('lo spartitraffico: la barriera New Jersey nel mezzo del varco, alta quanto deve, mai sull\'asfalto', () => {
  const { est, ovest, y } = dueCarreggiate(3);
  const sg = costruisciSegnaletica({ strade: [est, ovest], meta: 250 });
  assert.ok(sg.barriere.barriere >= 2, 'una metà per carreggiata');
  // Lontano dai bordi di fuori (lì c'è il guardrail): la barriera.
  const b = vertici(sg.segnali, (_, yy) => Math.abs(yy) < y);
  assert.ok(b.length > 100);
  const larga = Math.max(...b.map((q) => Math.abs(q[1])));
  assert.ok(larga <= JERSEY.base + 0.01, `nel mezzo, larga quanto la sua base: ${larga.toFixed(2)}`);
  // Fra i bordi dell'asfalto (1,5 m dal mezzo) e ben lontana dalle corsie.
  const bordoCorsie = y - 3 * 3.75 / 2;
  assert.ok(larga < bordoCorsie - JERSEY.stacco, 'fuori dalle corsie');
  const alta = Math.max(...b.map((q) => q[2])) - 0.2;
  assert.ok(Math.abs(alta - JERSEY.alta) < 0.02, `alta ${alta.toFixed(2)}`);
  // Da un capo all'altro della tessera, senza buchi.
  const xs = b.map((q) => q[0]).sort((p, q) => p - q);
  assert.ok(xs[0] < -245 && xs.at(-1) > 245, `da ${xs[0].toFixed(0)} a ${xs.at(-1).toFixed(0)}`);
  const cima = triangoliDi(sg.segnali).filter((t) => t.every((q) => q[2] > 0.2 + JERSEY.alta - 0.01));
  for (let x = -245; x <= 245; x += 2.5) assert.ok(sotto(cima, x, 0.03) || sotto(cima, x, -0.03), `un buco a ${x} m`);
  // Sul rettilineo pochi pezzi lunghi: i triangoli di una barriera dritta non crescono coi metri.
  assert.ok(sg.segnali.triangoli < 2200, `${sg.segnali.triangoli} triangoli (coi due guardrail)`);
  // E il profilo: la faccia di sotto più larga di quella di sopra (lo scivolo del piede).
  const aMeta = b.filter((q) => q[2] > 0.2 + 0.5 && q[2] < 0.2 + 0.9);
  assert.ok(aMeta.every((q) => Math.abs(q[1]) < 0.2), 'in alto più stretta');
});

test('lo spartitraffico anche coi bordi dell\'asfalto che si toccano: sulle banchine, non sulle corsie', () => {
  const { est, ovest, y } = dueCarreggiate(0);
  const sg = costruisciSegnaletica({ strade: [est, ovest], meta: 250 });
  const b = vertici(sg.segnali, (_, yy) => Math.abs(yy) < y);
  assert.ok(b.length > 100);
  assert.ok(Math.max(...b.map((q) => Math.abs(q[1]))) <= 0.7 - JERSEY.stacco + 0.01, 'fra le due righe di bordo, con lo stacco');
});

test('dove le carreggiate si allontanano (uno svincolo) la barriera finisce; e oltre il varco largo non c\'è', () => {
  // Dritte fino a x = 0, poi quella verso ovest piega a nord (fino a 60 m).
  const { est, ovest, y } = dueCarreggiate(3, (x) => (x > 0 ? x * 0.2 : 0));
  const sg = costruisciSegnaletica({ strade: [est, ovest], meta: 250 });
  const b = vertici(sg.segnali, (_, yy) => yy > -y + 4 && yy < y + 60 && yy < 40 && yy > -5 && yy < 5 + 60);
  const barriera = b.filter((q) => q[2] > 0.3 && Math.abs(q[1]) < 30 && q[1] > -y + 6);
  const fin = Math.max(...barriera.filter((q) => q[1] < 6).map((q) => q[0]));
  // Il varco arriva a otto metri (più la banchina) a una trentina di metri dalla piega.
  assert.ok(fin > 0 && fin < 45, `finisce a ${fin.toFixed(1)} m`);
  // Largo da subito: niente.
  const lontane = dueCarreggiate(12);
  const sl = costruisciSegnaletica({ strade: [lontane.est, lontane.ovest], meta: 250 });
  assert.equal(vertici(sl.segnali, (_, yy) => Math.abs(yy) < lontane.y).length, 0);
});

test('niente barriera fra due vie nello stesso verso, sulle strade di città, sulle vie stimate', () => {
  const { est } = dueCarreggiate(3);
  const accanto = via({ id: 3, hw: 'motorway', lanes: '3', oneway: 'yes' }, fitta([-300, est.xy[0][1] + 15.5], [300, est.xy[0][1] + 15.5], 10));
  const sg = costruisciSegnaletica({ strade: [est, accanto], meta: 250 });
  assert.equal(vertici(sg.segnali, (_, yy) => yy > est.xy[0][1] + 5 && yy < accanto.xy[0][1] - 5).length, 0);
  const citta = dueCarreggiate(3, () => 0, 'primary');
  assert.equal(costruisciSegnaletica({ strade: [citta.est, citta.ovest], meta: 250 }).segnali.triangoli, 0);
  const stimate = dueCarreggiate(3);
  stimate.est.stimata = stimate.ovest.stimata = true;
  assert.equal(costruisciSegnaletica({ strade: [stimate.est, stimate.ovest], meta: 250 }).segnali.triangoli, 0);
});

test('la barriera ha l\'ombra dalla parte dove la getta il sole, sulla banchina', () => {
  const { est, ovest } = dueCarreggiate(3);
  const ombre = new Costruttore();
  // Il sole da sud: l'ombra verso nord, sulla banchina della carreggiata verso ovest.
  costruisciSegnaletica({ strade: [est, ovest], meta: 250, ombre, sole: [0, 0.8] });
  const o = vertici(ombre);
  assert.ok(o.length > 0);
  assert.ok(o.every((q) => q[1] >= JERSEY.base - 0.01 && q[1] <= 0.075 + 0.8 * JERSEY.alta + 0.01), 'dal piede verso nord');
});

test('il guardrail sul bordo di fuori, mezzo metro oltre l\'asfalto; non dove accanto c\'è una rampa', () => {
  const { est, ovest, y } = dueCarreggiate(3);
  const fuori = y + 3 * 3.75 / 2 + 3;
  // Una rampa accanto alla carreggiata verso est, a sud, fra x = -100 e x = 100.
  const rampa = via({ id: 4, hw: 'motorway_link', oneway: 'yes' }, fitta([-100, -fuori - 2.5], [100, -fuori - 2.5], 10));
  const sg = costruisciSegnaletica({ strade: [est, ovest, rampa], meta: 250 });
  assert.ok(sg.barriere.guardrail > 0);
  const g = vertici(sg.segnali, (_, yy) => Math.abs(yy) > fuori);
  assert.ok(g.length > 0);
  for (const q of g) assert.ok(Math.abs(q[1]) - fuori > GUARDRAIL.fuori - 0.2 && Math.abs(q[1]) - fuori < GUARDRAIL.fuori + 0.25, `fuori dall'asfalto: ${q[1].toFixed(2)}`);
  assert.ok(Math.max(...g.map((q) => q[2])) < 0.2 + GUARDRAIL.alti + 0.02);
  // Accanto alla rampa niente (a sud, fra -100 e 100); a nord sì.
  assert.equal(g.filter((q) => q[1] < 0 && q[0] > -95 && q[0] < 95).length, 0);
  assert.ok(g.some((q) => q[1] > 0 && Math.abs(q[0]) < 50));
});

test('niente guardrail nella cuspide fra la carreggiata e la rampa che esce o entra, né un pezzo corto fra le due', () => {
  // «Una barriera grigia corta in mezzo alla strada, fra la carreggiata e la
  // corsia che esce.» Verso est, un'uscita che si stacca a x = 0 e un'entrata
  // che arriva a x = 150, tutte e due a destra (a sud), a raso.
  const { est, ovest, y } = dueCarreggiate(3);
  const uscita = via({ id: 5, hw: 'motorway_link', oneway: 'yes' }, fitta([0, -y], [200, -y - 40], 10));
  const entrata = via({ id: 6, hw: 'motorway_link', oneway: 'yes' }, fitta([60, -y - 36], [150, -y], 10));
  const sg = costruisciSegnaletica({ strade: [est, ovest, uscita, entrata], meta: 250 });
  // Il guardrail della carreggiata verso est: mezzo metro oltre il bordo destro dell'asfalto.
  const bordo = y + (3 * 3.75) / 2 + 3;
  const g = vertici(sg.segnali, (_, yy) => yy < -bordo + 0.3 && yy > -bordo - 1);
  assert.ok(g.some((q) => q[0] < -20), "prima dell'uscita c'è");
  assert.ok(g.some((q) => q[0] > 190), "dopo l'entrata c'è");
  // Fra le due rampe, nella cuspide (da dove l'asfalto della rampa esce
  // da quello della carreggiata) e nel pezzo corto in mezzo, niente.
  const inMezzo = g.filter((q) => q[0] > 34 && q[0] < 132);
  assert.equal(inMezzo.length, 0, `guardrail fra x = ${Math.min(...inMezzo.map((q) => q[0])).toFixed(0)} e ${Math.max(...inMezzo.map((q) => q[0])).toFixed(0)}`);
});

test('dopo il nodo di un\'uscita niente guardrail, anche se la rampa fra le corsie non c\'è (l\'area di servizio)', () => {
  // L'uscita per un'area di servizio: il nodo `motorway_junction` sulla
  // carreggiata verso est a x = 0, la strada dell'area (di servizio) che il
  // relay non manda. La mappa la disegna, e il guardrail ci passava sopra.
  const { est, ovest, y } = dueCarreggiate(3);
  const sg = costruisciSegnaletica({ strade: [est, ovest], nodi: [{ id: 9, highway: 'motorway_junction', xy: [0, -y] }], meta: 250 });
  const bordo = y + (3 * 3.75) / 2 + 3;
  const g = vertici(sg.segnali, (_, yy) => yy < -bordo + 0.3 && yy > -bordo - 1);
  assert.ok(g.some((q) => q[0] < -20) && g.some((q) => q[0] > GUARDRAIL.cuspide + 10), 'prima e più in là c\'è');
  assert.equal(g.filter((q) => q[0] > 1 && q[0] < GUARDRAIL.cuspide - 1).length, 0, 'nella cuspide no');
  // Dall'altra parte (verso ovest) il guardrail resta.
  assert.ok(vertici(sg.segnali, (x, yy) => yy > bordo - 0.3 && Math.abs(x) < 60).length > 0);
});

test('lo spartitraffico mai sulla corsia di una terza via: la rampa che si stacca a sinistra, col varco stretto', () => {
  // Due carreggiate coi bordi dell'asfalto che si toccano; verso est, a
  // x = 0, una rampa esce a sinistra dalla corsia di sinistra e si allarga
  // piano verso il varco. La barriera della carreggiata saltava la rampa
  // (sulla banchina, «la via che continua») e si metteva nel mezzo del
  // varco, nella cuspide fra due strade nello stesso verso.
  const { est, ovest, y } = dueCarreggiate(0);
  const y0 = -y + 3.75;
  const rampa = via({ id: 7, hw: 'motorway_link', oneway: 'yes' }, fitta([0, y0], [80, y0 + 3], 4));
  const sg = costruisciSegnaletica({ strade: [est, ovest, rampa], meta: 250 });
  const sullaRampa = (x, yy) => x >= 0 && x <= 60 && Math.abs(yy - (y0 + (3 * x) / 80)) < 1.75 + JERSEY.stacco;
  const b = vertici(sg.segnali, (x, yy) => Math.abs(yy) < y && sullaRampa(x, yy));
  assert.equal(b.length, 0, `${b.length} vertici della barriera sulla rampa, fra x = ${Math.min(...b.map((q) => q[0])).toFixed(0)} e ${Math.max(...b.map((q) => q[0])).toFixed(0)}`);
  // Lontano dalla rampa la barriera c'è.
  assert.ok(vertici(sg.segnali, (x, yy) => Math.abs(yy) < 1 && x < -40).length > 0);
  assert.ok(vertici(sg.segnali, (x, yy) => Math.abs(yy) < 1 && x > 100).length > 0);
});
